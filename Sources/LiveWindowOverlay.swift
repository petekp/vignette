import AppKit
import QuartzCore

/// The overlay of one window with marks: clear, borderless, ordered just above its window or floating
/// over it (`LiveWindows.Lift`), never taking a press, and shown in captures as the screen's overlay is.
@MainActor
final class WindowOverlay: NSPanel {
    let marks: LiveMarksLayer
    private let content: FlippedView
    /// The window's top-left in the overlay, where the marks' coordinates start.
    private var windowOffset = CGVector.zero
    /// Where its marks are cut out (`cut`), in global top-left points.
    private(set) var cuts: [CGRect] = []
    /// The cuts in the overlay, and its size.
    private var cut: (frames: [CGRect], size: CGSize) = ([], .zero)

    init(target: CGWindowID) {
        let scale = NSScreen.main?.backingScaleFactor ?? 2
        marks = LiveMarksLayer(scale: scale)
        content = FlippedView(frame: .zero)
        super.init(contentRect: .zero, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = .normal
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.moveToActiveSpace, .fullScreenAuxiliary, .transient, .ignoresCycle]
        content.wantsLayer = true
        contentView = content
        content.layer?.addSublayer(marks)
        marks.host = content
        passOverInWindowScreenshots()
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Leaves its window first: a window orders its children back in whenever it is ordered in.
    override func close() {
        parent?.removeChildWindow(self)
        super.close()
    }

    /// The marks are laid out from the frame `place` asks for, so the overlay takes it as asked. AppKit
    /// would move a frame that reaches above the menu bar down below it, and the marks with it.
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    /// Covers `extent`, in global top-left points, with the marks' coordinates starting at the
    /// window's top-left, `window`.
    func place(over window: CGRect, extent: CGRect) {
        let scale = screen?.backingScaleFactor ?? NSScreen.main?.backingScaleFactor ?? 2
        marks.setScale(scale)
        windowOffset = CGVector(dx: window.minX - extent.minX, dy: window.minY - extent.minY)
        setFrame(StateReport.fromTopLeft(extent, primaryHeight: StateReport.primaryHeight), display: false)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        marks.position = CGPoint(x: windowOffset.dx, y: windowOffset.dy)
        CATransaction.commit()
        marks.placePopovers()
        marks.keepPopoversOnScreen()
    }

    /// Moves with the window, keeping its size and the marks where they are in it.
    func move(over window: CGRect) {
        let origin = CGPoint(x: window.minX - windowOffset.dx, y: window.minY - windowOffset.dy)
        let appKit = StateReport.fromTopLeft(CGRect(origin: origin, size: frame.size), primaryHeight: StateReport.primaryHeight)
        setFrameOrigin(appKit.origin)
        marks.keepPopoversOnScreen()
    }

    /// Leaves the marks out where `frames` lie, in global top-left points: the windows its app has over its own.
    func cut(out frames: [CGRect]) {
        let own = StateReport.flipped(frame)
        cuts = frames.filter(own.intersects)
        let local = cuts.map { $0.offsetBy(dx: -own.minX, dy: -own.minY) }
        guard local != cut.frames || (!local.isEmpty && own.size != cut.size) else { return }
        cut = (local, own.size)
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        if local.isEmpty {
            content.layer?.mask = nil
        } else {
            let mask = (content.layer?.mask as? CAShapeLayer) ?? CAShapeLayer()
            mask.path = local.reduce(CGPath(rect: CGRect(origin: .zero, size: own.size), transform: nil)) { $0.subtracting(CGPath(rect: $1, transform: nil)) }
            content.layer?.mask = mask
        }
        CATransaction.commit()
        // Drawn before the overlay is ordered over those windows, which takes effect at once.
        CATransaction.flush()
    }

    private final class FlippedView: NSView {
        override var isFlipped: Bool { true }
    }
}
