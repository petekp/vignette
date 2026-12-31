import CoreGraphics

/// The way of a sent comment's pin that goes round its card before it lands: behind the card, out past an edge, and back over
/// the edge to the card's corner.
extension SentPinsMotion {
    /// The loop it goes round, an oval whose middle is `middle` from the card's corner.
    private struct Loop {
        var middle: CGVector
        var across: CGFloat
        var down: CGFloat
        /// How much larger it is where the pin comes to it, and how many times it goes all the way round first.
        var opens: CGFloat = 1
        var rounds: CGFloat = 0
    }

    /// How far past the card's edge a pin goes, in its sides, so all of it is clear of the card before it comes back over it.
    private static let clears: CGFloat = 1.6

    private static func loop(_ circle: SentPinsLeaving.Circle, wide: CGFloat, high: CGFloat, pin: CGFloat) -> Loop {
        let radius = min(1.5 * pin, 0.45 * min(wide, high)), up = clears * pin
        switch circle {
        case .corner: return Loop(middle: CGVector(dx: 0.7 * radius, dy: radius - up), across: radius, down: radius)
        case .twice: return Loop(middle: CGVector(dx: 0.7 * radius, dy: radius - up), across: radius, down: radius, opens: 1.25, rounds: 1)
        case .card:
            let down = (up + 0.55 * high) / 2, across = 0.5 * wide - 0.25 * pin
            return Loop(middle: CGVector(dx: across - 0.4 * pin, dy: down - up), across: across, down: down)
        }
    }

    /// The way round the card of a pin that starts at `start`, or nil for one that goes straight to it.
    static func circle(from start: CGPoint?, to end: CGPoint, in room: Room, _ leaving: SentPinsLeaving, pin: CGFloat) -> SentPinsPath? {
        guard let start, let card = room.card, isClear(start, end: end, card: card, side: pin), leaving.goesRound(from: start, card: card, side: pin) else { return nil }
        return circling(from: start, to: end, round: card, leaving.circle, pin: pin)
    }

    /// The way from `start` round `card` to `end`, for a pin that starts clear of the card. One from below or from the left goes in behind the
    /// card's left edge and comes out over its top. One from above goes the same way seen from the other edge.
    static func circling(from start: CGPoint, to end: CGPoint, round card: CGRect, _ circle: SentPinsLeaving.Circle, pin: CGFloat) -> SentPinsPath {
        let corner = card.origin, turned = start.y - corner.y < start.x - corner.x
        // From the corner, with the two edges swapped for one from above, so one way serves both.
        func seen(_ point: CGPoint) -> CGVector {
            let (x, y) = (point.x - corner.x, point.y - corner.y)
            return turned ? CGVector(dx: y, dy: x) : CGVector(dx: x, dy: y)
        }
        func placed(_ point: CGVector) -> CGPoint {
            turned ? CGPoint(x: corner.x + point.dy, y: corner.y + point.dx) : CGPoint(x: corner.x + point.dx, y: corner.y + point.dy)
        }
        let from = seen(start), to = seen(end), loop = loop(circle, wide: turned ? card.height : card.width, high: turned ? card.width : card.height, pin: pin)
        // Counted from the right, with a negative angle up: it goes round by way of below, right, above and left.
        let x = (from.dx - loop.middle.dx) / (loop.across * loop.opens), y = (from.dy - loop.middle.dy) / (loop.down * loop.opens), far = max(hypot(x, y), 1.02)
        var meets = atan2(y, x) - acos(1 / far)
        while meets < 0 { meets += 2 * .pi }
        let top = -0.5 * CGFloat.pi - 2 * .pi * loop.rounds, leaves = top - 0.12 * .pi
        func size(_ angle: CGFloat) -> CGFloat { loop.opens + (1 - loop.opens) * min(max((meets - angle) / (meets - top), 0), 1) }
        func at(_ angle: CGFloat) -> CGVector {
            CGVector(dx: loop.middle.dx + cos(angle) * loop.across * size(angle), dy: loop.middle.dy + sin(angle) * loop.down * size(angle))
        }
        /// How far it goes from `angle` in a radian on.
        func along(_ angle: CGFloat) -> CGVector {
            let step: CGFloat = 0.01, one = at(angle + step), other = at(angle - step)
            return CGVector(dx: (other.dx - one.dx) / (2 * step), dy: (other.dy - one.dy) / (2 * step))
        }
        func by(_ point: CGVector, _ way: CGVector, _ share: CGFloat) -> CGVector { CGVector(dx: point.dx + way.dx * share, dy: point.dy + way.dy * share) }
        func unit(_ way: CGVector) -> CGVector {
            let long = max(hypot(way.dx, way.dy), 0.001)
            return CGVector(dx: way.dx / long, dy: way.dy / long)
        }
        var points = [from]
        let first = at(meets), gap = hypot(first.dx - from.dx, first.dy - from.dy), way = unit(along(meets))
        // It leaves a little to the outside, so the way in is not a straight line.
        let ahead = unit(CGVector(dx: first.dx - from.dx, dy: first.dy - from.dy))
        points += [by(by(from, ahead, gap * 0.34), CGVector(dx: -ahead.dy, dy: ahead.dx), gap * 0.07), by(first, way, -gap * 0.34), first]
        func arc(_ from: CGFloat, _ to: CGFloat) {
            let pieces = max(Int(((from - to) / (0.3 * .pi)).rounded(.up)), 1), step = (from - to) / CGFloat(pieces)
            for piece in 0..<pieces {
                let (begin, finish) = (from - CGFloat(piece) * step, from - CGFloat(piece + 1) * step)
                points += [by(at(begin), along(begin), step / 3), by(at(finish), along(finish), -step / 3), at(finish)]
            }
        }
        arc(meets, top)
        let behind = (points.count - 1) / 3
        arc(top, leaves)
        // Down onto the corner, on round.
        let last = at(leaves), rest = hypot(to.dx - last.dx, to.dy - last.dy)
        points += [by(last, unit(along(leaves)), rest * 0.42), by(to, unit(CGVector(dx: 0.2, dy: 1)), -rest * 0.42), to]
        var placed = points.map(placed)
        placed[0] = start
        placed[placed.count - 1] = end
        return SentPinsPath(placed, behind: behind)
    }
}
