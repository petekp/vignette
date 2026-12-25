import AppKit
import QuartzCore

/// Dims the display a person comments on, but for an opening round the pin being placed, until they write.
/// `LiveInk+Veil.swift` says when. One veil shows at a time, and the one before it fades out as it comes in.
@MainActor
final class LiveVeil {
    /// The veil that is up or lifting.
    private struct Shown {
        let pin: Mark.ID
        let display: CGDirectDisplayID
        let drawing: LiveVeilDrawing
        var lifting = false
    }

    private var shown: Shown?
    private var panels: [CGDirectDisplayID: LiveVeilPanel] = [:]
    /// The chord is held, so a press may need a panel at once.
    private var isHeldReady = false
    /// The pin the last veil lifted from. A drag that goes on after it does not bring the veil back.
    private var lastLifted: Mark.ID?
    private var answered: Set<LiveAsks.Ask.ID> = []
    /// From the pin being placed until its veil lifts.
    private var appWatch: LiveVeilAppWatch?
    private var screenshotWatch: LiveVeilScreenshotWatch?
    private var steps = 0
    private var worstStep: CFTimeInterval = 0

    /// The pin the veil is up for. Nil once it lifts.
    var pin: Mark.ID? { shown.flatMap { $0.lifting ? nil : $0.pin } }

    // MARK: Panels

    /// Puts a clear panel on each of `screens`, so a press neither waits for one nor adds a window between an
    /// ask's list of windows and its picture. Answers whether any is new, which is then in front of the
    /// surfaces at its level.
    @discardableResult
    func holdReady(on screens: [(CGDirectDisplayID, NSScreen)]) -> Bool {
        LiveVeilEdge.makeReady()
        isHeldReady = true
        return screens.map { putUp(on: $0.1, display: $0.0) }.contains(true)
    }

    func letGo() {
        isHeldReady = false
        closeIdle()
    }

    /// Puts the panel that shows a veil in front of its level. Answers whether there is one.
    func comeForward() -> Bool {
        guard let panel = shown.flatMap({ panels[$0.display] }), panel.isOnActiveSpace else { return false }
        panel.orderFrontRegardless()
        return true
    }

    private func putUp(on screen: NSScreen, display: CGDirectDisplayID) -> Bool {
        if let panel = panels[display] {
            if panel.isOnActiveSpace, panel.frame == screen.frame { return false }
            retire(panel, of: display)
        }
        panels[display] = LiveVeilPanel(screen: screen)
        return true
    }

    /// A display that went or took another size loses its panel. The Dock changing size leaves the frames alone.
    func screensChanged(to frames: [CGDirectDisplayID: CGRect]) {
        for (display, panel) in panels where frames[display] != panel.frame { retire(panel, of: display) }
    }

    /// Takes a panel whose screen changed or whose Space was left out of use. Its veil goes with it.
    private func retire(_ panel: LiveVeilPanel, of display: CGDirectDisplayID) {
        panels[display] = nil
        if shown?.display == display { shown = nil }
        panel.close()
    }

    private func closeIdle() {
        guard !isHeldReady else { return }
        for (display, panel) in panels where panel.isEmpty {
            panels[display] = nil
            panel.close()
        }
    }

    // MARK: Showing

    /// Shows the veil for `pin` with `opening`, in global top-left points, on `screen`. For the pin it is up for,
    /// the opening moves there with each step of a drag, and fades over to it once the pin is `placed`. Answers
    /// whether its panel is new, as `holdReady` does. `strength` is read as the veil comes up and as the pin is
    /// placed, since reading the page under a large area on every step of a drag takes the main thread's time.
    @discardableResult
    func show(_ opening: LiveVeilOpening, for pin: Mark.ID, on screen: NSScreen, display: CGDirectDisplayID, strength: @autoclosure () -> CGFloat, placed: Bool) -> Bool {
        guard pin != lastLifted else { return false }
        let began = CACurrentMediaTime()
        defer { count(since: began) }
        if let shown, shown.pin == pin, shown.display == display {
            if placed { settle(on: opening, strength: strength()) } else { shown.drawing.move(to: opening) }
            return false
        }
        let isNew = putUp(on: screen, display: display)
        stopWatching()
        steps = 0
        worstStep = 0
        let strength = strength()
        replace(with: opening, for: pin, on: display, strength: strength, over: Self.fadeIn)
        Log.write("[live-ink] veil up strength=\(String(format: "%.2f", strength))")
        return isNew
    }

    /// Widens the opening to keep `rect` clear, as the comment field or the sessions an `@` lists come up there.
    /// A veil already lifting takes it in too, so the list is not under what is left of it.
    func takeIn(_ rect: CGRect, for pin: Mark.ID) {
        guard let shown, shown.pin == pin else { return }
        let began = CACurrentMediaTime()
        settle(on: shown.drawing.opening.taking(in: rect), strength: shown.drawing.strength)
        count(since: began)
    }

    /// `pin` is placed, on a window of `pinnedOn`: the veil lifts once the person turns to another app or takes a
    /// screenshot.
    func liftOnceAway(from pin: Mark.ID, pinnedOn: pid_t?, returningTo: pid_t?) {
        guard self.pin == pin, appWatch == nil else { return }
        let began = CACurrentMediaTime()
        defer { count(since: began) }
        appWatch = LiveVeilAppWatch(pinnedOn: pinnedOn, returningTo: returningTo) { [weak self] in
            self?.lift(because: "another app came to the front")
        }
        screenshotWatch = LiveVeilScreenshotWatch { [weak self] in self?.goAtOnce(because: "a screenshot started") }
    }

    /// Lifts the veil with no fade and closes every panel, so macOS's window picker finds none of them.
    func goAtOnce(because reason: String) {
        lift(because: reason)
        for (display, panel) in panels { retire(panel, of: display) }
    }

    private func stopWatching() {
        appWatch = nil
        screenshotWatch = nil
    }

    /// Lifts the veil that is up for one of `pins`, or any with nil.
    func lift(from pins: Set<Mark.ID>? = nil, because reason: String) {
        guard var lifting = shown, !lifting.lifting, pins?.contains(lifting.pin) ?? true else { return }
        lifting.lifting = true
        lastLifted = lifting.pin
        stopWatching()
        shown = lifting
        retire(lifting, duration: Self.fadeOut)
        Log.write("[live-ink] veil lifted: \(reason) steps=\(steps) worst=\(Int(worstStep * 1_000_000))us")
    }

    /// Ask `id`'s answer has words to read. It is drawn again as they stream in and at each stop of its tour, so
    /// only the first time lifts the veil: a pin placed later is the person's newer place.
    func answerCame(for id: LiveAsks.Ask.ID) {
        if answered.insert(id).inserted { lift(because: "an answer came") }
    }

    var stateJSON: [String: Any]? {
        guard let shown else { return nil }
        let frame = shown.drawing.opening.frame
        return ["opening": [frame.minX, frame.minY, frame.width, frame.height].map { Int($0.rounded()) },
                "strength": Double(shown.drawing.strength), "lifting": shown.lifting, "display": Int(shown.display)]
    }

    // MARK: Parts

    // Live ink's demo takes these too (`InkDemoVeil`).
    static var fadeIn: CFTimeInterval { Settings.shared.data.ui.liveInkVeilFade * Settings.shared.fadeScale }
    static var fadeOut: CFTimeInterval { Settings.shared.data.ui.liveInkVeilLift * Settings.shared.fadeScale }
    /// As long as the comment field takes to fade in, so its place is clear by the time it is there.
    static var fadeOver: CFTimeInterval { HangingPopover.fadeIn * Settings.shared.fadeScale }
    /// How long the opening takes to close in as the veil comes in, at full motion.
    static let closing: CFTimeInterval = 0.45
    /// How long it takes to widen while the veil lifts, so it is there well before the lift ends.
    private static let wideningInLift: CFTimeInterval = 0.15
    /// How much wider the opening is on each side as the veil comes in.
    static let widening: CGFloat = 90

    private func bringIn(_ opening: LiveVeilOpening, for pin: Mark.ID, on display: CGDirectDisplayID, strength: CGFloat, over duration: CFTimeInterval) {
        guard let panel = panels[display] else { return }
        let drawing = LiveVeilDrawing(opening, over: panel.frame.size)
        panel.add(drawing)
        if shown?.pin != pin { drawing.closeIn(from: Self.widening, duration: Self.closing * Settings.shared.motionScale) }
        drawing.fade(to: strength, duration: duration)
        shown = Shown(pin: pin, display: display, drawing: drawing)
    }

    /// The new veil is in before the old one goes, since a panel with nothing on it closes.
    private func replace(with opening: LiveVeilOpening, for pin: Mark.ID, on display: CGDirectDisplayID, strength: CGFloat, over duration: CFTimeInterval) {
        let old = shown
        bringIn(opening, for: pin, on: display, strength: strength, over: duration)
        // A second fade would end the first, which takes the veil away as it ends.
        if let old, !old.lifting { retire(old, duration: duration) }
    }

    /// Brings the opening to `opening`: a veil with it fades in over the one before. On a spring, the soft edge would
    /// pass over the comment field as the field fades in. One that is lifting has a spring, since a new veil would dim
    /// the page again.
    private func settle(on opening: LiveVeilOpening, strength: CGFloat) {
        guard let shown else { return }
        if shown.lifting {
            let motion = Settings.shared.motionScale
            if motion > 0 { shown.drawing.ease(to: opening, duration: Self.wideningInLift * motion) }
        } else if opening != shown.drawing.opening {
            replace(with: opening, for: shown.pin, on: shown.display, strength: strength, over: Self.fadeOver)
        } else if strength != shown.drawing.strength {
            shown.drawing.fade(to: strength, duration: Self.fadeOver)
        }
    }

    private func retire(_ old: Shown, duration: CFTimeInterval) {
        old.drawing.fade(to: 0, duration: duration) { [weak self] in
            MainActor.assumeIsolated {
                guard let self else { return }
                old.drawing.root.removeFromSuperlayer()
                if self.shown?.drawing === old.drawing { self.shown = nil }
                self.closeIdle()
            }
        }
    }

    private func count(since began: CFTimeInterval) {
        steps += 1
        worstStep = max(worstStep, CACurrentMediaTime() - began)
    }
}

/// The veil's window over one display: clear, passing every press through, and on the Space it was put up on.
///
/// It stays at level 1, over ordinary windows and under live ink's own surface at rest, the dim, menus, the menu
/// bar and the Dock. The surface cannot hold the veil: it rises over menus with the chord and drops with it, and
/// the menu bar would darken and clear in a frame. A window's overlay cannot either, since it covers only its window.
@MainActor
final class LiveVeilPanel: NSPanel {
    private let content = FlippedView(frame: .zero)

    init(screen: NSScreen) {
        super.init(contentRect: screen.frame, styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        isOpaque = false
        backgroundColor = .clear
        hasShadow = false
        level = LiveInkOverlay.restingLevel
        ignoresMouseEvents = true
        isReleasedWhenClosed = false
        hidesOnDeactivate = false
        animationBehavior = .none
        collectionBehavior = [.fullScreenAuxiliary, .transient, .ignoresCycle]
        content.wantsLayer = true
        contentView = content
        setFrame(screen.frame, display: false)
        orderFrontRegardless()
    }

    override var canBecomeKey: Bool { false }
    override var canBecomeMain: Bool { false }
    override func constrainFrameRect(_ frameRect: NSRect, to screen: NSScreen?) -> NSRect { frameRect }

    var isEmpty: Bool { content.layer?.sublayers?.isEmpty ?? true }

    /// Puts `drawing`, in global top-left points, over what is there.
    func add(_ drawing: LiveVeilDrawing) {
        let origin = StateReport.flipped(frame).origin
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        drawing.root.position = CGPoint(x: -origin.x, y: -origin.y)
        content.layer?.addSublayer(drawing.root)
        CATransaction.commit()
    }

    private final class FlippedView: NSView {
        override var isFlipped: Bool { true }
    }
}
