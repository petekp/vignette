import CoreGraphics

/// The way one of a sent comment's pins flies to its card: one curve.
struct SentPinsPath: Equatable {
    private static let steps = 40

    private let points: [CGPoint]
    /// How far along the curve each of `steps` equal steps of its parameter ends.
    private let lengths: [CGFloat]

    init(_ start: CGPoint, _ leaves: CGPoint, _ comes: CGPoint, _ end: CGPoint) {
        points = [start, leaves, comes, end]
        var lengths: [CGFloat] = [0], before = start
        lengths.reserveCapacity(Self.steps + 1)
        for step in 1...Self.steps {
            let next = Self.point(points, CGFloat(step) / CGFloat(Self.steps))
            lengths.append(lengths[step - 1] + hypot(next.x - before.x, next.y - before.y))
            before = next
        }
        self.lengths = lengths
    }

    static func == (one: SentPinsPath, other: SentPinsPath) -> Bool { one.points == other.points }

    /// The same way when its ends have moved to `start` and `end`. It leaves and lands in the directions it did.
    func moved(from start: CGPoint, to end: CGPoint) -> SentPinsPath {
        guard start != points[0] || end != points[3] else { return self }
        return SentPinsPath(start, CGPoint(x: points[1].x + start.x - points[0].x, y: points[1].y + start.y - points[0].y),
                            CGPoint(x: points[2].x + end.x - points[3].x, y: points[2].y + end.y - points[3].y), end)
    }

    var length: CGFloat { lengths[Self.steps] }

    /// The directions it leaves and lands in.
    var leaves: CGVector { Self.unit(points[0], points[1], or: points[3]) }
    var lands: CGVector { Self.unit(points[2], points[3], or: points[0]) }

    private static func unit(_ from: CGPoint, _ to: CGPoint, or other: CGPoint) -> CGVector {
        let to = from == to ? other : to, length = hypot(to.x - from.x, to.y - from.y)
        return length > 0 ? CGVector(dx: (to.x - from.x) / length, dy: (to.y - from.y) / length) : .zero
    }

    /// The point `share` of the curve's length along it.
    func point(_ share: CGFloat) -> CGPoint {
        guard length > 0, share > 0 else { return points[0] }
        guard share < 1 else { return points[3] }
        let far = share * length
        let step = min(max((lengths.firstIndex { $0 > far } ?? Self.steps) - 1, 0), Self.steps - 1)
        let from = CGFloat(step) / CGFloat(Self.steps), left = far - lengths[step]
        // The speed at the step's start and end says how the parameter runs inside it.
        let first = speed(from), last = speed(from + 1 / CGFloat(Self.steps)), change = (last - first) * CGFloat(Self.steps)
        let within = abs(change) < 0.001 ? left / first : (sqrt(max(first * first + 2 * change * left, 0)) - first) / change
        return Self.point(points, min(from + within, 1))
    }

    private func speed(_ t: CGFloat) -> CGFloat {
        let u = 1 - t
        func along(_ a: CGFloat, _ b: CGFloat, _ c: CGFloat, _ d: CGFloat) -> CGFloat { 3 * (u * u * (b - a) + 2 * u * t * (c - b) + t * t * (d - c)) }
        return max(hypot(along(points[0].x, points[1].x, points[2].x, points[3].x), along(points[0].y, points[1].y, points[2].y, points[3].y)), 0.001)
    }

    private static func point(_ points: [CGPoint], _ t: CGFloat) -> CGPoint {
        CGPoint(x: along(points[0].x, points[1].x, points[2].x, points[3].x, t), y: along(points[0].y, points[1].y, points[2].y, points[3].y, t))
    }

    /// Where the curve is on one axis at its parameter `t`, from its four points on it.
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
