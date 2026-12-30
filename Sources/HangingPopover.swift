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
    private(set) var edge: PopoverPlace.Edge?
    /// The mark it hangs from, and the rect in the marks' coordinates.
    private var from: (anchor: Mark.ID?, at: CGRect)?
    /// Where it hangs, in the host's coordinates.
    private var rect: CGRect = .zero
    /// The alpha its window shows at, once it is up.
    private(set) var alpha: CGFloat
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
        didSet { window?.ignoresMouseEvents = ignoresPointer }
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
        let reshown = shownHost !== host || place.edge != edge
        self.host = host
        edge = place.edge
        guard popover.isShown, shownHost != nil else { return show() ? .shown : .waiting }
        let motion = animated ? Settings.shared.motionScale : 0
        if reshown {
            stopSlide()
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
        guard changed || back, let window else { return back }
        guard duration > 0 else { window.alphaValue = target; return back }
        NSAnimationContext.runAnimationGroup { context in
            context.duration = duration
            context.timingFunction = CAMediaTimingFunction(name: target > window.alphaValue ? .easeOut : .easeIn)
            window.animator().alphaValue = target
        }
        return back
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
    }

    /// Shows it where it hangs, at `start`, or at its alpha, when its host's window is on the screen.
    private func show(from start: CGFloat? = nil) -> Bool {
        guard let host, let edge, host.window?.isVisible == true else { return false }
        popover.show(relativeTo: rect, of: host, preferredEdge: edge.rectEdge(flipped: host.isFlipped))
        dress()
        window?.alphaValue = start ?? alpha
        window?.ignoresMouseEvents = ignoresPointer
        return true
    }

    /// Shows it again where it hangs now, keeping its window's alpha and the keys.
    private func showAgain() {
        guard let host, let edge else { return }
        popover.show(relativeTo: rect, of: host, preferredEdge: edge.rectEdge(flipped: host.isFlipped))
        dress()
        window?.ignoresMouseEvents = ignoresPointer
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
}
