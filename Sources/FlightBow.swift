import SwiftUI

/// Bows the straight path the flight's frame is taking, and swells the card around its middle.
/// Its animatable data is that frame's centre and how much of each path's bow is drawn, so both the position along
/// the path and a change of path move with the frame's own animation. A flight aimed somewhere else in mid-air bends
/// across to the new bow instead of stepping sideways, also while it still bends from the one before.
struct Bow: GeometryEffect {
    var center: CGPoint
    let paths: [TransitionLayer.Path]
    var shares: BowShares

    var animatableData: AnimatablePair<CGPoint.AnimatableData, BowShares> {
        get { AnimatablePair(CGPoint.AnimatableData(center.x, center.y), shares) }
        set {
            center = CGPoint(x: newValue.first.first, y: newValue.first.second)
            shares = newValue.second
        }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        let placed = FlightCurve.mixed(zip(paths, shares.values).map { path, share in
            (path.curve.placement(at: center, from: path.from, to: path.to), share)
        })
        let mid = CGPoint(x: size.width / 2, y: size.height / 2)
        return ProjectionTransform(CGAffineTransform.identity
            .translatedBy(x: placed.offset.width, y: placed.offset.height)
            .translatedBy(x: mid.x, y: mid.y)
            .scaledBy(x: placed.scale, y: placed.scale)
            .translatedBy(x: -mid.x, y: -mid.y))
    }
}

/// How much of each path's bow a flight draws, in the order it took the paths. Each share moves on a spring of its own,
/// and together they come to 1.
struct BowShares: VectorArithmetic {
    var values: [Double]

    static var zero: BowShares { BowShares(values: []) }
    static func + (a: BowShares, b: BowShares) -> BowShares { combine(a, b, +) }
    static func - (a: BowShares, b: BowShares) -> BowShares { combine(a, b, -) }
    mutating func scale(by factor: Double) { values = values.map { $0 * factor } }
    /// As for `LiftParts`: a whole share can be hundreds of points.
    var magnitudeSquared: Double { values.reduce(0) { $0 + $1 * $1 } * 1_000_000 }

    private static func combine(_ a: BowShares, _ b: BowShares, _ operation: (Double, Double) -> Double) -> BowShares {
        BowShares(values: (0..<max(a.values.count, b.values.count)).map { i in
            operation(i < a.values.count ? a.values[i] : 0, i < b.values.count ? b.values[i] : 0)
        })
    }
}

/// Moves a flight sideways on the animation given for it. `offset` after `position` runs on the position's animation
/// instead (macOS 15.7.7).
struct Across: GeometryEffect {
    var distance: CGFloat

    var animatableData: CGFloat {
        get { distance }
        set { distance = newValue }
    }

    func effectValue(size: CGSize) -> ProjectionTransform {
        ProjectionTransform(CGAffineTransform(translationX: distance, y: 0))
    }
}
