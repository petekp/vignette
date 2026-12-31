import CoreGraphics

/// How the first of a sent comment's pins lands on its card. Two springs take it over from its flight with the speed it has.
/// The tip's is the quicker one, so the tip reaches the card's corner first, and the body follows, goes a little past its
/// place and comes back.
struct SentPinsLanding: Equatable {
    /// How fast the body's spring pulls, in radians a second, and how far past its place it lets it go, 0 for not at all.
    var pull: Double
    var bounce: Double
    /// How many times as fast the tip's spring pulls.
    var reach: Double
    /// How long before the tip touches the card's corner the thinking light starts, s.
    var lightLead: Double

    init(_ ui: UITweaks) {
        (pull, bounce, reach, lightLead) = (ui.sentPinPull, ui.sentPinBounce, ui.sentPinReach, ui.sentPinLightLead)
    }

    static let standard = SentPinsLanding(UITweaks())

    /// The springs take the pin over once its speed is this share of `pull` times the way it has left. From there the body stops
    /// without hurrying on or being held back.
    static let takesOver = 0.76
    /// How near its place, in pt, a part is still.
    static let still: CGFloat = 0.1
    /// How near the card's corner, in pt, the tip touches it.
    private static let touch: CGFloat = 2

    /// Where the body is `time` after it was `from` pt from its place at `speed`, and so for each spring.
    func body(from: CGFloat, speed: CGFloat, after time: Double) -> CGFloat {
        Tween.spring(value: from, velocity: speed, target: 0, omega: pull, damping: 1 - bounce, dt: time).value
    }

    func tip(from: CGFloat, speed: CGFloat, after time: Double) -> CGFloat {
        Tween.spring(value: from, velocity: speed, target: 0, omega: pull * reach, dt: time).value
    }

    /// The part of a trait of the flight, such as how round its tip is, that is left `time` after the springs took over.
    func fades(_ from: CGFloat, after time: Double) -> CGFloat {
        Tween.spring(value: from, velocity: 0, target: 0, omega: pull, dt: time).value
    }

    /// How bright the thinking light is `time` after it started, 0 to 1.
    func light(_ time: Double) -> CGFloat { 1 - fades(1, after: time) }

    /// How long the tip takes to touch the card's corner, for a body that is `from` pt from its place at `speed` with its tip
    /// `trail` pt behind it. A tip gets no more than `longest` pt ahead of where it is on a resting pin.
    func touches(from: CGFloat, speed: CGFloat, trail: CGFloat, longest: CGFloat) -> Double {
        Double(SentPinsPath.least(from: 0, to: 2) {
            tip(from: from + trail, speed: speed, after: Double($0)) <= Self.touch && body(from: from, speed: speed, after: Double($0)) <= longest + Self.touch
        })
    }

    /// How long the pin takes to be still.
    func settles(from: CGVector, speed: CGVector, trail: CGFloat) -> Double {
        let step = 1.0 / 240, far = hypot(from.dx, from.dy) + trail, fast = hypot(speed.dx, speed.dy)
        return stride(from: 2, to: 0, by: -step).first { time in
            let isBodyStill = hypot(body(from: from.dx, speed: speed.dx, after: time), body(from: from.dy, speed: speed.dy, after: time)) <= Self.still
            return !isBodyStill || tip(from: far, speed: -fast, after: time) > Self.still
        }.map { $0 + step } ?? 0
    }
}
