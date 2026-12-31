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
    private let shownPart = CAShapeLayer()
    private(set) weak var held: NSView?
    private(set) var drawn: Drawn?
    /// The panel's own frame, y down from the arrow's tip.
    private var room = CGRect.null
    /// The room a panel has on every side of what it draws as it is shown, and keeps while that is enough. macOS takes
    /// milliseconds to resize glass, so the body changes size inside a panel that keeps its own.
    private static let spare: CGFloat = 120
    /// Lets every press through, as while it is out of sight. All outside its outline always does.
    var passesPresses = false {
        didSet {
            ignoresMouseEvents = passesPresses
            passMouseOnClearPart()
        }
    }
    /// Where the pointer is on the screen.
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    private var pointerWatch: [Any] = []

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        animationBehavior = .none
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        autorecalculatesKeyViewLoop = true
        body.wantsLayer = true
        shownPart.fillColor = .black
        shownPart.actions = ["path": NSNull()]
        body.layer?.mask = shownPart
        glass.addSubview(body)
        glass.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        contentView = glass
    }

    /// AppKit would move it back onto the screen, and so take the arrow off its marker.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override var canBecomeMain: Bool { false }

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

        private static let around = PopoverOutline.reach + PopoverShadow.room
        /// The content, and all it takes to draw it, y down from the arrow's tip.
        fileprivate var contentFrame: CGRect {
            let frame = outline.frame(tip: .zero), body = outline.bodyInFrame
            return content.offsetBy(dx: frame.minX + body.minX, dy: frame.minY + body.minY)
        }
        fileprivate var extent: CGRect {
            outline.frame(tip: .zero).union(contentFrame).insetBy(dx: -Self.around, dy: -Self.around)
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

    func draw(_ next: Drawn) {
        let needed = next.extent
        var room = room
        if !isVisible || !room.contains(needed) { room = needed.insetBy(dx: -Self.spare, dy: -Self.spare) }
        let frame = CGRect(x: next.tip.x + room.minX, y: next.tip.y - room.maxY, width: room.width, height: room.height)
        // The window it hangs from carries this one with it, so the same tip may need another place.
        guard next != drawn || self.frame != frame else { return }
        let isReshaped = drawn.map { $0.outline != next.outline || $0.shares != next.shares || $0.thickness != next.thickness || $0.content != next.content } ?? true
        let isRecut = isReshaped || room != self.room
        self.room = room
        drawn = next
        defer { passMouseOnClearPart() }
        guard isRecut else {
            setFrameOrigin(frame.origin)
            return
        }
        let outlined = next.outline.frame(tip: .zero), content = next.contentFrame.offsetBy(dx: -room.minX, dy: -room.minY)
        let path = next.outline.path(next.shares, thickness: next.thickness)
        var intoPanel = CGAffineTransform(translationX: outlined.minX - room.minX, y: outlined.minY - room.minY)
        var intoContent = intoPanel.concatenating(CGAffineTransform(translationX: -content.minX, y: -content.minY))
        glass.cut(to: path.copy(using: &intoPanel) ?? path, from: CGPoint(x: -room.minX, y: -room.minY), fresh: 1 - next.shares.follow, in: frame.size)
        shownPart.path = path.copy(using: &intoContent)
        if body.frame != content {
            body.frame = content
            held?.frame = body.bounds
        }
        let words = min(max(next.shares.words, 0), 1)
        if body.alphaValue != words { body.alphaValue = words }
        // Laid out and drawn once, with the rest of the refresh.
        if self.frame != frame { setFrame(frame, display: false) }
        glass.layoutSubtreeIfNeeded()
    }

    // MARK: Its clear part

    /// While it is shown, a press or a scroll on its clear part goes to what is under it, on every macOS: the panel
    /// ignores the mouse while the pointer is there. macOS alone may give a window what falls on its clear pixels.
    func watchPointer() {
        guard pointerWatch.isEmpty else { return }
        let events: NSEvent.EventTypeMask = [.mouseMoved, .leftMouseUp, .rightMouseUp, .otherMouseUp]
        let heard: () -> Void = { [weak self] in MainActor.assumeIsolated { self?.passMouseOnClearPart() } }
        // While it ignores the mouse, only the windows under it hear the pointer.
        pointerWatch.append(GlobalEvents.shared.add(matching: events) { _ in heard() })
        if let local = NSEvent.addLocalMonitorForEvents(matching: events, handler: { heard(); return $0 }) { pointerWatch.append(local) }
        passMouseOnClearPart()
    }

    func stopWatchingPointer() {
        pointerWatch.forEach(GlobalEvents.shared.remove)
        pointerWatch = []
    }

    /// A view that follows a drag itself keeps its mouse-up from the monitors.
    override func sendEvent(_ event: NSEvent) {
        super.sendEvent(event)
        if [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type) { passMouseOnClearPart() }
    }

    override func mouseEntered(with event: NSEvent) { passMouseOnClearPart() }
    override func mouseMoved(with event: NSEvent) { passMouseOnClearPart() }

    private func passMouseOnClearPart() {
        // A drag goes on where it began.
        guard !pointerWatch.isEmpty, NSEvent.pressedMouseButtons == 0, let drawn else { return }
        let point = pointer(), isOnClearPart = frame.contains(point) && !drawn.covers(point)
        let ignores = passesPresses || isOnClearPart
        if ignoresMouseEvents != ignores { ignoresMouseEvents = ignores }
    }
}

/// What a system popover is made of, cut to the comment's outline: Liquid Glass, or its material before macOS 26. Its shadow is
/// under the glass, and its light over it.
@MainActor
final class PopoverGlass: NSView {
    private let shape = OutlineModel()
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
    func cut(to path: CGPath, from tip: CGPoint, fresh: CGFloat, in size: CGSize) {
        shape.path = Path(path)
        shade.outline = path
        cast.follow(path, in: size)
        light.follow(path, from: tip, fresh: min(max(fresh, 0), 1))
        material?.maskImage = NSImage(size: size, flipped: true) { _ in
            NSColor.black.setFill()
            NSBezierPath(cgPath: path).fill()
            return true
        }
    }
}

private final class OutlineModel: ObservableObject {
    @Published var path = Path()
}

private struct OutlineGlass: View {
    @ObservedObject var shape: OutlineModel

    var body: some View {
        if #available(macOS 26.0, *) {
            Color.clear.glassEffect(.regular, in: OutlineShape(path: shape.path))
        }
    }
}

private struct OutlineShape: Shape {
    let path: Path
    func path(in rect: CGRect) -> Path { path }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
