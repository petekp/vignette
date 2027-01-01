import CoreGraphics

/// How a live comment's box is drawn apart from its place: held, selected, or on its way.
struct LiveBoxLook: Equatable {
    /// How far each side is drawn from the box's place.
    var sides = LiveBoxSides.zero
    /// The share of their size its corner handles have.
    var handles: CGFloat = 0
    /// The share of their light in the annotator that the handles give off, so four of them do not light the page up.
    static let handleGlow: CGFloat = 0.5
    /// How far its line is lifted over its height at rest, pt.
    var lift: CGFloat = 0
    /// How far its line is lit up, 1 when selected.
    var lit: CGFloat = 0
    /// Its marker gives off more light, and is in a hand.
    var isRaised = false, isHeld = false
}

/// The motion of one live comment's box, a step at each refresh. What is under the hand goes with it at once. The rest goes
/// after it on springs that keep their speed when what they go after changes.
struct LiveBoxMotion: Equatable {
    var isSelected = false
    /// A box that cannot be moved shows no handles.
    var isMovable = true
    var isPointedAt = false
    /// Held by its marker or its inside.
    var isLifted = false
    /// With Reduce Motion nothing springs: what goes somewhere is there, and light and handles fade.
    var isReduced = false
    /// How far the hand pulls each side past its limit.
    var give = LiveBoxSides.zero
    private(set) var slip = LiveBoxSlip()
    private var handles = LiveBoxSpring(), lift = LiveBoxSpring(), lit = LiveBoxSpring()
    private var behindX = LiveBoxSpring(), behindY = LiveBoxSpring()
    /// How fast each side was drawn to move in the last step.
    private var speed = LiveBoxSides.zero
    /// Where it was drawn then.
    private var drawn: Pin.Place?

    private static let mostLift: CGFloat = 8
    private static let pointedLight: CGFloat = 0.5
    private static let fade = 0.16, trail = 0.16
    /// A handle smaller than this share is a speck on its corner, so a shrinking one ends there.
    private static let speck: CGFloat = 0.08
    /// How far the popover may fall behind the marker, toward it, away from it and along it, in points. Nearer, it would be on the marker.
    static let mostToward: CGFloat = 3, mostAway: CGFloat = 13, mostAlong: CGFloat = 8

    private var wantedLight: CGFloat { isSelected ? 1 : isPointedAt ? Self.pointedLight : 0 }
    private var wantedHandles: CGFloat { isSelected && isMovable ? 1 : 0 }
    private var wantedLift: CGFloat { isLifted && !isReduced ? Self.mostLift : 0 }

    var sides: LiveBoxSides { give + slip.sides }
    /// How far the popover is behind the marker, in whole points. Its window stands on whole points, so the last of a slower
    /// way would show as a hop once it seems to stand.
    var behind: CGVector { CGVector(dx: behindX.value.rounded(), dy: behindY.value.rounded()) }

    var look: LiveBoxLook {
        LiveBoxLook(sides: sides, handles: min(max((handles.value - Self.speck) / (1 - Self.speck), 0), 1), lift: lift.value, lit: min(max(lit.value, 0), 1),
                    isRaised: isSelected || isPointedAt || isLifted, isHeld: isLifted)
    }

    var isAtRest: Bool {
        give == .zero && slip.isAtRest && handles.isAtRest(at: wantedHandles) && lift.isAtRest(at: wantedLift)
            && lit.isAtRest(at: wantedLight) && behindX.isAtRest(at: 0) && behindY.isAtRest(at: 0)
    }

    /// The hand let go: what it pulled past the limit goes back from where it is.
    mutating func letGo() {
        let pulled = give
        give = .zero
        guard !isReduced, pulled != .zero else { return }
        slip.add(pulled, speed: speed)
    }

    /// The box's place changed with no hand on it, and it is drawn `sides` from there.
    mutating func jumped(by sides: LiveBoxSides) {
        let pulled = give
        give = .zero
        guard !isReduced else { return }
        slip.add(sides + pulled, speed: speed)
    }

    /// One refresh, with the box at `place`. `edge` is the marker's side the popover hangs on.
    mutating func step(dt: Double, at place: Pin.Place, edge: PopoverPlace.Edge?) {
        guard dt > 0 else { return }
        slip.step(dt: dt)
        let now = place.moved(by: sides), before = drawn ?? now
        drawn = now
        speed = LiveBoxSides(from: before, to: now) * (1 / dt)
        let marker = CGVector(dx: now.tip.x - before.tip.x, dy: now.tip.y - before.tip.y)
        handles.step(to: wantedHandles, over: isReduced ? Self.fade : 0.26, dt: dt)
        lift.step(to: wantedLift, over: 0.3, dt: dt)
        lit.step(to: wantedLight, over: isReduced ? Self.fade : 0.3, dt: dt)
        guard !isReduced, let edge else { return (behindX, behindY) = (LiveBoxSpring(), LiveBoxSpring()) }
        behindX.value -= marker.dx
        behindY.value -= marker.dy
        behindX.step(to: 0, over: Self.trail, dt: dt)
        behindY.step(to: 0, over: Self.trail, dt: dt)
        switch edge {
        case .right: Self.keep(&behindX, -Self.mostToward, Self.mostAway); Self.keep(&behindY, -Self.mostAlong, Self.mostAlong)
        case .left: Self.keep(&behindX, -Self.mostAway, Self.mostToward); Self.keep(&behindY, -Self.mostAlong, Self.mostAlong)
        case .below: Self.keep(&behindY, -Self.mostToward, Self.mostAway); Self.keep(&behindX, -Self.mostAlong, Self.mostAlong)
        case .above: Self.keep(&behindY, -Self.mostAway, Self.mostToward); Self.keep(&behindX, -Self.mostAlong, Self.mostAlong)
        }
    }

    private static func keep(_ spring: inout LiveBoxSpring, _ low: CGFloat, _ high: CGFloat) {
        let value = min(max(spring.value, low), high)
        guard value != spring.value else { return }
        spring = LiveBoxSpring(value: value, velocity: 0)
    }
}
