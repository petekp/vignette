import Foundation
import simd

/// A point in the demo's desktop points.
typealias DeskPoint = SIMD2<Double>

/// The whale on the demo's page, in desktop points: a humpback's spine from the snout to the flukes,
/// its back and belly, two pectoral fins and the flukes, at any size of flukes.
struct InkDemoWhale: Sendable {
    /// The spine, snout first, and the body's half-height above it (the back) and below it (the belly).
    private static let spine: [DeskPoint] = [[110, 372], [138, 375], [170, 383], [206, 398], [244, 418], [284, 438], [326, 456], [368, 473],
                                             [410, 489], [450, 505], [488, 523], [525, 549], [552, 567], [577, 583]]
    private static let backRadii: [Double] = [5, 18, 26, 31, 34, 35, 34, 31, 28, 23, 17, 12, 9, 8]
    private static let bellyRadii: [Double] = [7, 23, 35, 43, 48, 50, 48, 43, 35, 26, 17, 12, 9, 8]
    /// One fluke in the tail's own frame: along the tail, and across it toward the back.
    private static let flukeUp: [DeskPoint] = [[0, 8], [6, 22], [11, 38], [16, 52], [21, 64], [34, 62], [39, 50], [38, 35], [34, 20], [30, 8]]
    private static let fluke: [DeskPoint] = flukeUp + [[22, 0]] + flukeUp.reversed().map { [$0.x, -$0.y] }
    /// The sketch's tail, before the second comment grows it: flukes at half their size.
    static let smallTail = 0.5

    let spine: [DeskPoint]
    let normals: [DeskPoint]
    let backRadii: [Double]
    let bellyRadii: [Double]
    /// Each spine point's share of the spine's length, from the snout.
    let along: [Double]
    let nearFin: Blade
    let farFin: Blade
    /// The tail's end, its direction, and across it toward the back.
    let tail: (end: DeskPoint, along: DeskPoint, across: DeskPoint)

    init() {
        let spine = Self.catmull(Self.spine, per: 6), n = spine.count
        let back = Self.catmull(Self.backRadii.enumerated().map { [Double($0.offset), $0.element] }, per: 6).map(\.y)
        bellyRadii = Self.catmull(Self.bellyRadii.enumerated().map { [Double($0.offset), $0.element] }, per: 6).map(\.y)
        // A small dorsal fin two thirds along the back.
        backRadii = back.enumerated().map { i, r in
            let d = Double(i) / Double(n - 1) - 0.655
            return r + (d < 0 ? 9 * exp(-pow(d / 0.05, 2)) : 9 * max(0, 1 - d / 0.022))
        }
        let lengths = Self.cumulativeLengths(spine)
        along = lengths.map { $0 / (lengths.last ?? 1) }
        nearFin = Blade([[304, 476], [324, 508], [346, 538], [372, 563], [400, 584]], width: 26)
        farFin = Blade([[336, 462], [350, 488], [366, 508]], width: 16)
        normals = Self.normals(spine)
        let end = spine[n - 1], direction = simd_normalize(end - spine[n - 4])
        tail = (end, direction, DeskPoint(direction.y, -direction.x))
        self.spine = spine
    }

    /// The whale's outline with its flukes at `flukes` of their full size.
    struct Pose {
        let body: [DeskPoint]
        let flukes: [DeskPoint]
        let nearFin: [DeskPoint]
        let farFin: [DeskPoint]
        let nearLead: [DeskPoint]
        let eye: DeskPoint
        let mouth: [DeskPoint]
    }

    func pose(flukes size: Double) -> Pose {
        let back = spine.indices.map { spine[$0] + normals[$0] * backRadii[$0] }
        let belly = spine.indices.map { spine[$0] - normals[$0] * bellyRadii[$0] }
        let forward = DeskPoint(-normals[0].y, normals[0].x), capRadius = (backRadii[0] + bellyRadii[0]) / 2
        let capCentre = spine[0] + normals[0] * ((backRadii[0] - bellyRadii[0]) / 2)
        let cap = (0...8).map { j -> DeskPoint in
            let th = Double.pi * Double(j) / 8
            return capCentre - normals[0] * (capRadius * cos(th)) - forward * (capRadius * 1.15 * sin(th))
        }
        return Pose(body: cap + back.dropFirst() + belly.dropFirst().reversed(), flukes: Self.fluke.map { fluke($0 * size) },
                    nearFin: nearFin.outline, farFin: farFin.outline, nearLead: nearFin.lead, eye: at(0.15, -0.18),
                    mouth: [(0, -0.15), (0.03, -0.3), (0.06, -0.42), (0.09, -0.5), (0.118, -0.55)].map { at($0.0, $0.1) })
    }

    /// A point on the body: `s` from the snout (0) to the tail (1), `v` from the belly (-1) to the back (1).
    func at(_ s: Double, _ v: Double) -> DeskPoint {
        let f = min(1, max(0, s)) * Double(spine.count - 1), i = min(spine.count - 2, Int(f)), u = f - Double(i)
        let centre = spine[i] + (spine[i + 1] - spine[i]) * u
        let normal = normals[i] + (normals[i + 1] - normals[i]) * u
        let r = v >= 0 ? InkDemoScript.lerp(backRadii[i], backRadii[i + 1], u) * v : InkDemoScript.lerp(bellyRadii[i], bellyRadii[i + 1], u) * v
        return centre + normal * r
    }

    /// A point in the tail's frame: along the tail, and across it toward the back.
    func fluke(_ point: DeskPoint) -> DeskPoint { tail.end + tail.along * point.x + tail.across * point.y }

    // MARK: Curves

    /// A fin: its centre line, and its leading and trailing edges, tapering to the tip.
    struct Blade: Sendable {
        let centre: [DeskPoint]
        let lead: [DeskPoint]
        let outline: [DeskPoint]

        init(_ control: [DeskPoint], width: Double) {
            let centre = InkDemoWhale.catmull(control, per: 8), n = centre.count
            var lead: [DeskPoint] = [], trail: [DeskPoint] = []
            for (i, p) in centre.enumerated() {
                let a = centre[max(0, i - 1)], b = centre[min(n - 1, i + 1)], d = b - a, l = max(simd_length(d), 1e-9)
                let normal = DeskPoint(d.y / l, -d.x / l), q = Double(i) / Double(n - 1)
                let w = width * pow(1 - q, 0.55) * (q < 0.12 ? 0.72 + 2.3 * q : 1) + 1.2
                lead.append(p - normal * (w / 2))
                trail.append(p + normal * (w / 2))
            }
            self.centre = centre
            self.lead = lead
            outline = lead + trail.reversed()
        }
    }

    static func catmull(_ points: [DeskPoint], per: Int) -> [DeskPoint] {
        var out: [DeskPoint] = []
        for i in 0..<(points.count - 1) {
            let p0 = points[max(0, i - 1)], p1 = points[i], p2 = points[i + 1], p3 = points[min(points.count - 1, i + 2)]
            for j in 0..<per {
                let t = Double(j) / Double(per), t2 = t * t, t3 = t2 * t
                let a = 2 * p1, b = (p2 - p0) * t, c = (2 * p0 - 5 * p1 + 4 * p2 - p3) * t2, d = (3 * p1 - p0 - 3 * p2 + p3) * t3
                out.append(0.5 * (a + b + c + d))
            }
        }
        if let last = points.last { out.append(last) }
        return out
    }

    static func cumulativeLengths(_ points: [DeskPoint]) -> [Double] {
        var lengths = [0.0]
        for i in 1..<points.count { lengths.append(lengths[i - 1] + simd_distance(points[i], points[i - 1])) }
        return lengths
    }

    static func normals(_ points: [DeskPoint]) -> [DeskPoint] {
        let n = points.count
        return points.indices.map { i in
            let d = points[min(n - 1, i + 1)] - points[max(0, i - 1)], l = max(simd_length(d), 1e-9)
            return DeskPoint(d.y / l, -d.x / l)
        }
    }
}
