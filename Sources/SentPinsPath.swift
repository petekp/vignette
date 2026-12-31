import CoreGraphics

/// The way one of a sent comment's pins flies to its card: one curve, or several that go on from each other.
struct SentPinsPath: Equatable {
    private static let steps = 40

    /// The start, and then each curve's two handles and its end.
    private let points: [CGPoint]
    /// How far along the way each of `steps` equal steps of each curve's parameter ends.
    private let lengths: [CGFloat]
    /// How many of its curves go behind the card's plane, from the first.
    private let behind: Int

    init(_ start: CGPoint, _ leaves: CGPoint, _ comes: CGPoint, _ end: CGPoint) { self.init([start, leaves, comes, end], behind: 0) }

    init(_ points: [CGPoint], behind: Int) {
        self.points = points
        self.behind = behind
        let count = (points.count - 1) / 3 * Self.steps
        var lengths: [CGFloat] = [0], before = points[0]
        lengths.reserveCapacity(count + 1)
        for step in 1...count {
            let next = Self.point(points, CGFloat(step) / CGFloat(Self.steps))
            lengths.append(lengths[step - 1] + hypot(next.x - before.x, next.y - before.y))
            before = next
        }
        self.lengths = lengths
    }

    static func == (one: SentPinsPath, other: SentPinsPath) -> Bool { one.points == other.points }

    private var last: Int { points.count - 1 }

    /// The same way when its ends have moved to `start` and `end`. It leaves and lands in the directions it did, and what goes round the card
    /// goes along with it.
    func moved(from start: CGPoint, to end: CGPoint) -> SentPinsPath {
        let (from, to) = (CGVector(dx: start.x - points[0].x, dy: start.y - points[0].y), CGVector(dx: end.x - points[last].x, dy: end.y - points[last].y))
        guard from != .zero || to != .zero else { return self }
        return SentPinsPath(points.enumerated().map { index, point in
            let by = index < 2 ? from : to
            return CGPoint(x: point.x + by.dx, y: point.y + by.dy)
        }, behind: behind)
    }

    var length: CGFloat { lengths[lengths.count - 1] }
    /// How far apart its ends are.
    var reach: CGFloat { hypot(points[last].x - points[0].x, points[last].y - points[0].y) }
    /// The share of the way from which it is in front of the card, 0 for all of it.
    var front: CGFloat { length > 0 ? lengths[behind * Self.steps] / length : 0 }

    /// The directions it leaves and lands in.
    var leaves: CGVector { Self.unit(points[0], points[1], or: points[last]) }
    var lands: CGVector { Self.unit(points[last - 1], points[last], or: points[0]) }

    private static func unit(_ from: CGPoint, _ to: CGPoint, or other: CGPoint) -> CGVector {
        let to = from == to ? other : to, length = hypot(to.x - from.x, to.y - from.y)
        return length > 0 ? CGVector(dx: (to.x - from.x) / length, dy: (to.y - from.y) / length) : .zero
    }

    /// The point `share` of the way's length along it.
    func point(_ share: CGFloat) -> CGPoint {
        guard length > 0, share > 0 else { return points[0] }
        guard share < 1 else { return points[last] }
        let far = share * length, count = lengths.count - 1
        // The step it is in: the last whose start is no further.
        var (step, beyond) = (0, count)
        while beyond - step > 1 {
            let middle = (step + beyond) / 2
            if lengths[middle] > far { beyond = middle } else { step = middle }
        }
        let curve = step / Self.steps, from = CGFloat(step - curve * Self.steps) / CGFloat(Self.steps), left = far - lengths[step]
        // The speed at the step's start and end says how the parameter runs inside it.
        let first = speed(curve, from), last = speed(curve, from + 1 / CGFloat(Self.steps)), change = (last - first) * CGFloat(Self.steps)
        let within = abs(change) < 0.001 ? left / first : (sqrt(max(first * first + 2 * change * left, 0)) - first) / change
        return Self.point(points, CGFloat(curve) + min(from + within, 1))
    }

    private func speed(_ curve: Int, _ t: CGFloat) -> CGFloat {
        let u = 1 - t, at = curve * 3
        func along(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat { 3 * (u * u * (b - a) + 2 * u * t * (c - b) + t * t * (d - c)) }
        return max(hypot(along(points[at].x, points[at + 1].x, points[at + 2].x, points[at + 3].x),
                         along(points[at].y, points[at + 1].y, points[at + 2].y, points[at + 3].y)), 0.001)
    }

    /// Where the way is at `t`, whose whole part counts the curves before it.
    private static func point(_ points: [CGPoint], _ t: CGFloat) -> CGPoint {
        let curve = min(Int(t), (points.count - 1) / 3 - 1), at = curve * 3, t = t - CGFloat(curve)
        return CGPoint(x: along(points[at].x, points[at + 1].x, points[at + 2].x, points[at + 3].x, t),
                       y: along(points[at].y, points[at + 1].y, points[at + 2].y, points[at + 3].y, t))
    }

    /// Where a curve is on one axis at its parameter `t`, from its four points on it.
    static func along(_ start: CGFloat, _ leaves: CGFloat, _ comes: CGFloat, _ end: CGFloat, _ t: CGFloat) -> CGFloat {
        let u = 1 - t
        return u * u * u * start + 3 * u * u * t * leaves + 3 * u * t * t * comes + t * t * t * end
    }

    /// The least number between two that `passes`, when every greater one does too.
    static func least(from: CGFloat, to: CGFloat, _ passes: (CGFloat) -> Bool) -> CGFloat {
        var (before, after) = (from, to)
        for _ in 0..<20 {
            let middle = (before + after) / 2
            if passes(middle) { after = middle } else { before = middle }
        }
        return after
    }
}
