import Foundation

/// The light in a comment's tag while the agent works on the comment. It arrives from the first letter,
/// moves through the word, and leaves by the last letter.
///
/// It is three waves added together, each on a phase that only ever advances, so it has no point where it
/// starts over. How much of it each part of the word shows follows its own target on a critically damped
/// spring, so it can be turned round at any moment and never jumps. Places run from 0, the first letter, to 1.
struct TagLight {
    /// Lengths are in words, and speeds in words a second at speed 1.
    private struct Wave {
        let length, speed, weight, sharpness, start: Double
    }

    private struct Part {
        var share: CGFloat = 0
        var velocity: CGFloat = 0
        var target: CGFloat = 0

        var isSettled: Bool { Tween.settled(value: share, velocity: velocity, target: target) }

        mutating func follow(over duration: Double, dt: Double) {
            (share, velocity) = Tween.spring(value: share, velocity: velocity, target: target, settling: duration, dt: dt)
        }
    }

    private static let waves = [
        Wave(length: 1.9, speed: 0.77, weight: 1, sharpness: 1.5, start: 0.62),
        Wave(length: 3.1, speed: 0.52, weight: 0.34, sharpness: 1, start: 0.15),
        Wave(length: 1.07, speed: 1.06, weight: 0.13, sharpness: 1, start: 0.4),
    ]
    private static let totalWeight = waves.reduce(0) { $0 + $1.weight }
    /// Seconds from a turn at the first letter to the same turn at the last.
    private static let crossing = 0.42
    /// Seconds a part of the word takes to settle on a new target.
    private static let settling = 1.0
    /// The level of a light that does not move.
    private static let steadyLevel = 0.5
    /// The longest step in one frame, so a stall holds the waves back instead of moving them on.
    private static let longestStep = 0.05

    private var phases = waves.map(\.start)
    private var parts = [Part](repeating: Part(), count: 25)
    /// How far the light has given up its waves for one even level: 1 with motion turned off.
    private var steadiness: Part
    private var sinceTurn = Double.infinity
    private(set) var isOn = false

    init(steady: Bool = false) {
        steadiness = Part(share: steady ? 1 : 0, target: steady ? 1 : 0)
    }

    mutating func turn(on: Bool) {
        guard on != isOn else { return }
        isOn = on
        sinceTurn = 0
    }

    /// `motion` scales how long the light takes to arrive and to leave. At 0 it does not travel: the whole
    /// word fades to one even level.
    mutating func step(_ time: Double, speed: Double, motion: Double) {
        let dt = min(max(time, 0), Self.longestStep), travels = motion > 0
        let settling = Self.settling * (travels ? motion : 1), crossing = Self.crossing * motion
        sinceTurn += dt
        for (index, wave) in Self.waves.enumerated() { phases[index] += dt * wave.speed * speed / wave.length }
        for index in parts.indices {
            let place = Double(index) / Double(parts.count - 1)
            if sinceTurn >= place * crossing { parts[index].target = isOn ? 1 : 0 }
            parts[index].follow(over: settling, dt: dt)
        }
        steadiness.target = travels ? 0 : 1
        steadiness.follow(over: Self.settling, dt: dt)
    }

    /// Whether another step would change what it shows.
    func isMoving(motion: Double) -> Bool {
        let hasArrived = parts.allSatisfy { $0.isSettled && $0.target == (isOn ? 1 : 0) }
        let isSteady = motion == 0 && steadiness.isSettled && steadiness.target == 1
        return !(hasArrived && (!isOn || isSteady))
    }

    /// How bright it is at `place`, 0 to 1. The waves are read `behind` that place, for a glow that trails
    /// the letters.
    func level(at place: Double, behind: Double = 0) -> Double {
        let at = min(max(place, 0), 1) * Double(parts.count - 1), before = min(Int(at), parts.count - 2)
        let share = Double(parts[before].share) + Double(parts[before + 1].share - parts[before].share) * (at - Double(before))
        let sum = zip(Self.waves, phases).reduce(0) { sum, next in
            let (wave, phase) = next
            return sum + wave.weight * pow(0.5 + 0.5 * cos(2 * .pi * ((place - behind) / wave.length - phase)), wave.sharpness)
        }
        let steadiness = Double(steadiness.share)
        return share * (sum / Self.totalWeight * (1 - steadiness) + Self.steadyLevel * steadiness)
    }
}
