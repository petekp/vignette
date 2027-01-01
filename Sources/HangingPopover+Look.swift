import AppKit

extension HangingPopover {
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
        layer.add(fade, forKey: kCATransition)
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

    /// A picture of the whole popover would stand over one that shrinks. A layer keeps its transition under this key, whatever key it was added with.
    func dropLook() { frameLayer?.removeAnimation(forKey: kCATransition) }

    /// The layer that holds the popover's glass and its content.
    private var frameLayer: CALayer? { panel.glass.layer }
}
