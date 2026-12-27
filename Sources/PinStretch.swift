import CoreGraphics

/// How a pin's gel is stretched one way and squashed the other, with its area kept. Several add up.
struct PinStretch: Equatable {
    /// The strain along x, less along y, and between the two.
    private(set) var xx: CGFloat = 0
    private(set) var xy: CGFloat = 0

    init() {}

    /// Longer along `way` by about `share` of its size, or shorter below 0.
    init(_ share: CGFloat, along way: CGVector) {
        let length = hypot(way.dx, way.dy)
        guard length > 0 else { return }
        let (x, y) = (way.dx / length, way.dy / length)
        (xx, xy) = (share * (x * x - y * y), share * 2 * x * y)
    }

    static func + (one: PinStretch, other: PinStretch) -> PinStretch {
        var both = one
        (both.xx, both.xy) = (one.xx + other.xx, one.xy + other.xy)
        return both
    }

    static func += (one: inout PinStretch, other: PinStretch) { one = one + other }

    /// The most it lengthens the pin, as a share of its size.
    var most: CGFloat { hypot(xx, xy) }

    /// How much longer it is along `way`, a direction 1 long.
    func longer(along way: CGVector) -> CGFloat { exp(xx * (way.dx * way.dx - way.dy * way.dy) + 2 * xy * way.dx * way.dy) }

    /// No more than `limit`, which it nears without a corner.
    func eased(to limit: CGFloat) -> PinStretch {
        guard most > 0.0001 else { return self }
        var eased = self
        let share = limit * tanh(most / limit) / most
        (eased.xx, eased.xy) = (xx * share, xy * share)
        return eased
    }

    /// The matrix that takes a place on the stretched pin to its place on the round one.
    var undoing: (xx: CGFloat, xy: CGFloat, yy: CGFloat) {
        let most = most
        guard most > 0.0001 else { return (1, 0, 1) }
        let even = cosh(most), odd = sinh(most) / most
        return (even - odd * xx, -odd * xy, even + odd * xx)
    }

    func undone(_ way: CGVector) -> CGVector {
        let m = undoing
        return CGVector(dx: m.xx * way.dx + m.xy * way.dy, dy: m.xy * way.dx + m.yy * way.dy)
    }
}
