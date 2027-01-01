import CoreGraphics

/// Where the comment by a pin is: on which side of its teardrop, how tall, and where along its edge the
/// arrow is. `tip` is on the teardrop's outline, `Metrics.standOff` from where the arrow's tip is drawn, and the
/// comment slides along its arrow to keep clear of what is around it (`PinPopoverRule`). In the coordinates of
/// the editor's flipped view, y down.
struct PinPopoverPlace: Equatable {
    /// The side of the teardrop the comment is on, in the order it is tried.
    enum Side: CaseIterable {
        case right, left, under, over

        /// Right or left of the teardrop, where the comment slides up and down.
        var isBeside: Bool { self == .right || self == .left }
    }

    /// The comment's own measures, in screen points.
    struct Metrics: Equatable {
        var width: CGFloat
        /// How far the arrow reaches out of the body, and half its width at the foot.
        var arrow: CGFloat
        var arrowHalf: CGFloat
        var corner: CGFloat
        /// The room kept to the screen's edges and to what the comment avoids.
        var gap: CGFloat
        /// As tall as the field alone.
        var fieldOnly: CGFloat
        /// As tall as one three-line comment and a full field. A comment is not cut below this to clear its area.
        var roomy: CGFloat
        /// How far the arrow's tip stays from its teardrop, or from the ring round it.
        var standOff: CGFloat = 0

        /// From the teardrop to the body.
        var reach: CGFloat { standOff + arrow }

        /// These measures with the arrow's tip clear of a ring that reaches `ring` out of the teardrop.
        func clear(of ring: CGFloat) -> Metrics {
            var clear = self
            clear.standOff += ring
            return clear
        }

        /// The nearest the arrow's middle comes to a corner: with the corner tightened, and with it whole.
        var nearest: CGFloat { arrowHalf + 1 }
        var round: CGFloat { arrowHalf + corner }

        /// The body on `side` of `tip`, a point on the teardrop, with `tip` across from the point `along` its edge.
        func body(_ side: Side, tip: CGPoint, along: CGFloat, height: CGFloat) -> CGRect {
            let origin = switch side {
            case .right: CGPoint(x: tip.x + reach, y: tip.y - along)
            case .left: CGPoint(x: tip.x - reach - width, y: tip.y - along)
            case .under: CGPoint(x: tip.x - along, y: tip.y + reach)
            case .over: CGPoint(x: tip.x - along, y: tip.y - reach - height)
            }
            return CGRect(origin: origin, size: CGSize(width: width, height: height))
        }
    }

    struct Surroundings: Equatable {
        /// The screen without its menu bar and Dock.
        var screen: CGRect
        /// The picture's frame, which cuts off the teardrops of a zoomed picture.
        var frame: CGRect
        /// The square the teardrop fits in, which way it points, and the point it marks.
        var teardrop: CGRect
        var orientation: PinTeardrop.Orientation
        var pin: CGPoint
        /// How far the ring of a selected pin reaches out of the teardrop, 0 without one.
        var ring: CGFloat = 0
        /// The pin's area, which the comment covers only when nothing else is left.
        var area: CGRect?
        /// What the comment never lies over: the toolbar, the stack's column, a lone thumbnail, a decision's panel.
        var blocks: [CGRect] = []
        /// The other teardrops and clusters in view.
        var otherPins: [CGRect] = []

        /// The pin's own point is in the frame. The comment hides while it is not.
        var showsPin: Bool { frame.insetBy(dx: -PinPopoverRule.near, dy: -PinPopoverRule.near).contains(pin) }
    }

    /// How tall the comment wants to be: now, and with its field full.
    struct Wanted: Equatable {
        var height: CGFloat
        var grown: CGFloat
    }

    let side: Side
    let tip: CGPoint
    /// The arrow's middle along the edge it is on, from the body's top or left.
    let along: CGFloat
    /// The body's height, which is less than wanted when the comments above the field scroll.
    let height: CGFloat
    /// `along` as the comment opened, which it goes back to when there is room.
    let home: CGFloat
    /// It opened nearer than the gap to something, and may stay that near.
    let opensClose: Bool
    /// The height it opened at when it was cut to clear its area, which it keeps.
    let cap: CGFloat

    func body(_ metrics: Metrics) -> CGRect { metrics.body(side, tip: tip, along: along, height: height) }

    func with(along: CGFloat, height: CGFloat) -> PinPopoverPlace {
        PinPopoverPlace(side: side, tip: tip, along: along, height: height, home: home, opensClose: opensClose, cap: cap)
    }

    func with(tip: CGPoint) -> PinPopoverPlace {
        PinPopoverPlace(side: side, tip: tip, along: along, height: height, home: home, opensClose: opensClose, cap: cap)
    }
}
