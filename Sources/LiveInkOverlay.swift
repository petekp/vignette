import AppKit
import QuartzCore

/// One screen's surface for live ink on one Space: a borderless, non-activating panel over the whole
/// screen that shows the marks, and while the chord is held takes every press there to draw them. It
/// does not join other Spaces, so macOS keeps it, and its marks, on the Space it was put up on.
/// Screenshots, recordings and screen sharing show it as the person sees it.
///
/// At rest it sits at `restingLevel`, just above ordinary windows and below the dim and Vignette's
/// floating windows, so the stack and the annotator cover the marks; so do menus, the Dock and other
/// apps' floating windows. It passes every press through then. Inking raises it to `.screenSaver`,
/// over all of those. While inking, `LiveInkTap` takes the pointer's events before they reach any
/// window and hands them to `take`; the overlay's own events are the way in only when macOS refused
/// the tap.
@MainActor
final class LiveInkOverlay: NSPanel {
    /// Level 1: above normal windows (0), below the dim (2) and Vignette's floating windows.
    static let restingLevel = NSWindow.Level(rawValue: 1)

    /// The screen it covers.
    let display: CGDirectDisplayID
    /// The stroke so far, in global top-left points, as it grows.
    var onStrokeMoved: (([CGPoint]) -> Void)? {
        get { canvas.onStrokeMoved }
        set { canvas.onStrokeMoved = newValue }
    }
    /// A finished stroke, in global top-left points.
    var onStroke: (([CGPoint]) -> Void)? {
        get { canvas.onStroke }
        set { canvas.onStroke = newValue }
    }
    /// The pointer moved while inking with no press down, in global top-left points.
    var onHover: ((CGPoint) -> Void)? {
        get { canvas.onHover }
        set { canvas.onHover = newValue }
    }

    /// Takes `input` as the canvas takes its own events: a press starts a stroke here, which its drags
    /// and its release go on and end.
    func take(_ input: Input) { canvas.take(input) }

    /// Whether `LiveInkTap` takes this overlay's presses, so a press that reaches the overlay itself is
    /// one the tap missed.
    var tapTakesPresses = false

    private let canvas: Canvas
    /// Taking presses to draw, holding the pointer field up, and keeping ink drawn over a menu above it:
    /// each raises it to the inking level.
    private var takesInk = false
    private var holdsField = false
    private var notice: LiveNotice?
    private var keptAboveMenus = false

    /// Comes up at once, on the Space that is active now.
    init(screen: NSScreen, display: CGDirectDisplayID) {
        self.display = display
        canvas = Canvas(frame: CGRect(origin: .zero, size: screen.frame.size), scale: screen.backingScaleFactor)
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = Self.restingLevel
        collectionBehavior = [.fullScreenAuxiliary, .stationary, .ignoresCycle]
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        contentView = canvas
        canvas.marksLayer.host = canvas
        fit(to: screen)
        orderFrontRegardless()
    }

    /// Covers `screen` again after the screens changed, keeping its Space and its marks.
    func fit(to screen: NSScreen) {
        setFrame(screen.frame, display: false)
        canvas.fit(origin: CGPoint(x: screen.frame.minX, y: StateReport.primaryHeight - screen.frame.maxY))
        canvas.field.place(on: screen)
    }

    /// The screen it covers, in global top-left points, the marks' coordinates.
    var globalFrame: CGRect { CGRect(origin: canvas.origin, size: frame.size) }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// A press is down here and its stroke is not finished.
    var isTracking: Bool { canvas.isTracking }

    /// Closes the overlay once `fade` has passed and the pointer field and the notice have faded out, so
    /// none is cut short. Ordering it out instead would lose its Space: ordered in again, it comes up on
    /// the active one.
    func close(after fade: TimeInterval) {
        let noticeUp = notice?.superview != nil
        notice?.hide()
        let fade = max(fade, noticeUp ? LiveNotice.fade : 0, canvas.penFadeLeft)
        let closeWhenHidden = { [weak self] in self?.canvas.field.whenHidden { [weak self] in self?.close() } }
        guard fade > 0 else { closeWhenHidden(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + fade) { closeWhenHidden() }
    }

    /// Whether this screen takes presses to draw. Once `ignoresMouseEvents` has been set, the window
    /// takes every press with it off, over clear pixels too. Stopping drops a stroke under way.
    func setInking(_ inking: Bool) {
        if !inking { canvas.cancelStroke() }
        takesInk = inking
        raise()
        ignoresMouseEvents = !inking
    }

    /// Fades out this screen's part of a stroke no mark takes over.
    func fadePen() { canvas.fadePen() }

    /// Finishes the stroke under way with the points it has, as its release would.
    func endStroke() { canvas.endStroke() }

    /// `drawingOn` names the marks that draw themselves on as they appear, in the order of `marks`.
    func show(_ marks: [Mark], markStyle: MarkStyle, textStyle: TextStyle, drawingOn: Set<Mark.ID> = [], pulsing: Set<Mark.ID> = [],
              finishing: [Mark.ID: LiveMarksLayer.Finish] = [:], overDark: Set<Mark.ID> = [], hands: [Mark.ID: InkHand] = [:]) {
        canvas.marksLayer.show(marks, markStyle: markStyle, textStyle: textStyle, drawingOn: drawingOn, pulsing: pulsing,
                               finishing: finishing, overDark: overDark, hands: hands)
    }

    /// The stroke being drawn on any screen, in global top-left points, so one that crosses onto
    /// this screen shows here too. Past `longest` points of line, its start recedes.
    func showPen(_ points: [CGPoint], longest: CGFloat, markStyle: MarkStyle) {
        canvas.showPen(points, longest: longest, markStyle: markStyle)
    }

    /// Says `text` beside `point`, in global top-left points, for a few seconds. A notice already up is
    /// replaced.
    func showNotice(_ text: String, at point: CGPoint) {
        notice?.hide()
        let view = LiveNotice(text: text)
        canvas.addSubview(view)
        view.show(beside: CGPoint(x: point.x - canvas.origin.x, y: point.y - canvas.origin.y), within: canvas.bounds)
        notice = view
    }

    /// The input's levels while live ink listens, which the pointer field shows.
    func hearVoice(_ levels: [Float]) { canvas.field.hear(levels) }

    /// Holds the pointer field up in `ui`'s settings, or lets it go. Held, it raises the overlay to the
    /// inking level without taking presses.
    func holdField(_ on: Bool, ui: UITweaks) {
        holdsField = on
        raise()
        canvas.field.apply(ui)
        canvas.field.show(on)
    }

    /// Keeps it at the inking level once inking has stopped, passing every press through, so ink drawn
    /// over a menu stays above the menu until it has closed.
    func keepAboveMenus(_ on: Bool) {
        keptAboveMenus = on
        raise()
    }

    private func raise() {
        level = takesInk || holdsField || keptAboveMenus ? .screenSaver : Self.restingLevel
    }

    override func close() {
        canvas.field.tearDown()
        super.close()
    }

    func preview(_ preview: LiveMarksLayer.Preview?) { canvas.marksLayer.preview(preview) }

    func popover(of id: Mark.ID) -> ReplyPopover? { canvas.marksLayer.popover(of: id) }

    /// The layer that draws the marks, in global top-left points.
    var marks: LiveMarksLayer { canvas.marksLayer }
}
