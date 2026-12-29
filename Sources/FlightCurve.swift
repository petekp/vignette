import CoreGraphics

/// The shape of a flight: how far it bows to one side of the straight path, and how much the card
/// swells, at every point along the way. Both peak in the middle and are nothing at the ends, so a
/// card still leaves and lands exactly where the layout puts it.
///
/// The amounts come from the motion-scaled tweaks, so `motion: 0` and Reduce Motion give a straight
/// line.
struct FlightCurve: Equatable {
    var arc: CGFloat        // how far the path bows, as a fraction of its length
    var arcMax: CGFloat     // the bow never exceeds this many points, however long the flight
    var depth: CGFloat      // how much larger the card is in the middle; 0.05 is five percent

    static let straight = FlightCurve(arc: 0, arcMax: 0, depth: 0)

    init(arc: CGFloat, arcMax: CGFloat, depth: CGFloat) {
        self.arc = arc
        self.arcMax = arcMax
        self.depth = depth
    }

    init(ui: UITweaks) {
        self.init(arc: ui.flightArc, arcMax: ui.flightArcMax, depth: ui.flightDepth)
    }

    /// Where a card is drawn relative to the straight path, and how much bigger it is there.
    struct Placement: Equatable {
        var offset: CGSize
        var scale: CGFloat
    }

    /// The placement for a card the straight path has carried to `point`. `from` and `to` are the
    /// ends of the path, in the same coordinates as `point`, with y down.
    func placement(at point: CGPoint, from: CGPoint, to: CGPoint) -> Placement {
        let flat = Placement(offset: .zero, scale: 1)
        let dx = to.x - from.x, dy = to.y - from.y
        let length = (dx * dx + dy * dy).squareRoot()
        guard length > 0.5 else { return flat }
        // How far along the path the card is: 0 at `from`, 1 at `to`. A spring overshoots its
        // target, and past either end the card is simply on the line.
        let t = min(1, max(0, ((point.x - from.x) * dx + (point.y - from.y) * dy) / (length * length)))
        let peak = 4 * t * (1 - t)
        guard peak > 0 else { return flat }
        // Perpendicular to the path: up from one that runs mostly sideways, left from one that runs
        // mostly up or down, so the bow swings into the screen instead of off its right edge. The
        // side belongs to the line and not to the direction of travel, so a flight that turns
        // around keeps bowing the same way instead of snapping across the path.
        var nx = -dy / length, ny = dx / length
        if abs(dx) >= abs(dy) ? ny > 0 : nx > 0 { nx = -nx; ny = -ny }
        let bow = min(length * arc, arcMax) * peak
        return Placement(offset: CGSize(width: nx * bow, height: ny * bow), scale: 1 + depth * peak)
    }

    /// The frame a card is drawn in at `t` of the way from `from` to `to`. y runs down.
    func frame(at t: CGFloat, from: CGRect, to: CGRect) -> CGRect {
        let mix = { (a: CGFloat, b: CGFloat) in a + (b - a) * t }
        let center = CGPoint(x: mix(from.midX, to.midX), y: mix(from.midY, to.midY))
        let placed = placement(at: center, from: CGPoint(x: from.midX, y: from.midY), to: CGPoint(x: to.midX, y: to.midY))
        let size = CGSize(width: mix(from.width, to.width) * placed.scale, height: mix(from.height, to.height) * placed.scale)
        return CGRect(x: center.x + placed.offset.width - size.width / 2, y: center.y + placed.offset.height - size.height / 2,
                      width: size.width, height: size.height)
    }

    /// Where to aim a card that flies from `from` past the vertical `edge`, so that its top is level with `place`,
    /// beyond the edge, as the last of it crosses. Aimed at `place` itself it crosses higher, since the path and
    /// the bow come down until the very end.
    func aim(leaving from: CGRect, past edge: CGFloat, levelWith place: CGRect) -> CGRect {
        let travel = place.minX - from.minX
        var aimed = place, t = (edge - from.minX) / travel
        guard t > 0, t < 1 else { return place }
        // Where it is aimed moves the bow, and the bow the moment it crosses: four rounds bring it within half a point.
        for _ in 0..<4 {
            let crossing = frame(at: t, from: from, to: aimed)
            aimed.origin.y += (place.minY - crossing.minY) / t
            t += (edge - crossing.minX) / travel
        }
        return aimed
    }

    /// Two placements read at the same point, mixed: `t` 0 is all of `was`, 1 all of `now`. A
    /// flight aimed down a new path in mid-air crosses from the old bow to the new one over the
    /// rest of its animation instead of stepping sideways in a frame. At 1 only the new path
    /// counts, and its placement at its own target is nothing, so the card still lands there.
    static func blend(_ was: Placement, _ now: Placement, _ t: CGFloat) -> Placement {
        let t = min(1, max(0, t))
        return Placement(offset: CGSize(width: was.offset.width + (now.offset.width - was.offset.width) * t,
                                        height: was.offset.height + (now.offset.height - was.offset.height) * t),
                         scale: was.scale + (now.scale - was.scale) * t)
    }
}
