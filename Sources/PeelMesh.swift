import Metal
import simd

/// A card's shape as points for `Peel.metal`. Every row runs from edge to edge, so the outline is the
/// mesh's own edge. Every card has the same number of rows and columns, so all share one set of indices.
struct PeelMesh {
    /// `PeelVertex` in Peel.metal.
    struct Vertex {
        var x: Float, y: Float
        var outX: Float = 0, outY: Float = 0
        var back: Float = 0
    }

    /// How finely a sheet is cut: the sheet itself, and the coarser one its shadow is made from.
    struct Grid {
        let columns: Int
        let middleRows: Int
        /// Every how many of the corner's points gets a row.
        let cornerStep: Int
        static let sheet = Grid(columns: 76, middleRows: 40, cornerStep: 1)
        static let shadow = Grid(columns: 22, middleRows: 12, cornerStep: 3)

        fileprivate var cornerPoints: [Int] {
            let last = PeelMesh.corner.count - 1
            return (0...last).filter { $0 % cornerStep == 0 || $0 == last }
        }
        fileprivate var rows: Int { cornerPoints.count * 2 + middleRows - 1 }

        var indices: [UInt16] {
            (0..<rows - 1).flatMap { row in
                (0..<columns).flatMap { column in
                    let a = UInt16(row * (columns + 1) + column), b = a + UInt16(columns + 1)
                    return [a, b, a + 1, a + 1, b, b + 1]
                }
            }
        }
    }

    let size: CGSize
    let sheet: MTLBuffer
    let shadow: MTLBuffer
    /// The sheet's cut edge, a strip round the outline as thick as the sheet.
    let edge: MTLBuffer
    let edgeCount: Int
    /// Points round the outline, and the centre.
    let outline: [SIMD2<Double>]

    init?(size: CGSize, corner: CGFloat, device: MTLDevice) {
        let width = Float(size.width), height = Float(size.height)
        let radius = min(Float(corner), min(width, height) / 2 / Self.reach)
        let sheet = Self.points(.sheet, width: width, height: height, radius: radius)
        let shadow = Self.points(.shadow, width: width, height: height, radius: radius)
        let ring = Self.ring(sheet, columns: Grid.sheet.columns, rows: Grid.sheet.rows)
        let strip = Self.strip(ring)
        func buffer(_ vertices: [Vertex]) -> MTLBuffer? {
            device.makeBuffer(bytes: vertices, length: vertices.count * MemoryLayout<Vertex>.stride, options: .storageModeShared)
        }
        guard let sheetBuffer = buffer(sheet), let shadowBuffer = buffer(shadow), let edgeBuffer = buffer(strip) else { return nil }
        self.size = size
        self.sheet = sheetBuffer
        self.shadow = shadowBuffer
        edge = edgeBuffer
        edgeCount = strip.count
        outline = stride(from: 0, to: ring.count, by: 8).map { SIMD2(Double(ring[$0].x), Double(ring[$0].y)) } + [SIMD2(0, 0)]
    }

    /// How far macOS's continuous corner runs along each side, for a radius of 1.
    private static let reach: Float = 1.52866498

    /// macOS's continuous corner for a radius of 1, from the top edge to the side: how far in from
    /// the side, and how far down from the top. `RoundedRectangle(style: .continuous)` draws the same curves.
    private static let corner: [SIMD2<Float>] = {
        let a = reach, b: Float = 1.08849296, c: Float = 0.86840694, d: Float = 0.63149379
        let e: Float = 0.07491139, f: Float = 0.37282383, g: Float = 0.16905956
        let curves: [(steps: Int, SIMD2<Float>, SIMD2<Float>, SIMD2<Float>, SIMD2<Float>)] = [
            (5, SIMD2(a, 0), SIMD2(b, 0), SIMD2(c, 0), SIMD2(d, e)),
            (9, SIMD2(d, e), SIMD2(f, g), SIMD2(g, f), SIMD2(e, d)),
            (5, SIMD2(e, d), SIMD2(0, c), SIMD2(0, b), SIMD2(0, a)),
        ]
        return [SIMD2(a, 0)] + curves.flatMap { steps, p, q, r, s in
            (1...steps).map { step -> SIMD2<Float> in
                let t = Float(step) / Float(steps), u = 1 - t
                let ends = p * (u * u * u) + s * (t * t * t)
                return ends + q * (3 * u * u * t) + r * (3 * u * t * t)
            }
        }
    }()

    private static func points(_ grid: Grid, width: Float, height: Float, radius: Float) -> [Vertex] {
        let corners = grid.cornerPoints.map { corner[$0] * radius }
        let depth = reach * radius
        var rows = corners.map { (y: $0.y, inset: $0.x) }
        for row in 1..<grid.middleRows { rows.append((depth + (height - 2 * depth) * Float(row) / Float(grid.middleRows), 0)) }
        rows += corners.reversed().map { (height - $0.y, $0.x) }
        var points: [Vertex] = []
        points.reserveCapacity(rows.count * (grid.columns + 1))
        for row in rows {
            for column in 0...grid.columns {
                let x = row.inset + (width - 2 * row.inset) * Float(column) / Float(grid.columns)
                points.append(Vertex(x: x - width / 2, y: row.y - height / 2))
            }
        }
        return points
    }

    /// The outline, clockwise from the top left and closed.
    private static func ring(_ points: [Vertex], columns: Int, rows: Int) -> [Vertex] {
        func at(_ row: Int, _ column: Int) -> Vertex { points[row * (columns + 1) + column] }
        return (0...columns).map { at(0, $0) } + (1..<rows).map { at($0, columns) }
            + (0..<columns).reversed().map { at(rows - 1, $0) } + (0..<rows - 1).reversed().map { at($0, 0) }
    }

    private static func strip(_ ring: [Vertex]) -> [Vertex] {
        let count = ring.count - 1
        return ring.indices.flatMap { index -> [Vertex] in
            let before = ring[(index + count - 1) % count], after = ring[(index + 1) % count]
            let x = after.x - before.x, y = after.y - before.y
            let length = max((x * x + y * y).squareRoot(), .leastNormalMagnitude)
            return [Float(0), 1].map { back in
                Vertex(x: ring[index].x, y: ring[index].y, outX: y / length, outY: -x / length, back: back)
            }
        }
    }
}
