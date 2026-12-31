import CoreGraphics
import simd

/// Which pixels a gel's boxes light.
extension PinGelPieces {
    static func rect(_ sides: SIMD4<Float>) -> CGRect {
        CGRect(x: CGFloat(sides.x), y: CGFloat(sides.y), width: CGFloat(max(sides.z - sides.x, 0)), height: CGFloat(max(sides.w - sides.y, 0)))
    }

    /// The pixels of `clip` that `boxes` light, as rects that never overlap: a rod's four bands, or a box's whole rect.
    static func places(_ boxes: [Box], within clip: CGRect) -> [CGRect] {
        // Every pixel the light may touch: the outer sides rounded out, the hole's rounded in.
        var lit = boxes.map { box in
            (outer: rect(box.outer).integral, hole: rect(SIMD4(lowHalf: box.hole.lowHalf.rounded(.up), highHalf: box.hole.highHalf.rounded(.down))))
        }
        // An area's handles reach a little past the band along its edge. The band widens to take them in, as
        // each would otherwise leave three slivers.
        for (small, box) in zip(lit, boxes) where box.look.z <= 0 {
            let centre = CGPoint(x: small.outer.midX, y: small.outer.midY)
            for i in lit.indices where !lit[i].hole.isEmpty && lit[i].outer.contains(centre) && !lit[i].hole.contains(centre) {
                lit[i].outer = lit[i].outer.union(small.outer)
                lit[i].hole = narrowed(lit[i].hole, clearOf: small.outer)
            }
        }
        return lit.reduce(into: []) { places, box in
            let outer = box.outer.intersection(clip)
            guard !outer.isEmpty else { return }
            var new = subtract(box.hole, from: outer)
            for place in places where place.intersects(outer) { new = new.flatMap { subtract(place, from: $0) } }
            places += new
        }
    }

    /// `hole` with the side `rect` crosses moved in until it no longer does.
    private static func narrowed(_ hole: CGRect, clearOf rect: CGRect) -> CGRect {
        guard hole.intersects(rect) else { return hole }
        let minX = rect.minX <= hole.minX ? min(rect.maxX, hole.maxX) : hole.minX
        let maxX = rect.maxX >= hole.maxX ? max(rect.minX, minX) : hole.maxX
        return CGRect(x: minX, y: hole.minY, width: maxX - minX, height: hole.height)
    }

    /// `rect` without `hole`: the whole width above and below it, and what is left on either side.
    private static func subtract(_ hole: CGRect, from rect: CGRect) -> [CGRect] {
        let hole = hole.intersection(rect)
        guard !hole.isEmpty else { return [rect] }
        return [CGRect(x: rect.minX, y: rect.minY, width: rect.width, height: hole.minY - rect.minY),
                CGRect(x: rect.minX, y: hole.maxY, width: rect.width, height: rect.maxY - hole.maxY),
                CGRect(x: rect.minX, y: hole.minY, width: hole.minX - rect.minX, height: hole.height),
                CGRect(x: hole.maxX, y: hole.minY, width: rect.maxX - hole.maxX, height: hole.height)].filter { !$0.isEmpty }
    }
}
