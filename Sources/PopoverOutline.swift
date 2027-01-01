import CoreGraphics

/// The outline of a comment's popover, its body and its arrow as one shape, while it grows out of its marker and at rest.
/// It opens as a teardrop: the far edge leads, and the shoulders beside the arrow fill in last. The arrow's tip never moves,
/// so nothing the popover does brings it nearer to the marker.
///
/// It is worked out in a space of its own: `u` runs along the marker's side and `v` away from the marker, with the
/// arrow's tip at zero.
struct PopoverOutline: Equatable {
    /// How wide the arrow's foot is on each side of its middle, a share of how far the arrow reaches.
    static let footShare: CGFloat = 16 / 11
    /// How far the body may reach past its place at rest while it moves.
    static let reach: CGFloat = 16
    /// How far the arrow's tip stays from its marker.
    static let standOff: CGFloat = 4

    var side: PinPopoverPlace.Side
    var body: CGSize
    /// The arrow's middle along the edge it is on, from the body's top or left.
    var along: CGFloat
    var arrow: CGFloat
    var corner: CGFloat

    /// The body and the arrow.
    var size: CGSize {
        side.isBeside ? CGSize(width: body.width + arrow, height: body.height) : CGSize(width: body.width, height: body.height + arrow)
    }

    /// The body and the arrow, y down, with the arrow's tip at `tip`.
    func frame(tip: CGPoint) -> CGRect {
        let origin = switch side {
        case .right: CGPoint(x: tip.x, y: tip.y - along)
        case .left: CGPoint(x: tip.x - size.width, y: tip.y - along)
        case .under: CGPoint(x: tip.x - along, y: tip.y)
        case .over: CGPoint(x: tip.x - along, y: tip.y - size.height)
        }
        return CGRect(origin: origin, size: size)
    }

    /// The body in `frame(tip:)`, from that frame's top left corner.
    var bodyInFrame: CGRect {
        CGRect(origin: CGPoint(x: side == .right ? arrow : 0, y: side == .under ? arrow : 0), size: body)
    }

    /// The outline at `shares` of the way out of the marker, y down from the top left corner of `frame(tip:)`.
    func path(_ shares: PopoverShares = .whole, thickness: CGFloat = 1) -> CGPath {
        let path = CGMutablePath(), turn = turned
        path.move(to: .zero, transform: turn)
        for curve in Form(self, shares, thickness: thickness).curves {
            path.addCurve(to: curve.end, control1: curve.leaving, control2: curve.arriving, transform: turn)
        }
        path.closeSubpath()
        return path
    }

    /// From (u, v) to the frame's own coordinates.
    private var turned: CGAffineTransform {
        switch side {
        case .right: CGAffineTransform(a: 0, b: 1, c: 1, d: 0, tx: 0, ty: along)
        case .left: CGAffineTransform(a: 0, b: 1, c: -1, d: 0, tx: size.width, ty: along)
        case .under: CGAffineTransform(a: 1, b: 0, c: 0, d: 1, tx: along, ty: 0)
        case .over: CGAffineTransform(a: 1, b: 0, c: 0, d: -1, tx: along, ty: size.height)
        }
    }
}

private struct Curve {
    var leaving: CGPoint
    var arriving: CGPoint
    var end: CGPoint

    /// The same curve on the arrow's other side, drawn from its end back to `start`.
    func mirrored(from start: CGPoint) -> Curve {
        Curve(leaving: CGPoint(x: -arriving.x, y: arriving.y), arriving: CGPoint(x: -leaving.x, y: leaving.y), end: CGPoint(x: -start.x, y: start.y))
    }
}

/// The measures of the outline in one step of its motion.
private struct Form {
    /// Where the body ends on each side of the arrow, and its near and far edges.
    private let before: CGFloat
    private let after: CGFloat
    private let near: CGFloat
    private let far: CGFloat
    /// How far the shoulders lag behind the near edge, and the far corners behind the middle of the far edge.
    private let shoulderLag: CGFloat
    private let farLag: CGFloat
    /// How far the shoulders are drawn in towards the arrow.
    private let drawnIn: CGFloat
    private let nearCorner: CGFloat
    private let farCorner: CGFloat
    private let foot: CGFloat
    /// How straight the line from the arrow to the shoulder is.
    private let straight: CGFloat

    init(_ outline: PopoverOutline, _ shares: PopoverShares, thickness: CGFloat) {
        let length = outline.side.isBeside ? outline.body.height : outline.body.width
        let depth = outline.side.isBeside ? outline.body.width : outline.body.height
        let home = outline.along, rest = length - home, reach = PopoverOutline.reach
        let late = 1 - shares.corners, pull = max(shares.lead - shares.follow, 0) * thickness
        let deep = CGFloat(20).mixed(with: depth, shares.away)
        let narrow: CGFloat = 12, thin: CGFloat = 9, wide = narrow.mixed(with: min(home, rest), shares.along)
        before = min(narrow.mixed(with: home, shares.along), home + reach)
        after = min(narrow.mixed(with: rest, shares.along), rest + reach)
        near = outline.arrow - 2 * late
        far = min(outline.arrow + deep + 9 * pull, outline.arrow + depth + reach)
        shoulderLag = max(0.62 * deep * late, 0) + 3 * pull
        farLag = 9 * pull
        drawnIn = max(0.25 * wide * late, 0)
        nearCorner = outline.corner + 16 * late
        farCorner = outline.corner + 16 * pull
        foot = thin.mixed(with: outline.arrow * PopoverOutline.footShare, shares.corners)
        straight = (1.4 * late).held(0, 1)
    }

    /// Always as many curves, from the arrow's tip round the body and back.
    var curves: [Curve] {
        let across = max(before + after, 8), ahead = half(after, across: across), behind = half(before, across: across)
        let edge = CGVector(dx: (ahead.farEnd.x + behind.farEnd.x) / 3, dy: (ahead.farEnd.x + behind.farEnd.x) / 3)
        var curves = ahead.curves
        curves.append(Curve(leaving: CGPoint(x: ahead.farEnd.x - edge.dx, y: ahead.farEnd.y + edge.dy * ahead.bow),
                            arriving: CGPoint(x: -behind.farEnd.x + edge.dx, y: behind.farEnd.y + edge.dy * behind.bow),
                            end: CGPoint(x: -behind.farEnd.x, y: behind.farEnd.y)))
        let starts = [.zero] + behind.curves.dropLast().map(\.end)
        for (curve, start) in zip(behind.curves, starts).reversed() { curves.append(curve.mirrored(from: start)) }
        return curves
    }

    /// One side of the arrow, from its tip to where the far edge begins, and how steeply that edge bows there.
    private func half(_ reach: CGFloat, across: CGFloat) -> (curves: [Curve], farEnd: CGPoint, bow: CGFloat) {
        let reach = max(reach, 4), foot = foot.held(3, reach * 0.62), drawnIn = drawnIn.held(-8, max(reach - foot - 2, 0))
        let tall = max(far - near, 6), farLag = farLag.held(-8, tall * 0.3), lag = shoulderLag.held(0, tall * 0.6)
        let edge = tall - farLag - lag, scale = min(1, near / 6, foot / 6), run = reach - drawnIn - foot
        let nearCorner = min(nearCorner, run * 0.96, edge * 0.48), farCorner = min(farCorner, across * 0.48, reach * 0.98, edge * 0.48)
        // How steeply the shoulder falls away from the marker, and how much each edge bows so its middle is where it should be.
        let fall = min(lag / (nearCorner + (run - nearCorner) * (1 + straight) / 2), 7)
        let bow = farLag / (farCorner + max(across - 2 * farCorner, 0) / 4)
        let both = min(drawnIn, 0), lean = drawnIn / edge, rest = max(edge - nearCorner - farCorner, 0) / 4
        let nearLean = (lean + both / (nearCorner + rest)).held(-0.8, 0.8), farLean = (lean - both / (farCorner + rest)).held(-0.8, 0.8)
        let shoulder = CGVector.unit(1, fall), slack = nearCorner * min(hypot(1, fall), 1.7)
        let atShoulder = Corner(at: CGPoint(x: reach - drawnIn, y: near + lag), in: shoulder, by: slack, out: .unit(nearLean, 1), by: nearCorner)
        let atFar = Corner(at: CGPoint(x: reach, y: far - farLag), in: .unit(farLean, 1), by: farCorner, out: .unit(-1, bow), by: farCorner)
        let cap = CGPoint(x: 4.3 * scale, y: 2.1 * scale), root = CGPoint(x: foot, y: near)
        let flank = hypot(root.x - cap.x, root.y - cap.y), leave = CGVector.unit(1, 1), arrive = CGVector.unit(1, straight * fall)
        let start = atShoulder.from, third = hypot(start.x - root.x, start.y - root.y) / 3, rise = (atFar.from.y - atShoulder.curve.end.y) / 3
        let curves = [
            Curve(leaving: CGPoint(x: 1.4 * scale, y: 0), arriving: CGPoint(x: 2.7 * scale, y: 0.5 * scale), end: cap),
            Curve(leaving: cap.moved(leave, flank * 0.4), arriving: root.moved(arrive, -flank * 0.34), end: root),
            Curve(leaving: root.moved(arrive, third), arriving: start.moved(shoulder, -third), end: start),
            atShoulder.curve,
            Curve(leaving: CGPoint(x: atShoulder.curve.end.x + nearLean * rise, y: atShoulder.curve.end.y + rise),
                  arriving: CGPoint(x: atFar.from.x - farLean * rise, y: atFar.from.y - rise), end: atFar.from),
            atFar.curve,
        ]
        return (curves, atFar.curve.end, bow)
    }
}

/// A round corner where two edges would meet, touching each edge its own distance from there.
private struct Corner {
    let from: CGPoint
    let curve: Curve

    init(at point: CGPoint, in arriving: CGVector, by before: CGFloat, out leaving: CGVector, by after: CGFloat) {
        let turn = acos((arriving.dx * leaving.dx + arriving.dy * leaving.dy).held(-1, 1))
        let pull = turn > 0.02 ? 1 - 4 / 3 * tan(turn / 4) / tan(turn / 2) : 1 / 3
        from = point.moved(arriving, -before)
        curve = Curve(leaving: point.moved(arriving, -before * pull), arriving: point.moved(leaving, after * pull), end: point.moved(leaving, after))
    }
}

private extension CGFloat {
    func mixed(with other: CGFloat, _ share: CGFloat) -> CGFloat { self + (other - self) * share }
    func held(_ least: CGFloat, _ most: CGFloat) -> CGFloat { Swift.min(Swift.max(self, least), most) }
}

private extension CGVector {
    static func unit(_ dx: CGFloat, _ dy: CGFloat) -> CGVector {
        let length = hypot(dx, dy)
        return CGVector(dx: dx / length, dy: dy / length)
    }
}

private extension CGPoint {
    func moved(_ way: CGVector, _ distance: CGFloat) -> CGPoint { CGPoint(x: x + way.dx * distance, y: y + way.dy * distance) }
}
