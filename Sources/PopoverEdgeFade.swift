import CoreGraphics

/// The fade of a popover's content at its outline while that moves: the content has faded to nothing at the outline, and is whole
/// `depth` inside it. So nothing is ever cut: what the outline is about to cross has gone before it gets there.
struct PopoverEdgeFade {
    /// How far apart the points are that stand for the outline.
    private static let step: CGFloat = 6
    private static let deepest: CGFloat = 20
    /// Nothing is drawn in the corners of the box the content fills: what is nearest to them, a picture or a button, is round.
    private static let roundness: CGFloat = 12
    /// How near the outline comes to the content before that starts to fade, or as near as it is at rest, and how fast the fade
    /// deepens from there.
    private static let starts: CGFloat = 1
    private static let deepens: CGFloat = 9

    let depth: CGFloat
    /// The line halfway through the fade, which a blur of a quarter of `depth` turns into the fade.
    let middle: CGPath

    /// The fade inside `path`, which is `outline` in one step of its motion, for content that stays `margin` inside the body. Nil while
    /// all of it can be whole.
    init?(_ path: CGPath, of outline: PopoverOutline, margin: CGFloat) {
        let content = outline.bodyInFrame.insetBy(dx: margin, dy: margin), points = path.points(every: Self.step)
        let starts = min(Self.room(outline.path().points(every: Self.step), around: content), Self.starts)
        let depth = min((starts - Self.room(points, around: content)) * Self.deepens, Self.deepest)
        guard depth > 0.3 else { return nil }
        self.init(depth: depth, middle: Self.path(points, drawnInBy: depth / 2))
    }

    private init(depth: CGFloat, middle: CGPath) {
        (self.depth, self.middle) = (depth, middle)
    }

    /// The same fade for an outline moved or scaled by `transform`, which turns nothing.
    func moved(by transform: CGAffineTransform) -> PopoverEdgeFade {
        var transform = transform
        return PopoverEdgeFade(depth: depth * abs(transform.a), middle: middle.copy(using: &transform) ?? middle)
    }

    /// How far the closed line through `points` is from `content`, and less than nothing once it has crossed into it.
    private static func room(_ points: [CGPoint], around content: CGRect) -> CGFloat {
        let box = content.insetBy(dx: roundness, dy: roundness)
        let corners = [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.minX, y: box.maxY), CGPoint(x: box.maxX, y: box.maxY)]
        var least = CGFloat.infinity
        for (index, point) in points.enumerated() {
            let across = max(box.minX - point.x, point.x - box.maxX), along = max(box.minY - point.y, point.y - box.maxY)
            let isOutside = across > 0 || along > 0
            guard isOutside else {
                least = min(least, max(across, along))
                continue
            }
            // A corner may be nearest to the line between two points.
            let next = points[(index + 1) % points.count], line = CGPoint(x: next.x - point.x, y: next.y - point.y), length = line.x * line.x + line.y * line.y
            least = min(least, hypot(max(across, 0), max(along, 0)))
            guard length > 0 else { continue }
            for corner in corners {
                let share = ((corner.x - point.x) * line.x + (corner.y - point.y) * line.y) / length
                guard share > 0, share < 1 else { continue }
                least = min(least, hypot(point.x + share * line.x - corner.x, point.y + share * line.y - corner.y))
            }
        }
        return least - roundness
    }

    /// The line `distance` inside the closed line through `points`. Where that line is too narrow to have one, it has none.
    private static func path(_ points: [CGPoint], drawnInBy distance: CGFloat) -> CGPath {
        let path = CGMutablePath(), count = points.count
        guard count > 2 else { return path }
        var area: CGFloat = 0
        for (index, point) in points.enumerated() {
            let next = points[(index + 1) % count]
            area += point.x * next.y - next.x * point.y
        }
        let inward: CGFloat = area > 0 ? 1 : -1, nearest = (distance - 0.5) * (distance - 0.5)
        var line: [CGPoint] = []
        for index in points.indices {
            let before = points[(index + count - 1) % count], after = points[(index + 1) % count], length = hypot(after.x - before.x, after.y - before.y)
            guard length > 0 else { continue }
            let moved = CGPoint(x: points[index].x - (after.y - before.y) / length * distance * inward,
                                y: points[index].y + (after.x - before.x) / length * distance * inward)
            // Nearer to another part of the outline than it may be, it is past the middle of a narrow part.
            let isPastMiddle = distance > 0.5 && points.contains { ($0.x - moved.x) * ($0.x - moved.x) + ($0.y - moved.y) * ($0.y - moved.y) < nearest }
            if !isPastMiddle { line.append(moved) }
        }
        if line.count > 2 {
            path.addLines(between: line)
            path.closeSubpath()
        }
        return path
    }
}

private extension CGPath {
    /// Points along its curves, no two of them next to each other much further apart than `step`.
    func points(every step: CGFloat) -> [CGPoint] {
        var points: [CGPoint] = [], last = CGPoint.zero
        applyWithBlock { element in
            let given = element.pointee.points
            switch element.pointee.type {
            case .moveToPoint:
                last = given[0]
            case .addCurveToPoint:
                let from = last, (leaving, arriving, end) = (given[0], given[1], given[2])
                let length = hypot(leaving.x - from.x, leaving.y - from.y) + hypot(arriving.x - leaving.x, arriving.y - leaving.y) + hypot(end.x - arriving.x, end.y - arriving.y)
                let count = max(Int((length / step).rounded(.up)), 1)
                for index in 1...count {
                    let t = CGFloat(index) / CGFloat(count), s = 1 - t
                    let (a, b, c, d) = (s * s * s, 3 * s * s * t, 3 * s * t * t, t * t * t)
                    points.append(CGPoint(x: a * from.x + b * leaving.x + c * arriving.x + d * end.x, y: a * from.y + b * leaving.y + c * arriving.y + d * end.y))
                }
                last = end
            default:
                break
            }
        }
        return points
    }
}
