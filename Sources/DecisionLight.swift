import CoreGraphics
import QuartzCore

/// The light on the picture of a card that asks: while an option is pointed at in the rail, or moved
/// to with a key, the rest of the picture dims and the option's part of it stays lit. No AppKit, so
/// its motion is tested by stepping it (`DecisionLightTests`); `DecisionLightLayer` draws it.
///
/// From one option to the next the dimming holds its strength and only the opening moves, on
/// springs a new target redirects from where they are at the speed they have, so a sweep across the
/// list goes straight to the last option. The dimming clears once the pointer has left the list for
/// `graceSeconds`, so passing between two options, or brushing the list's edge, does not blink. An option
/// with no part lights nothing, and the dimming eases out and back over it.
struct DecisionLight: Equatable {
    /// Seconds the springs take to settle. A move of 0 puts the opening on its target at once, as
    /// Reduce Motion asks; the dimming still fades.
    var moveSeconds: Double
    var fadeSeconds: Double
    /// How long the pointer may be off the list before the dimming clears.
    var graceSeconds: CFTimeInterval = 0.1
    /// Below this strength the opening is not seen, so a new target puts it there at once instead of
    /// moving it in from a place nobody saw.
    static let unseen: CGFloat = 0.02
    /// Closer than this to its target, and slower than `restingSpeed` a second, a spring is put on its
    /// target. A fraction of the picture: 0.0002 of a picture 6,000 px wide is about 1 px.
    static let resting: CGFloat = 0.0002
    static let restingSpeed: CGFloat = 0.002

    /// What lit the picture: the pointer on an option's card, or a key that staged one.
    enum Source: Equatable { case pointer, key }

    /// The lit part, in fractions of the picture from its top left, and the dimming's strength, 0 to 1.
    private(set) var opening = CGRect.zero
    private(set) var strength: CGFloat = 0
    private(set) var source: Source?
    /// 0 to 1: how far the opening's edge has turned red, for an option that can't be undone. It
    /// fades as the dimming does, so the edge never changes colour in one frame.
    private(set) var danger: CGFloat = 0
    private var destructive = false
    private var aim: CGRect?
    private var velocity = [CGFloat](repeating: 0, count: 6)
    private var offAt: CFTimeInterval?
    private var last: CFTimeInterval?

    init(moveSeconds: Double, fadeSeconds: Double) {
        self.moveSeconds = moveSeconds
        self.fadeSeconds = fadeSeconds
    }

    /// Lights `area`, an option's part of the picture, or for an option with none lets the dimming
    /// ease out. A pointer that comes back within the grace keeps the dimming as it was.
    mutating func show(_ area: CGRect?, destructive: Bool = false, by source: Source, at now: CFTimeInterval) {
        settle(to: now)
        offAt = nil
        self.source = source
        let unit = CGRect(x: 0, y: 0, width: 1, height: 1)
        let area = area.map { $0.standardized.intersection(unit) }.flatMap { $0.isNull || $0.isEmpty ? nil : $0 }
        aim = area
        guard let area else { return }
        self.destructive = destructive
        if strength < Self.unseen {
            danger = destructive ? 1 : 0
            velocity[5] = 0
        }
        if strength < Self.unseen || moveSeconds <= 0 {
            opening = area
            velocity[0...3] = [0, 0, 0, 0]
        }
    }

    /// The pointer left the list: the dimming clears after the grace, unless it comes back.
    mutating func leave(at now: CFTimeInterval) {
        settle(to: now)
        guard source == .pointer, offAt == nil else { return }
        offAt = now + graceSeconds
    }

    /// Clears at once, without a grace: the person moved on to the picture, the field or another card.
    mutating func clear(at now: CFTimeInterval) {
        settle(to: now)
        offAt = nil
        source = nil
        aim = nil
    }

    /// Puts it out with no fade, for a picture that has gone.
    mutating func reset() {
        self = DecisionLight(moveSeconds: moveSeconds, fadeSeconds: fadeSeconds)
    }

    /// Whether a step at `now` would change anything: a spring still moving or a grace still running.
    func isMoving(at now: CFTimeInterval) -> Bool {
        if offAt != nil { return true }
        let target = targets
        return zip(values, target.values).enumerated().contains { index, pair in
            !Self.rests(pair.0, velocity: velocity[index], on: pair.1)
        }
    }

    /// Steps the springs to `now`, the time the frame being drawn shows.
    mutating func step(to now: CFTimeInterval) {
        settle(to: now)
    }

    private var values: [CGFloat] { [opening.minX, opening.minY, opening.width, opening.height, strength, danger] }

    private var targets: (opening: CGRect, values: [CGFloat]) {
        let open = aim ?? opening
        return (open, [open.minX, open.minY, open.width, open.height, aim == nil ? 0 : 1, destructive ? 1 : 0])
    }

    /// Runs the springs from the last step to `now`, splitting the run where the grace ends, so the
    /// dimming starts to clear at the moment it should even when no frame fell there.
    private mutating func settle(to now: CFTimeInterval) {
        guard let last else { self.last = now; return }
        if let off = offAt, off <= now {
            run(from: last, to: max(last, off))
            offAt = nil
            source = nil
            aim = nil
            run(from: max(last, off), to: now)
        } else {
            run(from: last, to: now)
        }
        self.last = max(last, now)
    }

    private mutating func run(from start: CFTimeInterval, to end: CFTimeInterval) {
        let dt = end - start
        guard dt > 0 else { return }
        let target = targets.values
        var next = values
        for index in next.indices {
            let seconds = index >= 4 ? fadeSeconds : moveSeconds
            let step = Tween.spring(value: next[index], velocity: velocity[index], target: target[index], settling: seconds, dt: dt)
            let settled = Self.rests(step.value, velocity: step.velocity, on: target[index])
            next[index] = settled ? target[index] : step.value
            velocity[index] = settled ? 0 : step.velocity
        }
        opening = CGRect(x: next[0], y: next[1], width: max(0, next[2]), height: max(0, next[3]))
        strength = min(1, max(0, next[4]))
        danger = min(1, max(0, next[5]))
    }

    private static func rests(_ value: CGFloat, velocity: CGFloat, on target: CGFloat) -> Bool {
        abs(value - target) < resting && abs(velocity) < restingSpeed
    }
}
