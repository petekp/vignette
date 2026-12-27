import CoreGraphics

/// What live ink's veil leaves clear, in the coordinates of whoever draws it: the boxes a person drew.
struct LiveVeilOpening: Equatable {
    /// A box a person drew. A click on a point has none, and neither has a drag too short to place an area.
    struct Box: Equatable {
        let id: Mark.ID
        let area: CGRect

        init?(_ pin: LivePin, id: Mark.ID, smallest: CGFloat) {
            guard let area = pin.area, min(area.width, area.height) >= smallest else { return nil }
            self.id = id
            self.area = area
        }
    }

    var boxes: [Box]

    /// Kept fully clear round a box, for the half of its outline that is outside its edge.
    static let margin: CGFloat = 3
    /// How far past the margin the dark becomes whole.
    static let softness: CGFloat = 8
    /// How far from a box the dark is whole.
    static let reach = margin + softness

    /// The boxes that reach into `room`, without those inside another.
    func areas(in room: CGRect) -> [CGRect] {
        let reaching = boxes.map(\.area).filter { $0.insetBy(dx: -Self.reach, dy: -Self.reach).intersects(room) }
        return reaching.enumerated().filter { index, area in
            !reaching.enumerated().contains { other, outer in other != index && outer.contains(area) && (outer != area || other < index) }
        }.map(\.element)
    }

    /// How much of the veil's strength shows at `point`, 0 to 1. Where the edges of two boxes meet, their darkness is
    /// multiplied, which rounds the corner between them.
    func darkness(at point: CGPoint) -> CGFloat {
        areas(in: .infinite).map { area in
            let x = max(area.minX - point.x, point.x - area.maxX, 0), y = max(area.minY - point.y, point.y - area.maxY, 0)
            return Self.smoothstep((hypot(x, y) - Self.margin) / Self.softness)
        }.reduce(1, *)
    }

    static func smoothstep(_ t: CGFloat) -> CGFloat {
        let t = min(max(t, 0), 1)
        return t * t * (3 - 2 * t)
    }
}
