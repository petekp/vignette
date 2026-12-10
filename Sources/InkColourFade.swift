import QuartzCore

/// A line's or a pin's edge's colour as it shows, from 0 the ice to 1 the deep blue, on a critically damped
/// spring toward the colour the content behind it gives (`InkContrast`). A new colour fades in over the
/// spring's settling time, and one that comes mid-fade turns it round from where it is, at the speed
/// it had.
struct InkColourFade: Equatable {
    private(set) var shown: CGFloat
    private(set) var target: CGFloat
    private var velocity: CGFloat = 0
    private var last: CFTimeInterval

    /// Still at `colour` at `now`.
    init(at colour: CGFloat, now: CFTimeInterval) {
        shown = colour
        target = colour
        last = now
    }

    var isFading: Bool { shown != target || velocity != 0 }

    /// Moves on to `now` toward the colour it had, then heads for `colour`, settling over `settling`
    /// seconds, and answers the colour shown at `now`. A new colour starts fading from `now`, however
    /// long the line went undrawn before it. A settling of 0 puts it on `colour` at once.
    @discardableResult
    mutating func step(to now: CFTimeInterval, toward colour: CGFloat, settling: CFTimeInterval) -> CGFloat {
        let moved = Tween.spring(value: shown, velocity: velocity, target: target, settling: settling, dt: now - last)
        (shown, velocity) = Tween.settled(value: moved.value, velocity: moved.velocity, target: target) ? (target, 0) : moved
        last = now
        target = colour
        if settling <= 0 { (shown, velocity) = (colour, 0) }
        return shown
    }
}
