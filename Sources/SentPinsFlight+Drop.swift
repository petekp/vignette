import CoreGraphics

/// The shape of one of a sent comment's pins on its way: a head with a tip that trails it.
extension SentPinsFlight {
    /// The most a pin on its way gets longer, as a share of its size.
    static let longest: CGFloat = 0.26
    /// How long the first pin's tip takes to swing round to the card's corner.
    private static let swings: Double = 0.1

    /// The pin at `place` as a drop with a head of `radius`, and how round its tip is.
    /// The first swings its tip round to `corner`.
    func drop(_ place: Int, _ going: Going, along path: SentPinsPath, at time: Double, radius: CGFloat, corner: CGVector? = nil) -> (drop: PinGel.Shape.Drop, tip: CGFloat) {
        let pin = pins[place], size = radius / (style.side / 2)
        let moved = CGVector(dx: going.middle.x - pin.middle.x, dy: going.middle.y - pin.middle.y)
        // The tip holds on to its spot while the pin moves off, and then lets go.
        let holds = 1 - Self.smooth(CGFloat((time - times.leaves[place] - 0.02) / 0.07))
        let held = Self.eased(CGVector(dx: pin.toTip.dx - moved.dx, dy: pin.toTip.dy - moved.dy), from: 1.6 * radius, to: 1.95 * radius)
        var trail = Self.eased(CGVector(dx: going.trail.dx * size, dy: going.trail.dy * size), from: 0, to: 1.8 * radius)
        // While it is still slow its tip shows behind it all the same.
        let short = max(1.25 * radius * (1 - Self.smooth(CGFloat((time - times.leaves[place] - 0.09) / 0.15))) - hypot(trail.dx, trail.dy), 0)
        trail = CGVector(dx: trail.dx - path.leaves.dx * short, dy: trail.dy - path.leaves.dy * short)
        // A tip on the side it leaves towards swings round it.
        let round = Self.swung(trail, from: CGVector(dx: -path.leaves.dx, dy: -path.leaves.dy), to: pin.toTip, by: holds)
        let ahead = Self.smooth(((pin.toTip.dx * path.leaves.dx + pin.toTip.dy * path.leaves.dy) / max(hypot(pin.toTip.dx, pin.toTip.dy), 0.001) + 0.2) / 0.4)
        func blended(_ held: CGFloat, _ trail: CGFloat, _ round: CGFloat, _ moved: CGFloat) -> CGFloat {
            (held * holds + trail * (1 - holds)) * (1 - ahead) + (round - moved * holds) * ahead
        }
        var tail = CGVector(dx: blended(held.dx, trail.dx, round.dx, moved.dx), dy: blended(held.dy, trail.dy, round.dy, moved.dy))
        tail = Self.eased(tail, from: 1.6 * radius, to: 1.95 * radius)
        var tip = 0.24 * radius * (1 - holds)
        if let corner {
            let swung = Self.smooth(CGFloat((time - times.lands[0] + Self.swings) / Self.swings))
            let rests = Self.toTip(.bottomLeft, side: style.side)
            tail = Self.swung(tail, from: CGVector(dx: -path.lands.dx, dy: -path.lands.dy), to: rests, by: swung)
            tail = CGVector(dx: tail.dx + (corner.dx - rests.dx) * swung, dy: tail.dy + (corner.dy - rests.dy) * swung)
            tip *= 1 - swung
        }
        // A resting pin's tip is a little round, and so is this one's, along the same sides.
        let least = PinGel.Shape.tip(of: radius)
        if tip < least {
            let shorter = (radius - least) / (radius - tip)
            tail = CGVector(dx: tail.dx * shorter, dy: tail.dy * shorter)
            tip = least
        }
        let gathered = gathered(place, at: time), speed = hypot(going.speed.dx, going.speed.dy)
        let stretch = PinStretch(SentPinsMotion.stretch * speed / 1000, along: going.speed) + PinStretch(-SentPinsMotion.squash * gathered, along: path.leaves)
        let leans = Self.eased(CGVector(dx: going.turns.dx * SentPinsMotion.banks / 12000, dy: going.turns.dy * SentPinsMotion.banks / 12000), from: 0, to: 0.5)
        return (.init(tail: tail, stretch: stretch.eased(to: Self.longest), leans: leans), tip)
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
