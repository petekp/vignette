import CoreGraphics

/// The way of a sent comment's pin that goes round its card's corner before it lands: behind the card, out past an edge, and back over
/// the edge to the corner.
extension SentPinsMotion {
    /// How far past the card's edge a pin goes, in its sides, so all of it is clear of the card before it comes back over it.
    private static let clears: CGFloat = 1.6

    /// The way round the card of a pin that starts at `start`, or nil for one that goes straight to it.
    static func circle(from start: CGPoint?, to end: CGPoint, in room: Room, _ leaving: SentPinsLeaving, pin: CGFloat) -> SentPinsPath? {
        guard let start, let card = room.card, isClear(start, end: end, card: card, side: pin), leaving.goesRound(from: start, card: card, side: pin) else { return nil }
        return circling(from: start, to: end, round: card, pin: pin)
    }

    /// The way from `start` round `card` to `end`, for a pin that starts clear of the card. One from below or from the left goes in behind the
    /// card's left edge and comes out over its top. One from above goes the same way seen from the other edge.
    static func circling(from start: CGPoint, to end: CGPoint, round card: CGRect, pin: CGFloat) -> SentPinsPath {
        let corner = card.origin, turned = start.y - corner.y < start.x - corner.x
        // From the corner, with the two edges swapped for one from above, so one way serves both.
        func seen(_ point: CGPoint) -> CGVector {
            let (x, y) = (point.x - corner.x, point.y - corner.y)
            return turned ? CGVector(dx: y, dy: x) : CGVector(dx: x, dy: y)
        }
        func placed(_ point: CGVector) -> CGPoint {
            turned ? CGPoint(x: corner.x + point.dy, y: corner.y + point.dx) : CGPoint(x: corner.x + point.dx, y: corner.y + point.dy)
        }
        let from = seen(start), to = seen(end)
        let radius = min(1.5 * pin, 0.45 * min(card.width, card.height)), middle = CGVector(dx: 0.7 * radius, dy: radius - clears * pin)
        // Counted from the right, with a negative angle up: it goes round by way of below, right, above and left.
        let x = (from.dx - middle.dx) / radius, y = (from.dy - middle.dy) / radius, far = max(hypot(x, y), 1.02)
        var meets = atan2(y, x) - acos(1 / far)
        while meets < 0 { meets += 2 * .pi }
        let top = -0.5 * CGFloat.pi, leaves = top - 0.12 * .pi
        func at(_ angle: CGFloat) -> CGVector { CGVector(dx: middle.dx + cos(angle) * radius, dy: middle.dy + sin(angle) * radius) }
        /// How far it goes from `angle` in a radian on.
        func along(_ angle: CGFloat) -> CGVector { CGVector(dx: sin(angle) * radius, dy: -cos(angle) * radius) }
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
