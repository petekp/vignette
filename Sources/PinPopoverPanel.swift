import AppKit
import SwiftUI

/// The panel a pin's comment is in: glass cut to one outline round the body and its arrow, which the
/// window's shadow follows. It takes the keys without making the app active. Its clear corners, and all
/// outside its outline, pass presses to what is under them.
@MainActor
final class PinPopoverPanel: NSPanel, TypingWindow {
    let fieldName = "comment"
    /// Esc with the focus on a button or a comment, and the menu's Close.
    var onCancel: (() -> Void)?
    /// Takes keys and presses. False while its pin is out of view and once it is closing, so neither reaches what nobody can see.
    var takesKeys = true
    private let glass = PinPopoverGlass()
    private let body = FlippedView()
    /// Cuts the content to the part of the body that shows, with its corners. The views under it keep their size and
    /// place: AppKit draws every label in a view again when what clips it changes size, and a layer's mask clips nothing for AppKit.
    private let shownPart = CALayer()
    private weak var held: NSView?
    /// Where the pointer is on the screen.
    var pointer: () -> CGPoint = { NSEvent.mouseLocation }
    private var pointerWatch: [Any] = []

    init() {
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = true
        // With the toolbar, above the stack's column.
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        animationBehavior = .none
        hidesOnDeactivate = false
        isReleasedWhenClosed = false
        isMovable = false
        autorecalculatesKeyViewLoop = true
        setAccessibilitySubrole(.dialog)
        body.wantsLayer = true
        shownPart.backgroundColor = .black
        shownPart.cornerCurve = .continuous
        shownPart.actions = ["bounds": NSNull(), "position": NSNull(), "cornerRadius": NSNull()]
        body.layer?.mask = shownPart
        glass.addSubview(body)
        glass.addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseMoved, .mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        contentView = glass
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

    override func mouseEntered(with event: NSEvent) { passMouseOnClearPart() }
    override func mouseMoved(with event: NSEvent) { passMouseOnClearPart() }

    private func passMouseOnClearPart() {
        // A drag goes on where it began.
        guard !pointerWatch.isEmpty, NSEvent.pressedMouseButtons == 0, let drawn else { return }
        let point = pointer(), isOnClearPart = drawn.frame.contains(point) && !drawn.covers(point)
        if ignoresMouseEvents != isOnClearPart { ignoresMouseEvents = isOnClearPart }
    }

    override func sendEvent(_ event: NSEvent) {
        let isPress = [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type)
        guard takesKeys || !isPress else { return }
        super.sendEvent(event)
        // A view that follows a drag itself keeps its mouse-up from the monitors.
        if isPress { passMouseOnClearPart() }
    }

    override var canBecomeKey: Bool { takesKeys }
    override var canBecomeMain: Bool { false }
    /// AppKit would move it back onto the screen, and so take the arrow off its pin.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
    override func performClose(_ sender: Any?) { onCancel?() }
    /// AppKit turns the menu's Close off for a window with no close button.
    override func validateMenuItem(_ item: NSMenuItem) -> Bool { item.action == #selector(performClose(_:)) || super.validateMenuItem(item) }
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        item.action == #selector(performClose(_:)) || super.validateUserInterfaceItem(item)
    }

    /// A comment that Tab reaches scrolls into view.
    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let made = super.makeFirstResponder(responder)
        guard made else { return false }
        let view = firstResponder as? NSView
        let row = view.flatMap { sequence(first: $0, next: \.superview).lazy.compactMap { $0 as? CommentRow }.first }
        (held as? PinPopoverColumn)?.focused = row
        if let view, let row { row.scrollToVisible(view.convert(view.bounds, to: row)) }
        return true
    }

    /// What VoiceOver calls it.
    func name(_ name: String) {
        guard name != title else { return }
        title = name
        setAccessibilityLabel(name)
    }

    func hold(_ content: NSView) {
        content.autoresizingMask = []
        body.addSubview(content)
        held = content
    }

    /// The comment as it is drawn at one moment, in whole points.
    struct Drawn: Equatable {
        /// The outline as it is now, smaller than `whole` while the comment opens.
        var outline: PinPopoverOutline
        var whole: PinPopoverOutline
        /// The content's height. What is more than the body's height is cut away at the top.
        var height: CGFloat
        /// The arrow's tip on the screen, y up.
        var tip: CGPoint

        var cut: CGFloat { height - whole.body.height }

        /// The panel's frame, which holds the whole content, y up.
        var frame: NSRect {
            var frame = whole.frame(tip: tip)
            frame.size.height += cut
            return frame
        }

        /// The content, and the top left corner of `outline`, in the panel, y down.
        var content: CGRect { CGRect(origin: whole.bodyInPanel.origin, size: CGSize(width: whole.body.width, height: height)) }
        var corner: CGPoint {
            let frame = frame, outline = outline.frame(tip: tip)
            return CGPoint(x: outline.minX - frame.minX, y: frame.maxY - outline.maxY)
        }

        /// Whether `point`, on the screen, is on the body or its arrow.
        func covers(_ point: CGPoint) -> Bool {
            let shown = outline.frame(tip: tip)
            return shown.contains(point) && outline.path.contains(CGPoint(x: point.x - shown.minX, y: shown.maxY - point.y))
        }
    }

    private var drawn: Drawn?

    func draw(_ next: Drawn) {
        let frame = next.frame
        // The editor's window carries this one with it, so the same tip may need another place.
        guard next != drawn || self.frame != frame else { return }
        let corner = next.corner, content = next.content
        let reshaped = next.outline != drawn?.outline || corner != drawn?.corner || content != drawn?.content
        drawn = next
        defer { passMouseOnClearPart() }
        guard reshaped else {
            setFrameOrigin(frame.origin)
            return
        }
        glass.cut(to: next.outline, at: corner, in: frame.size)
        shownPart.cornerRadius = min(next.outline.corner, next.outline.body.height / 2)
        shownPart.frame = next.outline.bodyInPanel.offsetBy(dx: corner.x - content.minX, dy: corner.y - content.minY)
        if body.frame != content {
            body.frame = content
            held?.frame = body.bounds
        }
        // Laid out and drawn once, with the rest of the refresh.
        setFrame(frame, display: false)
        glass.layoutSubtreeIfNeeded()
        invalidateShadow()
    }
}

/// What a system popover is made of, cut to the comment's outline: Liquid Glass, or its material before macOS 26.
@MainActor
final class PinPopoverGlass: NSView {
    private let shape = OutlineModel()
    private let material: NSVisualEffectView?
    private let shade = GlassShadeView()

    init() {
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
        glass.autoresizingMask = [.width, .height]
        glass.setAccessibilityHidden(true)
        addSubview(glass)
        shade.autoresizingMask = [.width, .height]
        addSubview(shade)
    }

    @available(*, unavailable)
    required init?(coder: NSCoder) { fatalError("init(coder:) has not been implemented") }

    override var isFlipped: Bool { true }

    /// `outline` with its top left corner at `corner`, in a panel of `size`.
    func cut(to outline: PinPopoverOutline, at corner: CGPoint, in size: CGSize) {
        var move = CGAffineTransform(translationX: corner.x, y: corner.y)
        let path = outline.path.copy(using: &move) ?? outline.path
        shape.path = Path(path)
        shade.outline = path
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

/// The comment's body and its arrow as one outline, y down, from the panel's top left corner.
struct PinPopoverOutline: Equatable {
    var side: PinPopoverPlace.Side
    var body: CGSize
    /// The arrow's middle along its edge, from the body's top or left.
    var along: CGFloat
    /// How far the arrow reaches out of the body.
    var arrow: CGFloat
    var corner: CGFloat

    /// The arrow's half-width at its foot is this many times how far it reaches, as a system popover's is.
    static let footShare: CGFloat = 16 / 11

    var panelSize: CGSize {
        side.isBeside ? CGSize(width: body.width + arrow, height: body.height) : CGSize(width: body.width, height: body.height + arrow)
    }

    var bodyInPanel: CGRect {
        CGRect(origin: CGPoint(x: side == .right ? arrow : 0, y: side == .under ? arrow : 0), size: body)
    }

    /// The panel's frame on the screen, y up, with the arrow's tip at `tip`.
    func frame(tip: CGPoint) -> NSRect {
        let size = panelSize, origin = switch side {
        case .right: CGPoint(x: tip.x, y: tip.y + along - size.height)
        case .left: CGPoint(x: tip.x - size.width, y: tip.y + along - size.height)
        case .under: CGPoint(x: tip.x - along, y: tip.y - size.height)
        case .over: CGPoint(x: tip.x - along, y: tip.y)
        }
        return NSRect(origin: origin, size: size)
    }

    var path: CGPath {
        let scale = arrow / 11, length = side.isBeside ? body.height : body.width, depth = side.isBeside ? body.width : body.height
        let round = min(corner, body.height / 2)
        // Drawn with the arrow on the top edge, then turned to its side.
        let path = CGMutablePath()
        func at(_ from: CGPoint, _ way: CGFloat) -> CGPoint { CGPoint(x: along + way * from.x, y: arrow - from.y) }
        let before = Shoulder(room: along, round: round, scale: scale), after = Shoulder(room: length - along, round: round, scale: scale)
        path.move(to: at(before.end, -1))
        path.addCurve(to: at(before.cornerStart, -1), control1: at(before.cornerControls.1, -1), control2: at(before.cornerControls.0, -1))
        path.addLine(to: at(before.foot, -1))
        path.addCurve(to: at(before.flank, -1), control1: at(before.footControls.1, -1), control2: at(before.footControls.0, -1))
        func tip(_ x: CGFloat, _ y: CGFloat) -> CGPoint { at(CGPoint(x: x * scale, y: y * scale), 1) }
        path.addLine(to: tip(-4.3, 8.9))
        path.addCurve(to: tip(0, 11), control1: tip(-2.7, 10.5), control2: tip(-1.4, 11))
        path.addCurve(to: tip(4.3, 8.9), control1: tip(1.4, 11), control2: tip(2.7, 10.5))
        path.addLine(to: at(after.flank, 1))
        path.addCurve(to: at(after.foot, 1), control1: at(after.footControls.0, 1), control2: at(after.footControls.1, 1))
        path.addLine(to: at(after.cornerStart, 1))
        path.addCurve(to: at(after.end, 1), control1: at(after.cornerControls.0, 1), control2: at(after.cornerControls.1, 1))
        let bottom = arrow + depth
        path.addArc(tangent1End: CGPoint(x: length, y: bottom), tangent2End: CGPoint(x: 0, y: bottom), radius: round)
        path.addArc(tangent1End: CGPoint(x: 0, y: bottom), tangent2End: CGPoint(x: 0, y: 0), radius: round)
        path.closeSubpath()
        var turn = switch side {
        case .under: CGAffineTransform.identity
        case .over: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: 0, ty: bottom)
        case .right: CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: 0)
        case .left: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: bottom, ty: 0)
        }
        return path.copy(using: &turn) ?? path
    }

    /// The outline from one flank of the arrow round the corner on that side, as a system popover's: a foot,
    /// the edge and the corner, or one sweep from the flank into the corner where the arrow is near it. Points
    /// are along the edge from the arrow's middle, and out from the edge.
    private struct Shoulder {
        var flank: CGPoint
        var footControls: (CGPoint, CGPoint)
        var foot: CGPoint
        var cornerStart: CGPoint
        var cornerControls: (CGPoint, CGPoint)
        var end: CGPoint

        /// `room`: from the arrow's middle to the end of its edge.
        init(room: CGFloat, round: CGFloat, scale: CGFloat) {
            let flank = CGPoint(x: 11.1 * scale, y: 2.1 * scale), half = 11 * scale * PinPopoverOutline.footShare
            let room = max(room, flank.x + scale), tight = min(round, max(0, room - half))
            // A circle's quarter as one curve.
            let handle = tight * 0.4477
            let edge = [CGPoint(x: 12.2 * scale, y: scale), CGPoint(x: 13.4 * scale, y: 0), CGPoint(x: half, y: 0),
                        CGPoint(x: max(half, room - tight), y: 0), CGPoint(x: max(half, room - handle), y: 0),
                        CGPoint(x: room, y: -handle), CGPoint(x: room, y: -tight)]
            let reach = (room - flank.x) * 0.4
            let one = CGPoint(x: flank.x + reach, y: flank.y - reach), two = CGPoint(x: room, y: -room * 0.33), end = CGPoint(x: room, y: -room * 0.65)
            let first = Self.between(flank, one, 0.5), middle = Self.between(one, two, 0.5), last = Self.between(two, end, 0.5)
            let into = Self.between(first, middle, 0.5), outOf = Self.between(middle, last, 0.5), join = Self.between(into, outOf, 0.5)
            let sweep = [first, into, join, join, outOf, last, end]
            let share = min(max((half + round - room) / (7 * scale), 0), 1)
            let points = zip(edge, sweep).map { Self.between($0, $1, share) }
            self.flank = flank
            footControls = (points[0], points[1])
            foot = points[2]
            cornerStart = points[3]
            cornerControls = (points[4], points[5])
            self.end = points[6]
        }

        private static func between(_ a: CGPoint, _ b: CGPoint, _ share: CGFloat) -> CGPoint {
            CGPoint(x: a.x + (b.x - a.x) * share, y: a.y + (b.y - a.y) * share)
        }
    }
}

final class FlippedView: NSView {
    override var isFlipped: Bool { true }
}
