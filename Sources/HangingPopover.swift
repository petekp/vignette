import AppKit

/// A popover hung from a view of a live ink overlay, at a rect that moves with one of the overlay's
/// marks: an answer's reply, or the person's note, in a `HangingPanel`. It grows out of its mark and shrinks back into it (`PopoverMotion`), keeps where it hangs, and slides on a
/// spring to hang from another mark or another rect on the same one. It fades as its mark fades, and shows again where it
/// hung when its host's window comes back, since macOS takes a child window off the screen with its parent.
@MainActor
final class HangingPopover {
    enum Hung {
        /// The popover came up, for the first time or after its host's window went and came back.
        case shown
        case moved
        /// Its host's window is not on the screen; it shows once it is (`fade`).
        case waiting
    }

    let panel = HangingPanel()
    /// What it shows, which is in the panel from the first time that is shown.
    var content: NSView?
    /// The panel took another place or size, or its words came into sight.
    var onChange: (() -> Void)?
    private(set) weak var host: NSView?
    /// The edge its place names.
    private var edge: PopoverPlace.Edge?
    /// The edge it hangs on: `edge`, or another while that one has no room on the screen (`keepOnScreen`).
    private(set) var side: PopoverPlace.Edge?
    /// The side it is fading over to.
    private var turningTo: PopoverPlace.Edge?
    /// The panels laid over it, which fade out and in with it as it changes sides.
    private var turningPanels: [NSWindow] = []
    /// The size it takes once it is out of sight between two sides.
    private var sizeAfterTurn: CGSize?
    /// The mark it hangs from, and the rect in the marks' coordinates.
    private var from: (anchor: Mark.ID?, at: CGRect)?
    /// Where it hangs, in the host's coordinates.
    private var rect: CGRect = .zero
    /// The alpha its window shows at, once it is up.
    private(set) var alpha: CGFloat
    /// When a window its mark's app has over its own was last seen to lie over it, while it is out of sight for that (`hide`).
    private var hiddenAt: CFTimeInterval? {
        didSet { panel.passesPresses = passesPointer }
    }
    var isHidden: Bool { hiddenAt != nil }
    /// Hidden, it still lies over the window it gave way to, whose presses it must not take.
    private var passesPointer: Bool { ignoresPointer || isHidden || !motion.isOpen }
    /// The alpha its window shows at now.
    private var shownAlpha: CGFloat { isHidden ? 0 : alpha }
    private var stopped = false
    /// Where it is sliding to, in the host's coordinates.
    private var target: CGRect?
    /// The rect it hangs from now, in the host's coordinates, on its way to `target`.
    private var hungRect: CGRect = .zero
    private lazy var x = Tween(initial: 0) { [weak self] _ in self?.applySlide() }
    private lazy var y = Tween(initial: 0) { [weak self] _ in self?.applySlide() }
    /// The size of its body, which `width` and `height` are on their way to.
    private(set) var size: CGSize = .zero
    private lazy var width = Tween(initial: 0) { [weak self] _ in self?.applySize() }
    private lazy var height = Tween(initial: 0, file: "LiveNoteContent", function: "fit") { [weak self] _ in self?.applySize() }
    /// What its content has room for while the body changes size.
    private var contentRoom: CGSize = .zero
    /// It has a new size to grow to, and its first step comes with the next refresh.
    private(set) var isAboutToGrow = false
    private lazy var motion = PopoverMotion(name: "HangingPopover.motion") { [weak self] _ in self?.place() }
    /// How strongly it shows, on top of its motion, and how strongly while it changes sides.
    private lazy var strength = Tween(initial: alpha) { [weak self] _ in self?.showStrength() }
    private lazy var turning = Tween(initial: 1) { [weak self] _ in self?.showStrength() }

    init(alpha: CGFloat = 1) { self.alpha = alpha }

    var window: NSWindow? { content?.window }

    var isShown: Bool { panel.isVisible && panel.parent != nil }

    /// Shown, and grown far enough out of its mark that its words can be read.
    var isReadable: Bool { isShown && motion.isOpen && motion.shares.seen * motion.shares.words > 0.5 }

    /// Its body, in global top-left points, while it is on the screen.
    var body: CGRect? { isShown ? panel.bodyOnScreen.map(StateReport.flipped) : nil }

    var isSliding: Bool { target != nil }

    /// The pointer passes through it to what is under it, with no cursor of its own, as through a
    /// picture.
    var ignoresPointer = false {
        didSet { panel.passesPresses = passesPointer }
    }

    /// A near-white covers its glass in light appearance, for words that must read over a dark page (`GlassShade.lightCover`).
    var coversLightGlass = false {
        didSet { panel.glass.shade.lightCover = coversLightGlass ? GlassShade.lightCover : 0 }
    }

    /// The rect it hangs from now, in global top-left points: it moves with its mark's window.
    var hungFrom: CGRect? {
        guard let host, let hostWindow = host.window else { return nil }
        return StateReport.flipped(hostWindow.convertToScreen(host.convert(hungRect, to: nil)))
    }

    /// Hangs it from `rect` in `host`, which is `place` in the marks' coordinates. Up already, it
    /// slides there when `animated` and its mark or the rect on it changed, and else goes there at
    /// once, as when the layer moved in its window, or to another host view or another edge.
    @discardableResult
    func hang(from host: NSView, at rect: CGRect, place: PopoverPlace, animated: Bool) -> Hung {
        guard !stopped else { return .waiting }
        let moved = from.map { $0.anchor != place.anchor || $0.at != place.at } ?? false
        let shownHost = self.host
        from = (place.anchor, place.at)
        self.rect = rect
        let reshown = shownHost !== host || place.edge != edge || (moved && place.edge != side)
        self.host = host
        edge = place.edge
        if reshown || !isShown {
            side = place.edge
            endTurn()
        }
        guard isShown, shownHost != nil else { return show() ? .shown : .waiting }
        let motion = animated ? Settings.shared.motionScale : 0
        if reshown {
            stopSlide()
            if shownHost !== host, isHidden {
                // What lay over it is over the window it has left. One over this window hides it again.
                hiddenAt = nil
                fadeStrength(over: Self.fadeIn * Settings.shared.fadeScale)
            }
            hungRect = rect
            putUp()
        } else if motion > 0, moved || isSliding {
            slide(to: rect, duration: Self.slideDuration * motion)
        } else if !isSliding, hungRect != rect {
            hungRect = rect
            self.place()
        }
        return .moved
    }

    /// Shows it over the middle of `host` before it has a place, clear and passing the pointer through, so that
    /// `hang` only moves it.
    func showOutOfSight(over host: NSView) {
        guard !isShown, let window = host.window, window.isVisible, let content else { return }
        panel.hold(content)
        side = .right
        self.place(at: CGRect(x: host.bounds.midX, y: host.bounds.midY, width: 1, height: 1), in: host)
        panel.attach(to: window) { [weak self] in self?.place() }
        panel.passesPresses = passesPointer
    }

    // MARK: Its motion

    /// Grows out of its mark.
    func open(animated: Bool = true) {
        guard !stopped else { return }
        motion.open(animated: animated)
        panel.passesPresses = passesPointer
    }

    /// Shrinks back into its mark after `delay`, and goes for good. `gone` runs once it is off the screen. It holds itself until then.
    func close(after delay: CFTimeInterval = 0, pace: Double = 1, animated: Bool = true, then gone: (@MainActor () -> Void)? = nil) {
        stop()
        let leave: @MainActor () -> Void = { [self] in
            motion.close(pace: pace, animated: animated && isShown) { [self] in
                takeDown()
                gone?()
            }
            panel.passesPresses = passesPointer
        }
        guard delay > 0 else { return leave() }
        DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated(leave) }
    }

    func takeDown() { panel.takeDown() }

    /// Fades it to `target` over `duration`, as its mark fades. Answers true when it came back, shown
    /// again where it hung after its host's window went.
    @discardableResult
    func fade(to target: CGFloat, duration: CFTimeInterval) -> Bool {
        guard !stopped else { return false }
        let changed = target != alpha
        alpha = target
        let back = target > 0 && !isShown && show(from: 0)
        guard changed || back else { return back }
        fadeStrength(over: duration)
        return back
    }

    /// The windows its mark's app has over its own.
    struct Over {
        /// In global top-left points.
        var frames: [CGRect] = []
        /// Another may lie there or open again, so what is out of sight stays so, and the wait to come back starts again.
        var isUnsure = false
        /// They hid it already, as they were in front of it, so it goes at once instead of fading over them.
        var wasInFront = false
    }

    /// Takes it out of sight whole while one of the windows `over` its mark's lies over it, unless it is `inUse`. It comes
    /// back `returnWait` after the last of them went, or at once when in use. Answers whether that changed.
    @discardableResult
    func hide(under over: Over, inUse: Bool, now: CFTimeInterval) -> Bool {
        guard !stopped, isShown else { return false }
        if !inUse, let body, over.frames.contains(where: body.intersects) {
            let wasHidden = isHidden
            hiddenAt = now
            guard !wasHidden else { return false }
            fadeStrength(over: over.wasInFront ? 0 : Self.fadeOut * Settings.shared.fadeScale)
        } else if let since = hiddenAt {
            if over.isUnsure, !inUse { hiddenAt = now }
            guard inUse || (!over.isUnsure && now - since >= Self.returnWait) else { return false }
            hiddenAt = nil
            fadeStrength(over: Self.fadeIn * Settings.shared.fadeScale)
        } else {
            return false
        }
        Log.write("[live-ink] popover \(isHidden ? "hidden under its app's window" : "back")")
        return true
    }

    private func fadeStrength(over duration: CFTimeInterval) { strength.animate(to: shownAlpha, duration: duration) }

    /// The panel shows as strongly as its mark does, as far as it has grown out of it.
    private func showStrength() {
        let seen = min(max(motion.shares.seen, 0), 1) * strength.value * turning.value
        if panel.alphaValue != seen { panel.alphaValue = seen }
        for over in turningPanels where over.parent === panel { over.alphaValue = turning.value }
    }

    /// Carries the popover as it looks now over to how it looks next, glass included: it stays for `delay`, then
    /// cross-fades over `duration`. Called again before that ends, it starts from the next look.
    func fadeLook(after delay: CFTimeInterval, over duration: CFTimeInterval) {
        guard delay > 0 || duration > 0, let layer = frameLayer else { return }
        let fade = CATransition()
        fade.type = .fade
        // Core Animation reads 0 as its own default duration.
        fade.duration = max(duration, 0.001)
        fade.beginTime = layer.convertTime(CACurrentMediaTime(), from: nil) + delay
        fade.fillMode = .backwards
        layer.add(fade, forKey: "look")
    }

    /// Takes the popover off the screen in one frame, before its window closes. The window's alpha alone was applied
    /// up to 0.17 s late, when the main thread was busy with what takes its place.
    func vanish() {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        frameLayer?.opacity = 0
        CATransaction.commit()
        panel.alphaValue = 0
        CATransaction.flush()
    }

    /// The layer that holds the popover's glass and its content.
    private var frameLayer: CALayer? { panel.glass.layer }

    /// It is closing: it moves and shows again no more.
    func stop() {
        stopped = true
        panel.takesKeys = false
        stopSlide()
        endTurn(over: Self.turnIn)
    }

    // MARK: Keeping to the screen

    /// Keeps it on the screen its mark is on, after its mark moved with a window: it slides along its side as far as
    /// a new one would, and fades over to another side when this one has no room. With its mark on
    /// no screen, it stays where it is beside it. `obstacles` are in global top-left points.
    func keepOnScreen(clearOf obstacles: @escaping () -> [CGRect]) {
        guard !stopped, !isSliding, turningTo == nil, isShown, let side else { return }
        let next = sideNow(after: side, clearOf: obstacles)
        if next == side { place() } else { turn(to: next, clearOf: obstacles) }
    }

    /// The visible part of the screen its mark is on, in global top-left points.
    private var screenOfMark: CGRect? {
        guard let at = hungFrom, let screen = StateReport.screen(at: CGPoint(x: at.midX, y: at.midY)) else { return nil }
        return StateReport.flipped(screen.visibleFrame)
    }

    /// Gives its body `size`, on a spring over `duration`, or in the step that shows it on another side while it changes
    /// sides. The content has room for the larger of the two sizes on the way, and the outline shows the part that is there.
    func resize(to size: CGSize, over duration: CFTimeInterval = 0) {
        guard turningTo == nil else { sizeAfterTurn = size; return }
        guard size != self.size else { return }
        let isGrowing = isResizing
        if !isGrowing {
            width.set(self.size.width)
            height.set(self.size.height)
        }
        contentRoom = CGSize(width: max(width.value.rounded(.up), size.width), height: max(height.value.rounded(.up), size.height))
        let was = self.size
        self.size = size
        isAboutToGrow = isShown && duration > 0 && (!isGrowing || isAboutToGrow)
        if was.width != size.width { width.animate(to: size.width, duration: isShown ? duration : 0) }
        if was.height != size.height { height.animate(to: size.height, duration: isShown ? duration : 0) }
    }

    private var isResizing: Bool { size.width != width.value || size.height != height.value }

    private func applySize() {
        let begins = isAboutToGrow
        isAboutToGrow = false
        place()
        // A change too small to move an edge changes nothing on the way.
        if begins || !isResizing { onChange?() }
    }

    private func takeSizeAfterTurn() {
        guard let size = sizeAfterTurn else { return }
        sizeAfterTurn = nil
        self.size = size
        width.set(size.width)
        height.set(size.height)
    }

    /// The side to hang on where its mark is now, coming from `side`.
    private func sideNow(after side: PopoverPlace.Edge, clearOf obstacles: () -> [CGRect]) -> PopoverPlace.Edge {
        guard let at = hungFrom, let visible = screenOfMark else { return side }
        return PopoverPlace.side(size, hungFrom: at, now: side, wanted: edge ?? side, on: visible, clearOf: obstacles)
    }

    /// Fades it out, shows it again on `next` and fades it in there, keeping its window and the keys.
    private func turn(to next: PopoverPlace.Edge, clearOf obstacles: @escaping () -> [CGRect]) {
        guard let window else { return }
        turningTo = next
        turningPanels = window.childWindows ?? []
        Log.write("[live-ink] popover changes sides from=\(side.map { "\($0)" } ?? "none") to=\(next)")
        fadeTurning(to: 0, over: Self.turnOut) { [weak self] in
            guard let self, turningTo == next, !stopped else { return }
            takeSizeAfterTurn()
            // Its window may have moved on meanwhile.
            side = sideNow(after: next, clearOf: obstacles)
            putUp()
            endTurn(over: Self.turnIn)
        }
    }

    private func endTurn(over duration: CFTimeInterval = 0) {
        guard turningTo != nil else { return }
        turningTo = nil
        takeSizeAfterTurn()
        fadeTurning(to: 1, over: duration) { [weak self] in self?.turningPanels = [] }
    }

    private func fadeTurning(to share: CGFloat, over duration: CFTimeInterval, then done: @escaping @MainActor () -> Void) {
        turning.animate(to: share, duration: duration * Settings.shared.fadeScale) { MainActor.assumeIsolated(done) }
    }

    // MARK: Its panel

    /// Shows it where it hangs, at `start`, or at its alpha, when its host's window is on the screen.
    private func show(from start: CGFloat? = nil) -> Bool {
        guard let host, host.window?.isVisible == true else { return false }
        strength.set(start ?? shownAlpha)
        hungRect = rect
        putUp()
        return true
    }

    /// Puts its panel where it hangs, over its host's window, keeping how it shows and the keys.
    private func putUp() {
        guard let window = host?.window, let content else { return }
        panel.hold(content)
        place()
        panel.attach(to: window) { [weak self] in self?.place() }
        panel.passesPresses = passesPointer
    }

    private func place() {
        guard let host, content?.window != nil else { return }
        place(at: hungRect, in: host)
    }

    private func place(at rect: CGRect, in host: NSView) {
        guard let window = host.window, let side else { return }
        let at = StateReport.flipped(window.convertToScreen(host.convert(rect, to: nil)))
        let visible = StateReport.screen(at: CGPoint(x: at.midX, y: at.midY)).map { StateReport.flipped($0.visibleFrame) }
        let body = CGSize(width: width.value.rounded(), height: height.value.rounded())
        let wasReadable = isReadable, was = panel.bodyOnScreen
        panel.draw(HangingPanel.drawn(body, content: isResizing ? contentRoom : size, hungFrom: at, edge: side, on: visible, shares: motion.shares))
        showStrength()
        if panel.bodyOnScreen != was || isReadable != wasReadable { onChange?() }
    }

    private func slide(to rect: CGRect, duration: CFTimeInterval) {
        guard rect != target else { return }
        if target == nil {
            x.set(hungRect.minX)
            y.set(hungRect.minY)
        }
        target = rect
        let settled = { [weak self] in
            guard let self, let target = self.target, self.x.value == target.minX, self.y.value == target.minY else { return }
            self.target = nil
        }
        x.animate(to: rect.minX, duration: duration, completion: settled)
        y.animate(to: rect.minY, duration: duration, completion: settled)
    }

    private func stopSlide() {
        x.stop()
        y.stop()
        target = nil
    }

    private func applySlide() {
        guard let target else { return }
        hungRect = CGRect(origin: CGPoint(x: x.value, y: y.value), size: target.size)
        place()
    }

    /// How long it takes to move to another mark, at full motion: as long as a focus takes to come
    /// in, so a tour's reply arrives as its next target sharpens.
    static let slideDuration: CFTimeInterval = Focus.fade
    static let fadeIn: TimeInterval = 0.18
    static let fadeOut: TimeInterval = 0.16
    /// How long it stays out of sight after the window that lay over it went, and after a key in that window's app. A list
    /// of suggestions closes and opens again between two letters.
    private static let returnWait: TimeInterval = 0.5
    /// How long it takes to go from one side and to come up on another, at full motion.
    private static let turnOut: TimeInterval = 0.08
    private static let turnIn: TimeInterval = 0.14
}
