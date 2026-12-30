import AppKit

/// A popover hung from a view of a live ink overlay, at a rect that moves with one of the overlay's
/// marks: an answer's reply, or the person's note. It keeps where it hangs, and slides on a spring to
/// hang from another mark or another rect on the same one, since AppKit moves a popover whose
/// positioning rect changes in one frame. It fades as its mark fades, and shows again where it hung
/// when its host's window comes back, since AppKit closes a popover whose host window went.
@MainActor
final class HangingPopover {
    enum Hung {
        /// The popover came up, for the first time or after AppKit closed it.
        case shown
        case moved
        /// Its host's window is not on the screen; it shows once it is (`fade`).
        case waiting
    }

    let popover = NSPopover()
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
        didSet { if (oldValue == nil) != (hiddenAt == nil) { window?.ignoresMouseEvents = passesPointer } }
    }
    var isHidden: Bool { hiddenAt != nil }
    /// Hidden, it still lies over the window it gave way to, whose presses it must not take.
    private var passesPointer: Bool { ignoresPointer || isHidden }
    /// The alpha its window shows at now.
    private var shownAlpha: CGFloat { isHidden ? 0 : alpha }
    private var stopped = false
    /// Where it is sliding to, in the host's coordinates.
    private var target: CGRect?
    private lazy var x = Tween(initial: 0) { [weak self] _ in self?.applySlide() }
    private lazy var y = Tween(initial: 0) { [weak self] _ in self?.applySlide() }

    init(alpha: CGFloat = 1) {
        self.alpha = alpha
        popover.behavior = .applicationDefined
    }

    /// The popover's window, once it has been shown.
    var window: NSWindow? { popover.contentViewController?.view.window }

    var isSliding: Bool { target != nil }

    /// The pointer passes through it to what is under it, with no cursor of its own, as through a
    /// picture.
    var ignoresPointer = false {
        didSet { window?.ignoresMouseEvents = passesPointer }
    }

    /// A near-white covers its glass in light appearance, for words that must read over a dark page (`GlassShade.lightCover`).
    var coversLightGlass = false {
        didSet { if coversLightGlass != oldValue { coverGlass() } }
    }

    /// The rect it hangs from now, in global top-left points: it moves with its mark's window.
    var hungFrom: CGRect? {
        guard let host, let hostWindow = host.window else { return nil }
        return StateReport.flipped(hostWindow.convertToScreen(host.convert(popover.positioningRect, to: nil)))
    }

    /// Hangs it from `rect` in `host`, which is `place` in the marks' coordinates. Up already, it
    /// slides there when `animated` and its mark or the rect on it changed, and else goes there at
    /// once, as when the layer moved in its window. To hang from another host view, or another edge,
    /// AppKit shows it again, in one frame.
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
        if reshown || !popover.isShown {
            side = place.edge
            endTurn()
        }
        guard popover.isShown, shownHost != nil else { return show() ? .shown : .waiting }
        let motion = animated ? Settings.shared.motionScale : 0
        if reshown {
            stopSlide()
            if shownHost !== host, isHidden {
                // What lay over it is over the window it has left. One over this window hides it again.
                hiddenAt = nil
                fadeWindow(to: alpha, over: Self.fadeIn * Settings.shared.fadeScale)
            }
            showAgain()
        } else if motion > 0, moved || isSliding {
            slide(to: rect, duration: Self.slideDuration * motion)
        } else if !isSliding, popover.positioningRect != rect {
            popover.positioningRect = rect
        }
        return .moved
    }

    /// Shows it over the middle of `host` before it has a place, at alpha 0 and passing the pointer through, so that
    /// `hang` only moves it.
    func showOutOfSight(over host: NSView) {
        guard !popover.isShown, host.window?.isVisible == true else { return }
        popover.show(relativeTo: CGRect(x: host.bounds.midX, y: host.bounds.midY, width: 1, height: 1), of: host, preferredEdge: .maxX)
        dress()
        window?.alphaValue = 0
        window?.ignoresMouseEvents = true
    }

    /// Fades it to `target` over `duration`, as its mark fades. Answers true when it came back, shown
    /// again where it hung after AppKit closed it.
    @discardableResult
    func fade(to target: CGFloat, duration: CFTimeInterval) -> Bool {
        guard !stopped else { return false }
        let changed = target != alpha
        alpha = target
        let back = target > 0 && !popover.isShown && show(from: 0)
        guard changed || back else { return back }
        fadeWindow(to: shownAlpha, over: duration)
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
        guard !stopped, popover.isShown else { return false }
        if !inUse, let body = shownBody, over.frames.contains(where: body.intersects) {
            let wasHidden = isHidden
            hiddenAt = now
            guard !wasHidden else { return false }
            fadeWindow(to: 0, over: over.wasInFront ? 0 : Self.fadeOut * Settings.shared.fadeScale)
        } else if let since = hiddenAt {
            if over.isUnsure, !inUse { hiddenAt = now }
            guard inUse || (!over.isUnsure && now - since >= Self.returnWait) else { return false }
            hiddenAt = nil
            fadeWindow(to: alpha, over: Self.fadeIn * Settings.shared.fadeScale)
        } else {
            return false
        }
        Log.write("[live-ink] popover \(isHidden ? "hidden under its app's window" : "back")")
        return true
    }

    /// Fades its window to `target`, and `panels` to `strength`, over `duration`.
    private func fadeWindow(to target: CGFloat, panels: [NSWindow] = [], to strength: CGFloat = 1, over duration: CFTimeInterval,
                            then done: (@MainActor () -> Void)? = nil) {
        guard let window else { return }
        guard duration > 0 else {
            window.alphaValue = target
            panels.forEach { $0.alphaValue = strength }
            done?()
            return
        }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: target > window.alphaValue ? .easeOut : .easeIn)
            window.animator().alphaValue = target
            panels.forEach { $0.animator().alphaValue = strength }
        } completionHandler: {
            MainActor.assumeIsolated { done?() }
        }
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
        window?.alphaValue = 0
        CATransaction.flush()
    }

    /// The layer that holds the popover's glass and its content.
    private var frameLayer: CALayer? {
        guard let content = window?.contentView else { return nil }
        return (content.superview ?? content).layer
    }

    /// It is closing: it moves and shows again no more.
    func stop() {
        stopped = true
        stopSlide()
        endTurn(over: Self.turnIn)
    }

    // MARK: Keeping to the screen

    /// Keeps it on the screen its mark is on, after its mark moved with a window: it slides along its side as far as
    /// AppKit slides a new one, and fades over to another side when this one has no room. With its mark on
    /// no screen, it stays where it is beside it. `obstacles` are in global top-left points.
    func keepOnScreen(clearOf obstacles: @escaping () -> [CGRect]) {
        guard !stopped, !isSliding, turningTo == nil, popover.isShown, let side, let at = hungFrom, let visible = screenOfMark else { return }
        let next = sideNow(after: side, clearOf: obstacles)
        guard next == side else { return turn(to: next, clearOf: obstacles) }
        let body = PopoverPlace.body(popover.contentSize, hungFrom: at, edge: side, on: visible)
        // AppKit puts a popover past this room on a side of its own choice, in one frame.
        let room = visible.insetBy(dx: PopoverPlace.windowMargin, dy: PopoverPlace.windowMargin)
        guard room.contains(body), let shown = shownBody, abs(shown.minX - body.minX) > 0.5 || abs(shown.minY - body.minY) > 0.5 else { return }
        // Setting the rect, the same one too, has AppKit place it again.
        popover.positioningRect = rect
    }

    /// The visible part of the screen its mark is on, in global top-left points.
    private var screenOfMark: CGRect? {
        guard let at = hungFrom, let screen = StateReport.screen(at: CGPoint(x: at.midX, y: at.midY)) else { return nil }
        return StateReport.flipped(screen.visibleFrame)
    }

    /// Gives its content `size`, once it is out of sight when it is changing sides: a new size has AppKit place it again,
    /// and put it on a side of its own choice, in one frame, when its own has no room.
    func resize(to size: CGSize) {
        if turningTo == nil { popover.contentSize = size } else { sizeAfterTurn = size }
    }

    private func takeSizeAfterTurn() {
        guard let size = sizeAfterTurn else { return }
        sizeAfterTurn = nil
        popover.contentSize = size
    }

    /// The side to hang on where its mark is now, coming from `side`.
    private func sideNow(after side: PopoverPlace.Edge, clearOf obstacles: () -> [CGRect]) -> PopoverPlace.Edge {
        guard let at = hungFrom, let visible = screenOfMark else { return side }
        return PopoverPlace.side(popover.contentSize, hungFrom: at, now: side, wanted: edge ?? side, on: visible, clearOf: obstacles)
    }

    /// Its body, in global top-left points.
    private var shownBody: CGRect? {
        guard let view = popover.contentViewController?.view, let window = view.window else { return nil }
        return StateReport.flipped(window.convertToScreen(view.convert(view.bounds, to: nil)))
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
            showAgain()
            endTurn(over: Self.turnIn)
        }
    }

    private func endTurn(over duration: CFTimeInterval = 0) {
        guard turningTo != nil else { return }
        turningTo = nil
        takeSizeAfterTurn()
        fadeTurning(to: 1, over: duration)
        turningPanels = []
    }

    /// Fades its window to `strength` of its alpha, and the panels over it with it.
    private func fadeTurning(to strength: CGFloat, over duration: CFTimeInterval, then done: (@MainActor () -> Void)? = nil) {
        fadeWindow(to: shownAlpha * strength, panels: turningPanels.filter { $0.parent === window }, to: strength,
                   over: duration * Settings.shared.fadeScale, then: done)
    }

    /// Shows it where it hangs, at `start`, or at its alpha, when its host's window is on the screen.
    private func show(from start: CGFloat? = nil) -> Bool {
        guard let host, let side, host.window?.isVisible == true else { return false }
        popover.show(relativeTo: rect, of: host, preferredEdge: side.rectEdge(flipped: host.isFlipped))
        dress()
        window?.alphaValue = start ?? shownAlpha
        window?.ignoresMouseEvents = passesPointer
        return true
    }

    /// Shows it again where it hangs now, keeping its window's alpha and the keys.
    private func showAgain() {
        guard let host, let side else { return }
        popover.show(relativeTo: rect, of: host, preferredEdge: side.rectEdge(flipped: host.isFlipped))
        dress()
        window?.ignoresMouseEvents = passesPointer
    }

    /// What AppKit's window needs each time it shows the popover.
    private func dress() {
        window?.passOverInWindowScreenshots()
        coverGlass()
    }

    private func coverGlass() {
        guard let content = popover.contentViewController?.view else { return }
        GlassShadeView.shade(popoverOf: content)?.lightCover = coversLightGlass ? GlassShade.lightCover : 0
    }

    private func slide(to rect: CGRect, duration: CFTimeInterval) {
        guard rect != target else { return }
        if target == nil {
            x.set(popover.positioningRect.minX)
            y.set(popover.positioningRect.minY)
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
        popover.positioningRect = CGRect(origin: CGPoint(x: x.value, y: y.value), size: target.size)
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
