import CoreGraphics
import Foundation

/// How a sent comment's pins fly to its card: the first leads and the rest follow in a loose line, each round its own corner.
enum SentPinsMotion {
    /// How long the first pin's whole way takes unless it goes round the card, and the least and the most another's does, s.
    static let alone: Double = 0.56
    static let air: ClosedRange<Double> = 0.25...1
    /// How long after one pin the next leaves, and the most the last leaves after the first, s.
    static let follows: Double = 0.045
    static let lastFollows: Double = 0.2
    /// How long a pin gathers itself before it leaves, and the longest one that has to wait does, s.
    static let gathers: Double = 0.02
    static let longestGather: Double = 0.2
    /// How far it draws back meanwhile, in sides of a pin, and how flat it goes.
    static let back: CGFloat = 0.05
    static let squash: CGFloat = 0.08
    /// How much longer it gets at 1000 pt a second, as a share of its size.
    static let stretch: CGFloat = 0.11
    /// How far behind its tip trails, s.
    static let trails: Double = 0.036
    /// How far the pin on the card reaches for one that comes, and how far one pushes it, in sides of a pin.
    static let reach: CGFloat = 0.09
    static let give: CGFloat = 0.07
    /// The furthest a pin goes round the card's pin before it comes in, in radians.
    private static let furthestRound: CGFloat = 2.1

    /// What the pins fly round: the screen, and the card with its tip at the pins' landing.
    struct Room: Equatable {
        var bounds: CGRect = .infinite
        var card: CGRect?
    }

    // MARK: The sides they come in from

    /// The directions from the middle of the pin on the card, clockwise from right with y down, that are clear of the card,
    /// which lies below and to the right of it.
    private static let clear: ClosedRange<CGFloat> = (125 * .pi / 180)...(340 * .pi / 180)

    /// The part of `clear` with space for a pin to come in from inside the screen.
    private static func free(round end: CGPoint, in room: Room, side: CGFloat) -> ClosedRange<CGFloat> {
        let steps = 43, inside = room.bounds.insetBy(dx: side / 2, dy: side / 2), step = (clear.upperBound - clear.lowerBound) / CGFloat(steps)
        var best: (first: Int, count: Int) = (0, 0), count = 0
        for index in 0...steps {
            let angle = clear.lowerBound + CGFloat(index) * step
            count = inside.contains(CGPoint(x: end.x + cos(angle) * 2.2 * side, y: end.y + sin(angle) * 2.2 * side)) ? count + 1 : 0
            if count > best.count { best = (index - count + 1, count) }
        }
        guard best.count > 1 else { return clear }
        return (clear.lowerBound + CGFloat(best.first) * step)...(clear.lowerBound + CGFloat(best.first + best.count - 1) * step)
    }

    /// Where a pin starts, as the card sees it.
    private enum Start {
        case clear
        /// Under the card, so it goes round the card's left edge.
        case under
        /// Past the card's right edge and below its top, so it goes over the top.
        case beyond
    }

    private static func start(_ start: CGPoint, end: CGPoint, card: CGRect?, side: CGFloat) -> Start {
        guard let card, start.y > end.y + side / 2, start.x > card.minX - side / 2 else { return .clear }
        return start.x < card.maxX + side / 2 ? .under : .beyond
    }

    /// Whether a pin starts neither under the card nor past it.
    static func isClear(_ start: CGPoint, end: CGPoint, card: CGRect, side: CGFloat) -> Bool {
        if case .clear = Self.start(start, end: end, card: card, side: side) { true } else { false }
    }

    /// The direction each of the pins at `starts` comes in from, shared out round the free sides of the pin on the card.
    static func sides(of starts: [CGPoint], to end: CGPoint, in room: Room, side: CGFloat) -> [CGFloat] {
        let free = free(round: end, in: room, side: side), wide = free.upperBound - free.lowerBound
        let kinds = starts.map { start($0, end: end, card: room.card, side: side) }
        let own = zip(starts, kinds).map { start, kind -> CGFloat in
            let angle = atan2(start.y - end.y, start.x - end.x)
            if kind == .beyond { return clear.upperBound - max(angle, 0) * 0.6 }
            return angle < .pi / 4 ? angle + 2 * .pi : angle
        }
        /// Up along the card's left edge, no two in a row alike.
        func roundEdge(_ place: Int) -> CGFloat { (132 + CGFloat(place * 17 % 34)) * .pi / 180 }
        let pull: CGFloat = 0.15
        // A little of its own direction stays, so no two layouts come in alike. None goes more than about half way round.
        func near(_ slot: CGFloat, _ own: CGFloat) -> CGFloat {
            let inside = min(max(own, free.lowerBound), free.upperBound), turn = slot + (inside - slot) * pull - own, eases: CGFloat = 0.6
            let far = abs(turn) > furthestRound - eases ? furthestRound - eases + eases * tanh((abs(turn) - furthestRound + eases) / eases) : abs(turn)
            return min(max(own + (turn < 0 ? -far : far), free.lowerBound), free.upperBound)
        }
        guard starts.count > 1 else {
            // One alone swings toward the side with more room.
            return zip(own, kinds).map { own, kind in
                kind == .under ? roundEdge(0) : min(max(own + (free.lowerBound + wide * 0.6 > own ? 0.75 : -0.75), free.lowerBound), free.upperBound)
            }
        }
        // Each comes from well away from those just before it, and no further round than it has to.
        let shared = kinds.count { $0 != .under }
        var left = (0..<shared).map { free.lowerBound + wide * (CGFloat($0) + 0.5) / CGFloat(shared) }, sides: [CGFloat] = []
        for place in starts.indices {
            let last = sides.last
            func cost(_ slot: CGFloat) -> CGFloat {
                let turn = abs(slot - own[place])
                let apart = sides.suffix(3).reversed().enumerated().map { min(abs(slot - $1) + 0.5 * CGFloat($0), 1.9) }.min() ?? 0
                return 0.55 * turn + max(turn - furthestRound, 0) * 4 - apart
            }
            guard kinds[place] != .under, let index = left.indices.min(by: { cost(left[$0]) < cost(left[$1]) }) else {
                sides.append(roundEdge(place))
                continue
            }
            var side = near(left.remove(at: index), own[place])
            if let last, abs(side - last) < least {
                let other = side < last ? last - least : last + least
                side = free.contains(other) ? other : 2 * last - other
            }
            sides.append(min(max(side, free.lowerBound), free.upperBound))
        }
        return sides
    }

    /// The least two that follow each other come in apart, in radians.
    private static let least: CGFloat = 0.55

    // MARK: The way

    /// How far a pin may turn aside from its own curve as it leaves, in radians, to stay clear of the others.
    static let bows: [CGFloat] = [0, 0.3, -0.3, 0.6, -0.6, 0.9, -0.9, 1.2, -1.2]

    /// The way from `start` to `end`, in from `side`, of the one that `leads` or of one that follows. `company` is the middle of
    /// the places the pins start from.
    static func path(from start: CGPoint, to end: CGPoint, side: CGFloat, bow: CGFloat, leads: Bool, company: CGPoint, in room: Room, pin: CGFloat) -> SentPinsPath {
        let dx = end.x - start.x, dy = end.y - start.y, length = hypot(dx, dy)
        // One that is there already goes a hair's breadth, so a share of its way still means something.
        guard length > 0 else { return SentPinsPath(start, end, CGPoint(x: end.x, y: end.y - 0.01), end) }
        let along = CGVector(dx: dx / length, dy: dy / length), from = CGVector(dx: cos(side), dy: sin(side))
        // How far round from straight ahead it comes in, to the right or to the left of the way.
        let turn = atan2(along.dx * from.dy - along.dy * from.dx, -(along.dx * from.dx + along.dy * from.dy)), far = abs(turn)
        let bends: CGFloat = turn < 0 ? -1 : 1, whole = min(length / pin, 1), most = 8 * pin
        // One that starts at the screen's edge has that much more room.
        let within = room.bounds.insetBy(dx: pin / 2 + 4, dy: pin / 2 + 4), isOnScreen = room.bounds.contains(start)
        let open = isOnScreen ? within.union(CGRect(origin: start, size: .zero)) : within
        func inside(_ point: CGPoint) -> CGPoint {
            guard isOnScreen else { return point }
            return CGPoint(x: min(max(point.x, open.minX), open.maxX), y: min(max(point.y, open.minY), open.maxY))
        }
        /// The point `far` from the end towards `way`, or as far as there is room, so it comes in from there all the same.
        func before(_ far: CGFloat, _ way: CGVector) -> CGPoint {
            guard isOnScreen else { return CGPoint(x: end.x + way.dx * far, y: end.y + way.dy * far) }
            let across = abs(way.dx) > 0.001 ? ((way.dx > 0 ? open.maxX : open.minX) - end.x) / way.dx : .infinity
            let down = abs(way.dy) > 0.001 ? ((way.dy > 0 ? open.maxY : open.minY) - end.y) / way.dy : .infinity
            let share = min(far, max(min(across, down), pin))
            return CGPoint(x: end.x + way.dx * share, y: end.y + way.dy * share)
        }
        switch Self.start(start, end: end, card: room.card, side: pin) {
        case .under:
            // It goes as far to the left as the card's edge, and no further, so it stays off the card's words.
            let card = room.card ?? .zero, edge = max(card.minX - 0.8 * pin, room.bounds.minX + pin / 2 + 1)
            let comes = CGPoint(x: edge, y: end.y + max((end.x - edge) * tan(.pi - side), pin, 0.35 * (card.maxY - end.y)))
            func furthest(_ first: CGFloat) -> CGFloat {
                stride(from: 0.2, through: 0.9, by: 0.05).map { SentPinsPath.along(start.x, first, comes.x, end.x, $0) }.min() ?? 0
            }
            let first = SentPinsPath.least(from: edge - (start.x - edge) - 4 * pin, to: max(start.x, edge)) { furthest($0) >= edge }
            return SentPinsPath(start, CGPoint(x: first, y: min(start.y + (0.5 + max(bow, 0)) * pin, open.maxY)), comes, end)
        case .beyond:
            let over = end.y - 1.5 * pin, comes = 1.5 * .pi + (side - 1.5 * .pi) * (side > 1.5 * .pi ? 1 : 0.1)
            let round = min(max((start.x - end.x) * 0.55, 2 * pin), most)
            let last = before(round, CGVector(dx: cos(comes), dy: sin(comes)))
            var first = CGPoint(x: start.x + (0.5 + bow) * pin, y: over - (start.y - over) * 0.2)
            if let card = room.card {
                // Far enough out that it is past the card's corner when it gets there.
                let t = SentPinsPath.least(from: 0, to: 1) { SentPinsPath.along(start.y, first.y, last.y, end.y, $0) <= card.minY }
                let rest = SentPinsPath.along(start.x, 0, last.x, end.x, t)
                first.x = max(first.x, (card.maxX + 0.5 * pin - rest) / max(3 * (1 - t) * (1 - t) * t, 0.05))
            }
            return SentPinsPath(start, inside(first), last, end)
        case .clear: break
        }
        let least = 1.5 * pin * whole
        // The leader swings out the other way first.
        let leaves = (leads ? -bends * min(far, 0.45) : bends * min(far * 0.4, 1.15, max(2.8 - far, 0))) + bow
        let out = min(max(length * 0.34, least), most)
        // The side the way bends to is the side it comes in from.
        let aim = CGVector(dx: along.dx * cos(leaves) - along.dy * sin(leaves), dy: along.dx * sin(leaves) + along.dy * cos(leaves))
        var first = CGPoint(x: start.x + aim.dx * out, y: start.y + aim.dy * out)
        if !leads {
            // In the wake of the others.
            let wake = CGPoint(x: company.x + (end.x - company.x) * 0.45, y: company.y + (end.y - company.y) * 0.45)
            let toward = CGVector(dx: wake.x - first.x, dy: wake.y - first.y), gap = max(hypot(toward.dx, toward.dy), 1), share = 0.4 * min(0.6 * length / gap, 1)
            first = CGPoint(x: first.x + toward.dx * share, y: first.y + toward.dy * share)
        }
        let round = min(max(length * (0.3 + 0.08 * far), least), most * 0.8)
        return SentPinsPath(start, inside(first), before(round, from), end)
    }
}
