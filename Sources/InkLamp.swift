import SwiftUI

/// The lamp that lights the gel. It hangs over the pointer on a spring, so it trails a moving hand and comes to rest a
/// little after it does.
struct InkLamp {
    private(set) var place: CGPoint
    private var velocity = CGPoint.zero.animatableData
    private var isResting = true

    init(at pointer: CGPoint) { place = pointer }

    /// Moves toward `pointer` over `seconds`, on a spring that takes `lag` seconds and passes it by `sway`, 0 to 1.
    /// False once it rests there.
    mutating func follow(_ pointer: CGPoint, for seconds: TimeInterval, lag: Double, sway: Double) -> Bool {
        guard place != pointer else { return false }
        guard lag > 0 else {
            self = InkLamp(at: pointer)
            return true
        }
        // The clock rests with the lamp, so its first step after a rest has no length of its own.
        let step = isResting ? 1.0 / 120 : min(seconds, 1.0 / 20)
        isResting = false
        var at = place.animatableData
        Spring(duration: lag, bounce: sway).update(value: &at, velocity: &velocity, target: pointer.animatableData, deltaTime: step)
        place.animatableData = at
        let isThere = hypot(place.x - pointer.x, place.y - pointer.y) < 0.5 && hypot(velocity.first, velocity.second) < 10
        if isThere { self = InkLamp(at: pointer) }
        return true
    }
}
