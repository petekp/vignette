import CoreGraphics

/// Where three pins that melt together touch each other, the gel closes in on a gap between them for a frame before it covers
/// it, and a light edge would flash inside the gel. The last of the three reaches less far, so the gap stays open to one side.
/// Where the pins themselves close it in, the gap is filled.
extension SentPinsLook {
    mutating func closeGaps() {
        var parts = melted
        guard parts.count > 2 else { return }
        for one in parts.indices.dropFirst(2) { for two in 1..<one { for three in 0..<two {
            let around = [parts[one], parts[two], parts[three]]
            guard let gap = Self.gap(between: around), Self.distance(to: parts, from: gap.middle) > -0.05,
                  Self.isClosed(in: parts, round: gap.middle) else { continue }
            if let neck = parts[one].melt?.neck, let open = Self.openNeck(of: one, in: parts, round: gap.middle) {
                parts[one].melt?.neck = neck * open
                melted[one].melt?.neck = neck * open
                continue
            }
            var fill = parts[one]
            fill.rect = CGRect(x: gap.middle.x - gap.radius, y: gap.middle.y - gap.radius, width: 2 * gap.radius, height: 2 * gap.radius)
            (fill.radius, fill.sharpRadius) = (gap.radius, gap.radius)
            fill.drop = .init(tail: .zero)
            fill.melt = .init(neck: 2 * gap.radius + 6, lightRuns: fill.melt?.lightRuns ?? 0)
            melted.append(fill)
        } } }
    }

    /// The circle that touches all three of `shapes` from outside, or nil when they are too far apart to close one in.
    private static func gap(between shapes: [PinGel.Shape]) -> (middle: CGPoint, radius: CGFloat)? {
        let middles = shapes.map(\.middle), most = shapes.map(\.radius).min() ?? 0
        var at = CGPoint(x: middles.reduce(0) { $0 + $1.x } / 3, y: middles.reduce(0) { $0 + $1.y } / 3), distances: [CGFloat] = []
        for _ in 0..<16 {
            distances = shapes.map { $0.distance(from: at) }
            let mean = distances.reduce(0, +) / 3
            for (middle, distance) in zip(middles, distances) {
                let away = CGVector(dx: at.x - middle.x, dy: at.y - middle.y), long = max(hypot(away.dx, away.dy), 0.001)
                at.x += away.dx / long * (mean - distance) * 0.6
                at.y += away.dy / long * (mean - distance) * 0.6
            }
        }
        guard let least = distances.min(), let greatest = distances.max(), least > 0, greatest - least < 1, greatest < most else { return nil }
        return (at, greatest)
    }

    /// The widest share of the neck of the part at `index` that leaves the gap round `middle` open to one side, or nil when none does.
    private static func openNeck(of index: Int, in parts: [PinGel.Shape], round middle: CGPoint) -> CGFloat? {
        guard let neck = parts[index].melt?.neck else { return nil }
        var tried = parts
        func isOpen(_ share: CGFloat) -> Bool {
            tried[index].melt?.neck = neck * share
            return !isClosed(in: tried, round: middle)
        }
        var open: CGFloat = 0.05, shut: CGFloat = 1
        guard isOpen(open) else { return nil }
        for _ in 0..<5 {
            let half = (open + shut) / 2
            if isOpen(half) { open = half } else { shut = half }
        }
        return open
    }

    /// Whether the gel is there in each of 16 directions from `middle`.
    private static func isClosed(in parts: [PinGel.Shape], round middle: CGPoint) -> Bool {
        (0..<16).allSatisfy { index in
            let way = CGFloat(index) * .pi / 8
            var far: CGFloat = 0
            while far < 24 {
                let left = distance(to: parts, from: CGPoint(x: middle.x + cos(way) * far, y: middle.y + sin(way) * far))
                if left <= 0.02 { return true }
                far += max(left, 0.15)
            }
            return false
        }
    }

    /// From a point to the one surface `parts` melt into, below 0 inside it, as the shader has it (`melted` in `InkGelPieces.metal`).
    private static func distance(to parts: [PinGel.Shape], from point: CGPoint) -> CGFloat {
        parts.dropFirst().reduce(parts[0].distance(from: point)) { distance, part in
            let next = part.distance(from: point), reach = max(part.melt?.neck ?? 0, 0.005), near = max(reach - abs(distance - next), 0) / reach
            return min(distance, next) - near * near * reach / 4
        }
    }
}

private extension PinGel.Shape {
    var middle: CGPoint { CGPoint(x: rect.midX, y: rect.midY) }

    /// From a point to the edge of a pin that flies, below 0 inside it.
    func distance(from point: CGPoint) -> CGFloat {
        let stretch = drop?.stretch ?? .init(), tail = stretch.undone(drop?.tail ?? .zero), at = stretch.undone(CGVector(dx: point.x - rect.midX, dy: point.y - rect.midY))
        let far = hypot(tail.dx, tail.dy), narrows = radius - sharpRadius
        guard far > narrows + 0.001 else { return hypot(at.dx, at.dy) - radius }
        let x = abs(tail.dx * at.dy - tail.dy * at.dx) / far, y = (tail.dx * at.dx + tail.dy * at.dy) / far
        let leans = narrows / far, along = sqrt(max(1 - leans * leans, 0)), place = along * y - leans * x
        if place < 0 { return hypot(x, y) - radius }
        return place > along * far ? hypot(x, y - far) - sharpRadius : x * along + y * leans - radius
    }
}
