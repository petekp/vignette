import CoreGraphics

/// The way one of a sent comment's pins flies to its card: one curve that bends one way and never heads back, and a
/// speed that rises once and falls once.
struct SentPinsPath: Equatable {
    private static let steps = 32
    /// The most the curve may turn from the straight line as it lands.
    private static let mostTurn: CGFloat = .pi / 4
    /// How far along the straight line the curve is pulled aside, and the most pt it is pulled. It passes at half that.
    private static let pull: (at: CGFloat, most: CGFloat) = (0.6, 150)

    private let points: (CGPoint, CGPoint, CGPoint)
    /// How far along the curve each of `steps` equal steps of its parameter ends.
    private let lengths: [CGFloat]

    /// `side` is the direction, from the landing, that pins landing together come in from.
    init(from start: CGPoint, to end: CGPoint, side: CGVector) {
        let dx = end.x - start.x, dy = end.y - start.y, length = hypot(dx, dy)
        guard length > 0 else {
            points = (end, end, end)
            lengths = Array(repeating: 0, count: Self.steps + 1)
            return
        }
        let along = CGVector(dx: dx / length, dy: dy / length), across = CGVector(dx: -along.dy, dy: along.dx)
        let turn = min(max(atan2(side.dx * across.dx + side.dy * across.dy, -(side.dx * along.dx + side.dy * along.dy)), -Self.mostTurn), Self.mostTurn)
        let forward = length * Self.pull.at
        let aside = min(max((length - forward) * tan(turn), -Self.pull.most), Self.pull.most)
        points = (start, CGPoint(x: start.x + along.dx * forward + across.dx * aside, y: start.y + along.dy * forward + across.dy * aside), end)
        var lengths: [CGFloat] = [0], before = start
        for step in 1...Self.steps {
            let next = Self.point(points, CGFloat(step) / CGFloat(Self.steps))
            lengths.append(lengths[step - 1] + hypot(next.x - before.x, next.y - before.y))
            before = next
        }
        self.lengths = lengths
    }

    static func == (one: SentPinsPath, other: SentPinsPath) -> Bool { one.points == other.points }

    var length: CGFloat { lengths[Self.steps] }

    /// The point `share` of the curve's length along it.
    func point(_ share: CGFloat) -> CGPoint {
        guard length > 0, share > 0 else { return points.0 }
        guard share < 1 else { return points.2 }
        let far = share * length
        let step = min(max((lengths.firstIndex { $0 > far } ?? Self.steps) - 1, 0), Self.steps - 1)
        let from = CGFloat(step) / CGFloat(Self.steps), left = far - lengths[step]
        // The speed at the step's start and end says how the parameter runs inside it.
        let first = speed(from), last = speed(from + 1 / CGFloat(Self.steps)), change = (last - first) * CGFloat(Self.steps)
        let within = abs(change) < 0.001 ? left / first : (sqrt(max(first * first + 2 * change * left, 0)) - first) / change
        return Self.point(points, min(from + within, 1))
    }

    private func speed(_ t: CGFloat) -> CGFloat {
        let u = 1 - t, (a, b, c) = points
        return max(2 * hypot(u * (b.x - a.x) + t * (c.x - b.x), u * (b.y - a.y) + t * (c.y - b.y)), 0.001)
    }

    private static func point(_ points: (CGPoint, CGPoint, CGPoint), _ t: CGFloat) -> CGPoint {
        let u = 1 - t, (a, b, c) = points
        return CGPoint(x: u * u * a.x + 2 * u * t * b.x + t * t * c.x, y: u * u * a.y + 2 * u * t * b.y + t * t * c.y)
    }

    // MARK: Time

    /// How far along the way a pin is after `time`, a share of its flight. It starts from rest and comes to rest,
    /// later when it lands `among` others, so they do not wait at its edge.
    static func travelled(_ time: CGFloat, among: Bool) -> CGFloat {
        let x = min(max(time, 0), 1), early = x * x * (6 - 8 * x + 3 * x * x), late = x * x * (3 - 2 * x)
        return among ? early + (late - early) / 8 : early
    }
}
