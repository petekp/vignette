import AppKit
import QuartzCore

/// One screen's surface for live ink on one Space: a borderless, non-activating panel over the whole
/// screen that shows the marks, over every window while the chord is held. It
/// does not join other Spaces, so macOS keeps it, and its marks, on the Space it was put up on.
/// Screenshots, recordings and screen sharing show it as the person sees it, but for a screenshot of one window on
/// macOS 27 (`passOverInWindowScreenshots`).
///
/// At rest it sits at `restingLevel`, just above ordinary windows and below the dim and Vignette's
/// floating windows, so the stack and the annotator cover the marks; so do menus, the Dock and other
/// apps' floating windows. Inking raises it to `.screenSaver`, over all of those. While inking,
/// `LiveInkTap` takes the pointer's events before they reach any window, and the overlay passes the
/// pointer through, as it does at rest: the window server tells an app that the pointer left as soon as
/// a window over it takes the pointer, and the app then drops what it showed under it, such as a link's
/// hover colour. The overlay takes the pointer itself only while inking with no tap.
@MainActor
final class LiveInkOverlay: NSPanel {
    /// Level 1: above normal windows (0), below the dim (2) and Vignette's floating windows.
    static let restingLevel = NSWindow.Level(rawValue: 1)

    let display: CGDirectDisplayID
    var onInput: ((Input) -> Void)? {
        get { canvas.onInput }
        set { canvas.onInput = newValue }
    }

    /// Whether `LiveInkTap` takes the pointer's events. Without it the overlay takes them while inking.
    var tapTakesPresses = false {
        didSet { takeOrPassPointer() }
    }

    private let canvas: Canvas
    private var takesInk = false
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
        passOverInWindowScreenshots()
        orderFrontRegardless()
    }

    /// Covers `screen` again after the screens changed, keeping its Space and its marks.
    func fit(to screen: NSScreen) {
        setFrame(screen.frame, display: false)
        canvas.fit(origin: CGPoint(x: screen.frame.minX, y: StateReport.primaryHeight - screen.frame.maxY))
    }

    /// The screen it covers, in global top-left points, the marks' coordinates.
    var globalFrame: CGRect { CGRect(origin: canvas.origin, size: frame.size) }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }

    /// Closes the overlay once `fade` has passed and the notice and a popover on it have faded out, so
    /// none is cut short. Ordering it out instead would lose its Space: ordered in again, it comes up on
    /// the active one.
    func close(after fade: TimeInterval) {
        let noticeUp = notice?.superview != nil
        notice?.hide()
        let fade = max(fade, noticeUp ? LiveNotice.fade : 0, popoverLeave)
        guard fade > 0 else { close(); return }
        DispatchQueue.main.asyncAfter(deadline: .now() + fade) { [weak self] in self?.close() }
    }

    /// Whether presses on this screen place pins. Set `tapTakesPresses` first, so the overlay never takes
    /// the pointer for a moment in between.
    func setInking(_ inking: Bool) {
        takesInk = inking
        raise()
        takeOrPassPointer()
    }

    /// Once `ignoresMouseEvents` has been set, the window takes every press with it off, over clear pixels too.
    private func takeOrPassPointer() {
        let takesPointer = takesInk && !tapTakesPresses
        if ignoresMouseEvents == takesPointer { ignoresMouseEvents = !takesPointer }
    }

    func show(_ marks: [Mark], markStyle: MarkStyle, textStyle: TextStyle, drawingOn: Set<Mark.ID> = [], heldBack: Set<Mark.ID> = [],
              pulsing: Set<Mark.ID> = [], failed: Set<Mark.ID> = [], finishing: [Mark.ID: LiveMarksLayer.Finish] = [:],
              overDark: Set<Mark.ID> = []) {
        canvas.marksLayer.show(marks, markStyle: markStyle, textStyle: textStyle, drawingOn: drawingOn, heldBack: heldBack, pulsing: pulsing,
                               failed: failed, finishing: finishing, overDark: overDark)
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

    /// Keeps it at the inking level once inking has stopped, passing every press through, so a pin placed
    /// over a menu stays above the menu until it has closed.
    func keepAboveMenus(_ on: Bool) {
        keptAboveMenus = on
        raise()
    }

    /// The pin this surface was handing off is on its window, or gone.
    func endHandOff(_ id: Mark.ID, fading: Bool) {
        if fading { marks.cancelHandOff(id) } else { marks.endHandOff(id) }
        raise()
    }

    private func raise() {
        // Lower, a pin still drawn here would be behind Vignette's floating windows, which it can be placed on.
        let isRaised = takesInk || keptAboveMenus || marks.isHandingOff
        let drops = !isRaised && level != Self.restingLevel
        level = isRaised ? .screenSaver : Self.restingLevel
        // A window whose level drops lands behind the others there, and so behind the veil (`LiveVeilPanel`).
        if drops, isVisible, isOnActiveSpace { orderFrontRegardless() }
    }

    func preview(_ picked: Mark.ID?) { canvas.marksLayer.preview(picked) }

    func popover(of id: Mark.ID) -> ReplyPopover? { canvas.marksLayer.popover(of: id) }

    /// The layer that draws the marks, in global top-left points.
    var marks: LiveMarksLayer { canvas.marksLayer }
}

extension NSWindow {
    /// How long a popover that hangs from this window may take to fade as its ask ends, or 0 with none up. AppKit
    /// closes a popover in one frame when its host window closes.
    var popoverLeave: CFTimeInterval {
        childWindows?.contains(where: \.isVisible) == true ? LiveMarksLayer.popoverLeave(.dismissed).fade : 0
    }
}
