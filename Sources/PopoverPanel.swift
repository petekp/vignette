import AppKit
import SwiftUI

/// The panel a comment's popover is in: glass cut to one outline round the body and its arrow (`PopoverOutline`), with its
/// shadow and its light, and the content cut to the same outline. It takes the keys without making the app active.
@MainActor
class PopoverPanel: NSPanel {
    let glass = PopoverGlass(light: Settings.shared.data.ui.pinStyle.personColor)
    private let body = FlippedView()
    /// Cuts the content to the outline. The views under it keep their size and place: AppKit draws every label in a view again
    /// when what clips it changes size, and a layer's mask clips nothing for AppKit.
    private let shownPart = PopoverCut()
    private(set) weak var held: NSView?
    private(set) var drawn: Drawn?
    /// The panel's own frame, y down from the arrow's tip.
    private var room = CGRect.null
    /// The room a panel has on every side of what it draws as it is shown, and keeps while that is enough. macOS takes
    /// milliseconds to resize glass, so the body changes size inside a panel that keeps its own.
    private static let spare: CGFloat = 120
    /// Has room on every side of its marker for the body to hang there, so another side or place along it needs no new size.
    var hasRoomOnEverySide: Bool { false }
    /// The glass is still cut to an earlier step, of a popover that could not be seen in this one.
    private var isCutLate = false
    /// The points of the outline the glass and the content are cut to.
    private var cutPoints: [CGPoint] = []
    /// The outline goes on closing in on its place long after a person sees it move, and each cut is most of a step's work. A
    /// tenth of a pixel on a 2x display.
    private static let leastCut: CGFloat = 0.05
    /// Lets every press through, as while it is out of sight. All outside its outline always does.
    var passesPresses = false {
        didSet {
            if passesPresses { ignoresMouseEvents = true }
            passMouseOnClearPart()
            placeCatcher()
        }
    }
    /// Where the pointer is on the screen.
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    private var pointerWatch: [Any] = []
    private var catcher: PopoverPressCatcher?
    private var catcherWait: Timer?

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        animationBehavior = .none
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        ignoresMouseEvents = true
        autorecalculatesKeyViewLoop = true
        body.wantsLayer = true
        body.layer?.mask = shownPart
        glass.addSubview(body)
        glass.dragMoved = { [weak self] in self?.passDragOnClearPart() }
        glass.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        contentView = glass
    }

    /// About to give up the keys, it keeps the look it has until it has them again or is off the screen.
    func keepLook() { if isKeyWindow { glass.staysActive = true } }

    override func becomeKey() {
        super.becomeKey()
        glass.staysActive = false
    }

    override func orderOut(_ sender: Any?) {
        super.orderOut(sender)
        glass.staysActive = false
    }

    /// AppKit would move it back onto the screen, and so take the arrow off its marker.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var canBecomeMain: Bool { false }
    override var level: NSWindow.Level { didSet { catcher?.level = level } }

    func hold(_ content: NSView) {
        guard content !== held else { return }
        held?.removeFromSuperview()
        content.autoresizingMask = []
        body.addSubview(content)
        held = content
        if drawn != nil { content.frame = body.bounds }
    }

    /// The popover as it is drawn at one moment, in whole points.
    struct Drawn: Equatable {
        /// Its outline at rest, and how far it has grown out of its marker.
        var outline: PopoverOutline
        var shares: PopoverShares
        var thickness: CGFloat
        /// The content, from the body's top left corner, y down. What is outside the body is cut away.
        var content: CGRect
        /// The arrow's tip on the screen, y up.
        var tip: CGPoint
        /// How far inside the body all that is in it stays.
        var margin = NoteLayout.inset

        private static let around = PopoverOutline.reach + PopoverShadow.room
        /// The content, and all it takes to draw it, y down from the arrow's tip.
        fileprivate var contentFrame: CGRect {
            let frame = outline.frame(tip: .zero), body = outline.bodyInFrame
            return content.offsetBy(dx: frame.minX + body.minX, dy: frame.minY + body.minY)
        }
        fileprivate var extent: CGRect {
            outline.frame(tip: .zero).union(contentFrame).insetBy(dx: -Self.around, dy: -Self.around)
        }
        /// The same on whichever side of the marker it hangs, and wherever along it.
        fileprivate var extentOnEverySide: CGRect {
            let reach = CGSize(width: max(outline.body.width, content.width) + outline.arrow + Self.around,
                               height: max(outline.body.height, content.height) + outline.arrow + Self.around)
            return CGRect(x: -reach.width, y: -reach.height, width: 2 * reach.width, height: 2 * reach.height)
        }

        /// The whole content, with what is cut away, on the screen, y up.
        var contentOnScreen: CGRect {
            let frame = contentFrame
            return CGRect(x: tip.x + frame.minX, y: tip.y - frame.maxY, width: frame.width, height: frame.height)
        }

        /// Whether `point`, on the screen, is on the body or its arrow.
        func covers(_ point: CGPoint) -> Bool {
            let frame = outline.frame(tip: .zero)
            return outline.path(shares, thickness: thickness).contains(CGPoint(x: point.x - tip.x - frame.minX, y: tip.y - point.y - frame.minY))
        }
    }

    /// The body at rest, on the screen, y up, wherever the window it hangs from has carried it.
    var bodyOnScreen: CGRect? {
        guard let drawn else { return nil }
        let frame = drawn.outline.frame(tip: .zero), body = drawn.outline.bodyInFrame.offsetBy(dx: frame.minX, dy: frame.minY)
        let tip = CGPoint(x: self.frame.minX - room.minX, y: self.frame.minY + room.maxY)
        return CGRect(x: tip.x + body.minX, y: tip.y - body.maxY, width: body.width, height: body.height)
    }

    /// Unseen, its glass and its content are cut in a later step, unless `cutsUnseen`.
    func draw(_ next: Drawn, cutsUnseen: Bool = false) {
        let needed = next.extent
        var room = room
        if !isVisible || !room.contains(needed) {
            room = hasRoomOnEverySide ? next.extentOnEverySide.insetBy(dx: 0, dy: -Self.spare / 2) : needed.insetBy(dx: -Self.spare, dy: -Self.spare)
        }
        let frame = CGRect(x: next.tip.x + room.minX, y: next.tip.y - room.maxY, width: room.width, height: room.height)
        // The window it hangs from carries this one with it, so the same tip may need another place.
        guard next != drawn || self.frame != frame else { return }
        let isReshaped = drawn.map { $0.outline != next.outline || $0.shares != next.shares || $0.thickness != next.thickness || $0.content != next.content } ?? true
        let isFirst = drawn == nil, isRecut = isReshaped || isCutLate || room != self.room
        self.room = room
        drawn = next
        defer {
            passMouseOnClearPart()
            placeCatcher()
        }
        // Moved before its views change: a move lays them out as they are.
        if self.frame.size == frame.size, self.frame.origin != frame.origin { setFrameOrigin(frame.origin) }
        guard isRecut else { return }
        let outlined = next.outline.frame(tip: .zero), content = next.contentFrame.offsetBy(dx: -room.minX, dy: -room.minY)
        let path = next.outline.path(next.shares, thickness: next.thickness)
        var intoPanel = CGAffineTransform(translationX: outlined.minX - room.minX, y: outlined.minY - room.minY)
        var intoContent = intoPanel.concatenating(CGAffineTransform(translationX: -content.minX, y: -content.minY))
        let inPanel = path.copy(using: &intoPanel) ?? path, points = inPanel.points
        let isSameShape = points.count == cutPoints.count && zip(points, cutPoints).allSatisfy { hypot($0.x - $1.x, $0.y - $1.y) <= Self.leastCut }
        let needsCut = isCutLate || !isSameShape || body.frame != content || self.frame.size != frame.size
        if body.frame != content {
            body.frame = content
            held?.frame = body.bounds
        }
        let words = min(max(next.shares.words, 0), 1)
        if body.alphaValue != words { body.alphaValue = words }
        isCutLate = next.shares.seen <= 0 && !isFirst && !cutsUnseen
        if !isCutLate {
            glass.light.fresh = min(max(1 - next.shares.follow, 0), 1)
            if needsCut {
                cutPoints = points
                glass.cut(to: inPanel, from: CGPoint(x: -room.minX, y: -room.minY), in: frame.size)
                let fade = PopoverEdgeFade(path, of: next.outline, margin: next.margin)?.moved(by: intoContent)
                shownPart.cut(to: path.copy(using: &intoContent) ?? path, fade: fade)
            }
        }
        // Laid out and drawn once, with the rest of the refresh.
        if self.frame != frame { setFrame(frame, display: false) }
        if !isCutLate { glass.layoutSubtreeIfNeeded() }
    }

    // MARK: Its clear part

    /// While it is shown, a press, a scroll or a drop on its clear part goes to what is under it, on every macOS: the panel
    /// takes the mouse only while the pointer is on its outline. macOS alone may give a window what falls on its clear pixels.
    func watchPointer() {
        guard pointerWatch.isEmpty else { return }
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseUp, .rightMouseUp, .otherMouseUp]
        let heard: () -> Void = { [weak self] in MainActor.assumeIsolated { self?.passMouseOnClearPart() } }
        // While it ignores the mouse, only the windows under it hear the pointer.
        pointerWatch.append(GlobalEvents.shared.add(matching: events) { _ in heard() })
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { heard(); return $0 }) { pointerWatch.append(local) }
        passMouseOnClearPart()
        placeCatcher()
    }

    func stopWatchingPointer() {
        pointerWatch.forEach(GlobalEvents.shared.remove)
        pointerWatch = []
        catcherWait?.invalidate()
        catcher?.leave()
        catcher = nil
    }

    /// The press catcher stands behind a popover that is still, and takes its new place once it is still again.
    private func placeCatcher() {
        catcherWait?.invalidate()
        let isStill = drawn?.shares == .whole && !passesPresses && !pointerWatch.isEmpty
        if let catcher, catcher.ignoresMouseEvents == isStill { catcher.ignoresMouseEvents = !isStill }
        guard isStill else { return }
        catcherWait = .scheduledTimer(withTimeInterval: 0.2, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.isVisible else { return }
                let catcher = self.catcher ?? PopoverPressCatcher()
                self.catcher = catcher
                catcher.stand(behind: self)
            }
        }
    }

    /// A view that follows a drag itself keeps its mouse-up from the monitors.
    override func sendEvent(_ event: NSEvent) {
        let isPress = [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type)
        if isPress { holdsPress = true }
        super.sendEvent(event)
        if isPress { passMouseOnClearPart() }
    }

    override func mouseEntered(with event: NSEvent) { passMouseOnClearPart() }
    override func mouseMoved(with event: NSEvent) { passMouseOnClearPart() }

    /// Its field has other words now: Undo does not bring the old ones back.
    func forgetUndo() {
        (firstResponder as? NSTextView)?.breakUndoCoalescing()
        undoManager?.removeAllActions()
    }

    /// The button that is down went down on it, so the drag goes on there.
    private var holdsPress = false

    /// What is dragged may have been picked up on it, and can still be dropped on what is under its clear part.
    func passDragOnClearPart() {
        holdsPress = false
        passMouseOnClearPart()
    }

    func passMouseOnClearPart() {
        if NSEvent.pressedMouseButtons == 0 { holdsPress = false }
        guard !pointerWatch.isEmpty, !holdsPress, let drawn else { return }
        let point = pointer(), isOnPopover = frame.contains(point) && drawn.covers(point)
        let ignores = passesPresses || !isOnPopover
        if ignoresMouseEvents != ignores { ignoresMouseEvents = ignores }
    }
}

/// What a system popover is made of, cut to the comment's outline: Liquid Glass, or its material before macOS 26. Its shadow is
/// under the glass, and its light over it.
@MainActor
final class PopoverGlass: DragWatchingView {
    private let shape = OutlineModel()
    /// Keeps the look glass has in the window with the keys, once that has lost them. macOS changes the look in one frame.
    var staysActive = false {
        didSet { if staysActive != oldValue { shape.staysActive = staysActive } }
    }
    private let material: NSVisualEffectView?
    let shade = GlassShadeView()
    let light: PopoverLight
    private let cast = PopoverShadow()

    init(light color: SRGB) {
        light = PopoverLight(color)
        if #available(macOS 26.0, *) { material = nil } else { material = NSVisualEffectView() }
        super.init(frame: .zero)
        let glass: NSView
        if let material {
            material.material = .popover
            material.blendingMode = .behindWindow
            // The panel is not always key, and an inactive effect view draws flat.
            material.state = .active
            glass = material
        } else {
            let hosting = NSHostingView(rootView: OutlineGlass(shape: shape))
            hosting.sizingOptions = []
            glass = hosting
        }
        glass.setAccessibilityHidden(true)
        for part in [PopoverEdge(cast), glass, shade, PopoverEdge(light)] {
            part.autoresizingMask = [.width, .height]
            addSubview(part)
        }
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    /// `path` and the arrow's `tip` are y down from the top left corner of a panel of `size`.
    func cut(to path: CGPath, from tip: CGPoint, in size: CGSize) {
        shape.path = Path(path)
        shade.outline = path
        cast.follow(path, in: size)
        light.follow(path, from: tip)
        material?.maskImage = NSImage(size: size, flipped: true) { _ in
            NSColor.black.setFill()
            NSBezierPath(cgPath: path).fill()
            return true
        }
    }
}

private extension CGPath {
    /// The ends and the control points of its curves. A curve moves no further than its points do.
    var points: [CGPoint] {
        var points: [CGPoint] = []
        applyWithBlock { element in
            let count = switch element.pointee.type {
            case .moveToPoint, .addLineToPoint: 1
            case .addQuadCurveToPoint: 2
            case .addCurveToPoint: 3
            default: 0
            }
            points.append(contentsOf: UnsafeBufferPointer(start: element.pointee.points, count: count))
        }
        return points
    }
}

private final class OutlineModel: ObservableObject {
    @Published var path = Path()
    @Published var staysActive = false
}

private struct OutlineGlass: View {
    @ObservedObject var shape: OutlineModel

    var body: some View {
        if #available(macOS 26.0, *) { ActiveGlass(path: shape.path, staysActive: shape.staysActive) }
    }
}

@available(macOS 26.0, *)
private struct ActiveGlass: View {
    let path: Path
    let staysActive: Bool
    @Environment(\.appearsActive) private var appearsActive

    var body: some View {
        Color.clear.glassEffect(.regular, in: OutlineShape(path: path)).environment(\.appearsActive, staysActive || appearsActive)
    }
}

private struct OutlineShape: Shape {
    let path: Path
    func path(in rect: CGRect) -> Path { path }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
