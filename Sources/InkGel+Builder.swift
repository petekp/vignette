import AppKit

extension InkGel {
    /// Lays a mark's pieces out in px from `origin`, each as triangles over the pixels its distance
    /// matters to: its edge and its shadow's reach past it.
    struct Builder {
        /// The floats of a vertex, as `GelVertex` in InkGel.metal has them.
        static let floats = 9

        let width: CGFloat
        let origin: CGPoint
        let scale: CGFloat
        let reach: CGFloat

        /// The whole of `shape`: its line, its round ends and its head.
        func vertices(_ shape: Shape) -> [Float] {
            ends(of: shape.stroke) + segments(shape.stroke, 0..<max(shape.stroke.points.count - 1, 0)) + head(shape)
        }

        /// Segments `range` of `stroke`, segment `i` joining points `i` and `i + 1`. Each segment covers
        /// a quad mitred to its neighbours, so together they cover the line's reach without gaps; at a
        /// turn too sharp to mitre, a square round the point covers what the quads miss.
        func segments(_ stroke: InkHand.Stroke, _ range: Range<Int>) -> [Float] {
            var out: [Float] = []
            let points = stroke.points
            guard points.count > 1, !range.isEmpty else { return out }
            out.reserveCapacity(range.count * 6 * Self.floats)
            for index in range {
                let next = index + 1
                let n = normal(points, index)
                let (ma, la) = miter(points, at: index, stroke: stroke), (mb, lb) = miter(points, at: next, stroke: stroke)
                let a0 = CGPoint(x: points[index].x + ma.x * la, y: points[index].y + ma.y * la)
                let a1 = CGPoint(x: points[index].x - ma.x * la, y: points[index].y - ma.y * la)
                let b0 = CGPoint(x: points[next].x + mb.x * lb, y: points[next].y + mb.y * lb)
                let b1 = CGPoint(x: points[next].x - mb.x * lb, y: points[next].y - mb.y * lb)
                for p in [a0, a1, b0, a1, b1, b0] { put(&out, p, (index, next), stroke) }
                if index > 0, ma.x * n.x + ma.y * n.y < Self.sharpest {
                    square(&out, round: points[index], half: extent(stroke, index), (index - 1, index), stroke)
                    square(&out, round: points[index], half: extent(stroke, index), (index, next), stroke)
                }
            }
            return out
        }

        /// The line's round ends: a square round each end, lit as its segment's capsule.
        func ends(of stroke: InkHand.Stroke) -> [Float] {
            var out: [Float] = []
            let points = stroke.points
            guard let last = points.indices.last else { return out }
            square(&out, round: points[0], half: extent(stroke, 0), (0, min(1, last)), stroke)
            guard last > 0 else { return out }
            square(&out, round: points[last], half: extent(stroke, last), (last - 1, last), stroke)
            return out
        }

        /// The head: a square over its corners and its shadow's reach past them.
        func head(_ shape: Shape) -> [Float] {
            guard shape.head.count > 2, let first = shape.head.first else { return [] }
            let box = shape.head.reduce(CGRect(origin: first, size: .zero)) { $0.union(CGRect(origin: $1, size: .zero)) }
                .insetBy(dx: -reach - 2, dy: -reach - 2)
            let s = Float(scale)
            var out: [Float] = []
            for p in [CGPoint(x: box.minX, y: box.minY), CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.minX, y: box.maxY),
                      CGPoint(x: box.maxX, y: box.minY), CGPoint(x: box.maxX, y: box.maxY), CGPoint(x: box.minX, y: box.maxY)] {
                out += [Float(p.x - origin.x) * s, Float(p.y - origin.y) * s, 0, 0, 0, 0, 0, 0, 1]
            }
            return out
        }

        /// A miter's cosine below this is too sharp to mitre: the quads would reach twice the line's
        /// extent and on past it.
        private static let sharpest: CGFloat = 0.5

        /// The direction a point's quad corners lie in from it, and how far: the mean of its two
        /// segments' normals, as far as keeps each quad's edge the line's extent from its segment.
        private func miter(_ points: [CGPoint], at index: Int, stroke: InkHand.Stroke) -> (CGPoint, CGFloat) {
            let e = extent(stroke, index)
            let after = normal(points, min(index, points.count - 2))
            guard index > 0, index < points.count - 1 else { return (after, e) }
            let before = normal(points, index - 1)
            let sum = CGPoint(x: before.x + after.x, y: before.y + after.y)
            let length = hypot(sum.x, sum.y)
            guard length > 1e-3 else { return (after, e) }
            let m = CGPoint(x: sum.x / length, y: sum.y / length)
            return (m, e / max(m.x * after.x + m.y * after.y, Self.sharpest))
        }

        /// The unit normal of segment `index`, or of the nearest one before it with a length.
        private func normal(_ points: [CGPoint], _ index: Int) -> CGPoint {
            var i = index
            while i >= 0 {
                let dx = points[i + 1].x - points[i].x, dy = points[i + 1].y - points[i].y
                let length = hypot(dx, dy)
                if length > 1e-4 { return CGPoint(x: -dy / length, y: dx / length) }
                i -= 1
            }
            return CGPoint(x: 0, y: 1)
        }

        /// How far past point `index` its pieces reach: the widest of it and its neighbours, and its shadow.
        private func extent(_ stroke: InkHand.Stroke, _ index: Int) -> CGFloat {
            let near = max(index - 1, 0)...min(index + 1, stroke.points.count - 1)
            return near.map { half(stroke, $0) }.max()! + reach + 2
        }

        private func half(_ stroke: InkHand.Stroke, _ index: Int) -> CGFloat { max(stroke.widths[index] * width / 2, 0.05) }

        private func square(_ into: inout [Float], round p: CGPoint, half: CGFloat, _ segment: (Int, Int), _ stroke: InkHand.Stroke) {
            for (dx, dy) in [(-1, -1), (1, -1), (-1, 1), (1, -1), (1, 1), (-1, 1)] as [(CGFloat, CGFloat)] {
                put(&into, CGPoint(x: p.x + dx * half, y: p.y + dy * half), segment, stroke)
            }
        }

        private func put(_ into: inout [Float], _ p: CGPoint, _ segment: (Int, Int), _ stroke: InkHand.Stroke) {
            let s = Float(scale)
            let a = stroke.points[segment.0], b = stroke.points[segment.1]
            into += [Float(p.x - origin.x) * s, Float(p.y - origin.y) * s, Float(a.x - origin.x) * s, Float(a.y - origin.y) * s,
                     Float(b.x - origin.x) * s, Float(b.y - origin.y) * s, Float(half(stroke, segment.0)) * s,
                     Float(half(stroke, segment.1)) * s, 0]
        }
    }
}
