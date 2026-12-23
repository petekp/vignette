import Foundation
import simd

/// How fast a sheet's motion plays, from the settings: 1 is the pace its numbers were made at.
struct PeelPace: Equatable {
    var leaving = 1.0
    var returning = 1.0
    /// How much of a card is unstuck when the others may move.
    var lift = 1.0
    /// How long the column takes to close the gaps, and to make room for a sheet on its way back.
    var close = 0.22
    var room = 0.14

    init() {}

    init(_ ui: UITweaks) {
        leaving = PeelPath.peelSeconds / max(ui.peelDuration, 0.01)
        returning = PeelReturn.pressSeconds / max(ui.peelUndoDuration, 0.01)
        lift = ui.peelLift
        close = ui.peelCloseDuration
        room = ui.peelRoomDuration
    }
}

/// One sheet's motion in real time. Everything is read from the time a frame will be on screen, so a
/// late frame shows the sheet where it should be then. Turning round mid-way keeps the sheet's place and speed.
struct PeelRun {
    private enum Leg {
        /// Playing the path from `time`, at `rate` as it starts.
        case leaving(since: TimeInterval, time: Double, rate: Double)
        case returning(since: TimeInterval, PeelReturn)
    }

    /// How soon a sheet that was on its way back leaves at its full pace again.
    private static let turnRound = 0.05

    private(set) var path: PeelPath
    private var leg: Leg
    let pace: PeelPace

    /// A card's sheet that starts to peel at `start`.
    init(peeling path: PeelPath, at start: TimeInterval, pace: PeelPace) {
        self.path = path
        self.pace = pace
        leg = .leaving(since: start, time: 0, rate: pace.leaving)
    }

    /// A deleted card's sheet that comes in from past the screen's edge at `start`.
    init(returning path: PeelPath, at start: TimeInterval, pace: PeelPace) {
        self.path = path
        self.pace = pace
        let far = path.shape(at: path.total).pose, release = path.release.pose
        var speed = SheetPose()
        speed.place.x = 1.3 * (release.place.x - far.place.x) / PeelReturn.glideSeconds
        speed.place.y = 1.3 * (release.place.y - far.place.y) / PeelReturn.glideSeconds
        leg = .returning(since: start, PeelReturn(path, from: far, speed: speed))
    }

    var isLeaving: Bool { if case .leaving = leg { true } else { false } }

    /// The moment of the path the sheet is at, or nil while it glides back through the air.
    private func pathTime(at now: TimeInterval) -> Double? {
        switch leg {
        case .leaving(let since, let time, let rate):
            let passed = max(0, now - since)
            return max(0, time + pace.leaving * passed
                       + (rate - pace.leaving) * Self.turnRound * (1 - exp(-passed / Self.turnRound)))
        case .returning(let since, let back):
            return back.peelTime(at: max(0, now - since) * pace.returning, on: path)
        }
    }

    func shape(at now: TimeInterval) -> SheetShape {
        switch leg {
        case .leaving: return path.shape(at: pathTime(at: now) ?? path.total)
        case .returning(let since, let back): return back.shape(at: max(0, now - since) * pace.returning, on: path)
        }
    }

    /// The sheet is past the screen's edge, or flat in its slot.
    func hasEnded(at now: TimeInterval) -> Bool {
        switch leg {
        case .leaving: return (pathTime(at: now) ?? 0) >= path.total
        case .returning(let since, let back): return (now - since) * pace.returning >= back.length
        }
    }

    /// Some of the card is still stuck, so the others wait.
    func holdsSlot(at now: TimeInterval) -> Bool {
        guard case .leaving = leg else { return false }
        return path.loose(at: pathTime(at: now) ?? 0) < pace.lift
    }

    /// How much of the sheet is unstuck, up to 1.
    func loose(at now: TimeInterval) -> Double { pathTime(at: now).map { min(1, path.loose(at: $0)) } ?? 1 }

    /// The sheet still touches the card, so the curl can shade it.
    func touchesCard(at now: TimeInterval) -> Bool { pathTime(at: now).map { $0 <= path.peel } ?? false }

    private static let instant = 1.0 / 2000

    /// How fast the pose changes, a second.
    private func speed(at now: TimeInterval) -> SheetPose {
        (shape(at: now).pose - shape(at: now - Self.instant).pose) * (1 / Self.instant)
    }

    /// Undo: turns a leaving sheet back to its slot.
    mutating func comeBack(at now: TimeInterval) {
        guard case .leaving = leg, let time = pathTime(at: now) else { return }
        guard time < path.peel else {
            leg = .returning(since: now, PeelReturn(path, from: shape(at: now).pose, speed: speed(at: now) * (1 / pace.returning)))
            return
        }
        let part = path.loose(at: time), earlier = path.loose(at: pathTime(at: now - Self.instant) ?? time)
        leg = .returning(since: now, PeelReturn(path, loose: part, rate: (part - earlier) / Self.instant / pace.returning))
    }

    /// Deleted again: a sheet on its way back leaves from where it is. `x` is how far right of its
    /// first slot its slot is now.
    mutating func leaveAgain(at now: TimeInterval, x: Double) {
        guard case .returning = leg else { return }
        guard let time = pathTime(at: now) else {
            path.fly(from: shape(at: now).pose, speed: speed(at: now) * (1 / pace.leaving), x: x)
            leg = .leaving(since: now, time: path.peel, rate: pace.leaving)
            return
        }
        let earlier = pathTime(at: now - Self.instant) ?? time
        let rate = min(max((time - earlier) / Self.instant, -4 * pace.leaving), pace.leaving)
        leg = .leaving(since: now, time: time, rate: rate)
    }
}

/// A sheet's place on the screen, which follows its slot on the column's own spring. Read from the
/// time, as the sheet's motion is.
struct PeelPlace {
    private var start: SIMD2<Double>
    private var speed = SIMD2<Double>(repeating: 0)
    private var since: TimeInterval = 0
    private var duration = 0.0
    private(set) var target: SIMD2<Double>

    /// At rest at `place`, or moving there at `speed` points a second when the slot moves under it.
    init(_ place: SIMD2<Double>, speed: SIMD2<Double> = SIMD2(repeating: 0)) {
        start = place
        target = place
        self.speed = speed
    }

    private func state(at now: TimeInterval) -> (place: SIMD2<Double>, speed: SIMD2<Double>) {
        guard duration > 0 else { return (target, speed) }
        // SwiftUI's critically damped spring, which moves the cards.
        let omega = 2 * Double.pi / duration, passed = max(0, now - since)
        let x = Tween.spring(value: start.x, velocity: speed.x, target: target.x, omega: omega, dt: passed)
        let y = Tween.spring(value: start.y, velocity: speed.y, target: target.y, omega: omega, dt: passed)
        return (SIMD2(x.value, y.value), SIMD2(x.velocity, y.velocity))
    }

    func at(_ now: TimeInterval) -> SIMD2<Double> { state(at: now).place }

    mutating func move(to target: SIMD2<Double>, over duration: Double, at now: TimeInterval) {
        guard target != self.target else { return }
        (start, speed) = state(at: now)
        if duration <= 0 { speed = SIMD2(repeating: 0) }
        self.target = target
        self.duration = duration
        since = now
    }

    /// Moves with a column that is scrolled by hand.
    mutating func shift(by step: SIMD2<Double>) {
        start += step
        target += step
    }
}
