import SwiftUI

/// A line settling onto its shape: how far each point and width still is from the shape, spent by a
/// spring. Each change adds its own offset over the shape as it is now, so a new shape while the line
/// is still moving carries on from where the line is, at the speed it has. When the pen lifts, the
/// line's end lets go first and its start `stagger` later, so the settling runs back along the line
/// from where the hand left it.
@MainActor
struct InkSettle {
    /// One change still settling: each point's offset from its place on the shape and each width's
    /// from its width, when it began, how long after that each point lets go, when it is still, and
    /// whether it is the hand's own, the one an arrow's head grows with.
    private struct Offset {
        var points: [CGVector]
        var widths: [CGFloat]
        var start: CFTimeInterval
        var delays: [CFTimeInterval]
        var still: CFTimeInterval
        var fromHand: Bool
    }

    private var offsets: [Offset] = []
    private let spring: Spring
    private let duration: Double
    private let bounce: Double
    /// The line's width in points, which its widths are multiples of.
    private let width: CGFloat
    /// How far past its shape a point swings, as a share of the way it came.
    private let overshoot: CGFloat

    /// `drawn` settling onto `shape` from `now`, both with the same number of points.
    init(from drawn: InkHand.Stroke, onto shape: InkHand.Stroke, width: CGFloat, at now: CFTimeInterval,
         duration: Double, bounce: Double, stagger: Double) {
        spring = Spring(duration: duration, bounce: bounce)
        self.duration = duration
        self.bounce = bounce
        self.width = width
        let damping = spring.dampingRatio
        overshoot = damping < 1 ? CGFloat(exp(-damping * .pi / (1 - damping * damping).squareRoot())) : 0
        let last = max(drawn.points.count - 1, 1)
        add(from: drawn, onto: shape, at: now, delays: drawn.points.indices.map { stagger * Double(last - $0) / Double(last) }, fromHand: true)
    }

    /// The shape changed from `old` to `new` at `now`: the line goes on from where it is.
    mutating func reshape(from old: InkHand.Stroke, to new: InkHand.Stroke, at now: CFTimeInterval) {
        guard old.points.count == new.points.count else { return }
        add(from: old, onto: new, at: now, delays: Array(repeating: 0, count: new.points.count), fromHand: false)
    }

    private mutating func add(from: InkHand.Stroke, onto shape: InkHand.Stroke, at now: CFTimeInterval, delays: [CFTimeInterval], fromHand: Bool) {
        let points = zip(from.points, shape.points).map { CGVector(dx: $0.x - $1.x, dy: $0.y - $1.y) }
        let widths = zip(from.widths, shape.widths).map { $0 - $1 }
        let farthest = max(points.map { hypot($0.dx, $0.dy) }.max() ?? 0, (widths.map(abs).max() ?? 0) * width)
        let still = now + (delays.max() ?? 0) + Anim.settle(duration, bounce: bounce, distance: farthest, within: 0.25)
        offsets.append(Offset(points: points, widths: widths, start: now, delays: delays, still: still, fromHand: fromHand))
    }

    /// `shape` with what is still to settle at `now` added to it.
    func stroke(on shape: InkHand.Stroke, at now: CFTimeInterval) -> InkHand.Stroke {
        var stroke = shape
        for offset in offsets where offset.points.count == stroke.points.count {
            for index in stroke.points.indices {
                let left = remaining(offset, index, at: now)
                stroke.points[index].x += offset.points[index].dx * left
                stroke.points[index].y += offset.points[index].dy * left
                stroke.widths[index] = max(stroke.widths[index] + offset.widths[index] * left, 0)
            }
        }
        return stroke
    }

    /// How grown an arrow's head is at `now`: it comes in as the line's end reaches its place.
    func headGrown(at now: CFTimeInterval) -> CGFloat {
        guard let hand = offsets.first(where: \.fromHand), !hand.points.isEmpty else { return 1 }
        let reached = min(max(1 - remaining(hand, hand.points.count - 1, at: now), 0), 1)
        return reached * reached
    }

    /// The share of `offset` still left at point `index` at `now`, below 0 while it swings past.
    private func remaining(_ offset: Offset, _ index: Int, at now: CFTimeInterval) -> CGFloat {
        let time = now - offset.start - offset.delays[index]
        guard time > 0 else { return 1 }
        return 1 - CGFloat(spring.value(target: 1.0, time: time))
    }

    /// Lets go of what has settled by `now`, and answers whether anything still moves.
    mutating func moves(at now: CFTimeInterval) -> Bool {
        offsets.removeAll { now >= $0.still }
        return !offsets.isEmpty
    }

    /// The farthest the line can be from `shape` either way while it settles: two points for each of
    /// its points, the corners of the box it stays in.
    func reach(over shape: InkHand.Stroke) -> InkHand.Stroke {
        var low = shape.points, high = shape.points
        for offset in offsets where offset.points.count == shape.points.count {
            for (index, vector) in offset.points.enumerated() {
                low[index].x += min(vector.dx, -vector.dx * overshoot); high[index].x += max(vector.dx, -vector.dx * overshoot)
                low[index].y += min(vector.dy, -vector.dy * overshoot); high[index].y += max(vector.dy, -vector.dy * overshoot)
            }
        }
        return InkHand.Stroke(points: low + high, widths: shape.widths + shape.widths)
    }
}
