import CoreGraphics

/// The shape of one of a sent comment's pins on its way: a head with a tip that trails it.
extension SentPinsFlight {
    /// The most a pin on its way gets longer, as a share of its size.
    static let longest: CGFloat = 0.26
    /// How long a tail gets, as a share of the head's radius, from where on it is held back.
    private static let long: CGFloat = 1.6, longestTail: CGFloat = 1.95
    /// How far behind a pin its tip gets, the same way.
    private static let longestTrail: CGFloat = 1.8

    /// How far a pin's tip trails it at `speed`, for a pin `side` wide.
    static func trail(at speed: CGFloat, side: CGFloat) -> CGFloat { min(speed * CGFloat(SentPinsMotion.trails), longestTrail * side / 2) }

    /// How far past its place on a resting pin the tip of a pin `side` wide can reach.
    static func furthestAhead(side: CGFloat) -> CGFloat {
        let radius = side / 2, rests = (radius - PinGel.Shape.tip(of: radius)) * 2.squareRoot()
        return longestTail * radius - rests
    }

    /// A pin's tail before it is held back at its longest, and how round its tip is.
    struct Tail {
        var way: CGVector
        var tip: CGFloat
    }

    /// The tail of the pin at `place` as it leaves and flies.
    private func trailing(_ place: Int, _ going: Going, along path: SentPinsPath, at time: Double, radius: CGFloat) -> Tail {
        let pin = pins[place], size = radius / (style.side / 2)
        let moved = CGVector(dx: going.middle.x - pin.middle.x, dy: going.middle.y - pin.middle.y)
        // The tip holds on to its spot while the pin moves off, and then lets go.
        let holds = 1 - Self.smooth(CGFloat((time - times.leaves[place] - 0.02) / 0.07))
        let held = Self.eased(CGVector(dx: pin.toTip.dx - moved.dx, dy: pin.toTip.dy - moved.dy), from: Self.long * radius, to: Self.longestTail * radius)
        var trail = Self.eased(CGVector(dx: going.trail.dx * size, dy: going.trail.dy * size), from: 0, to: Self.longestTrail * radius)
        // While it is still slow its tip shows behind it all the same.
        let short = max(1.25 * radius * (1 - Self.smooth(CGFloat((time - times.leaves[place] - 0.09) / 0.15))) - hypot(trail.dx, trail.dy), 0)
        trail = CGVector(dx: trail.dx - path.leaves.dx * short, dy: trail.dy - path.leaves.dy * short)
        // A tip on the side it leaves towards swings round it.
        let round = Self.swung(trail, from: CGVector(dx: -path.leaves.dx, dy: -path.leaves.dy), to: pin.toTip, by: holds)
        let ahead = Self.smooth(((pin.toTip.dx * path.leaves.dx + pin.toTip.dy * path.leaves.dy) / max(hypot(pin.toTip.dx, pin.toTip.dy), 0.001) + 0.2) / 0.4)
        func blended(_ held: CGFloat, _ trail: CGFloat, _ round: CGFloat, _ moved: CGFloat) -> CGFloat {
            (held * holds + trail * (1 - holds)) * (1 - ahead) + (round - moved * holds) * ahead
        }
        return Tail(way: CGVector(dx: blended(held.dx, trail.dx, round.dx, moved.dx), dy: blended(held.dy, trail.dy, round.dy, moved.dy)),
                    tip: 0.24 * radius * (1 - holds))
    }

    /// The first pin's tail once the landing's springs have it, for a head of `radius` round `centre`: its tip goes to the card's corner
    /// on a spring of its own, from where it was and as fast as it went. Nil before that.
    func reaching(_ centre: CGPoint, along paths: [SentPinsPath], at time: Double, radius: CGFloat) -> Tail? {
        guard let caught = times.caught, time > caught.at else { return nil }
        let step = 1.0 / 480, since = time - caught.at
        func flew(_ time: Double) -> (tip: CGPoint, round: CGFloat) {
            let going = going(at: time, along: paths)[0], tail = trailing(0, going, along: paths[0], at: time, radius: style.side / 2)
            return (CGPoint(x: going.middle.x + tail.way.dx, y: going.middle.y + tail.way.dy), tail.tip)
        }
        func rests(_ radius: CGFloat) -> CGPoint {
            let round = PinGel.Shape.tip(of: radius)
            return CGPoint(x: landing.x + round, y: landing.y - round)
        }
        let was = flew(caught.at), before = flew(caught.at - step), from = rests(style.side / 2), to = rests(radius)
        func sprung(_ was: CGFloat, _ before: CGFloat, _ from: CGFloat) -> CGFloat {
            springs.tip(from: was - from, speed: (was - before) / CGFloat(step), after: since)
        }
        let tip = CGPoint(x: to.x + sprung(was.tip.x, before.tip.x, from.x), y: to.y + sprung(was.tip.y, before.tip.y, from.y))
        return Tail(way: CGVector(dx: tip.x - centre.x, dy: tip.y - centre.y),
                    tip: PinGel.Shape.tip(of: radius) + springs.fades(was.round - PinGel.Shape.tip(of: style.side / 2), after: since))
    }

    /// The pin at `place` as a drop with a head of `radius`, and how round its tip is. `reaching` is its tail once it is not the flight's.
    func drop(_ place: Int, _ going: Going, along path: SentPinsPath, at time: Double, radius: CGFloat, reaching: Tail? = nil) -> (drop: PinGel.Shape.Drop, tip: CGFloat) {
        let loose = reaching ?? trailing(place, going, along: path, at: time, radius: radius)
        var tail = Self.eased(loose.way, from: Self.long * radius, to: Self.longestTail * radius), tip = loose.tip
        // A resting pin's tip is a little round, and so is this one's, along the same sides.
        let least = PinGel.Shape.tip(of: radius)
        if tip < least {
            let shorter = (radius - least) / (radius - tip)
            tail = CGVector(dx: tail.dx * shorter, dy: tail.dy * shorter)
            tip = least
        }
        let gathered = gathered(place, at: time), speed = hypot(going.speed.dx, going.speed.dy)
        let stretch = PinStretch(SentPinsMotion.stretch * speed / 1000, along: going.speed) + PinStretch(-SentPinsMotion.squash * gathered, along: path.leaves)
        return (.init(tail: tail, stretch: stretch.eased(to: Self.longest)), tip)
    }

    /// `way`, made shorter past `from` pt so that it stays under `to`.
    static func eased(_ way: CGVector, from: CGFloat, to: CGFloat) -> CGVector {
        let length = hypot(way.dx, way.dy)
        guard length > from, length > 0 else { return way }
        let share = (from + (to - from) * tanh((length - from) / (to - from))) / length
        return CGVector(dx: way.dx * share, dy: way.dy * share)
    }

    /// `tail` swung round to `corner` the short way from `behind`, where it is as the pin comes in.
    private static func swung(_ tail: CGVector, from behind: CGVector, to corner: CGVector, by share: CGFloat) -> CGVector {
        guard share > 0 else { return tail }
        guard share < 1 else { return corner }
        func wrapped(_ angle: CGFloat) -> CGFloat { atan2(sin(angle), cos(angle)) }
        let long = hypot(tail.dx, tail.dy), base = atan2(behind.dy, behind.dx), off = long > 0.01 ? wrapped(atan2(tail.dy, tail.dx) - base) : 0
        let angle = base + off * (1 - share) + wrapped(atan2(corner.dy, corner.dx) - base) * share, length = long + (hypot(corner.dx, corner.dy) - long) * share
        return CGVector(dx: cos(angle) * length, dy: sin(angle) * length)
    }
}
