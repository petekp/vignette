import CoreGraphics
import Foundation
import simd

extension InkDemoSky {
    /// The whale's cells in one pose: `lit` the ones drawn, `solid` every cell inside it, which hides
    /// the sky's stars behind it.
    struct WhaleCells {
        var lit: [UInt8]
        let solid: [UInt8]
    }

    enum Eye { case open(look: (Int, Int)), shut }

    /// A star on the whale's body, as `s` along the spine and `v` from belly to back.
    struct BodyStar: Sendable {
        let s: Double
        let v: Double
        let shape: StarShape
    }

    /// Stars of three sizes, all on the grid: one cell, a cross of five, and a cross of nine.
    enum StarShape: Sendable {
        case dot, small, large

        var cells: [(Int, Int)] {
            switch self {
            case .dot: [(0, 0)]
            case .small: [(0, 0), (1, 0), (-1, 0), (0, 1), (0, -1)]
            case .large: [(0, 0), (1, 0), (-1, 0), (0, 1), (0, -1), (2, 0), (-2, 0), (0, 2), (0, -2)]
            }
        }
    }

    /// The stars that make the whale's body: on a jittered lattice in body coordinates, clear of the
    /// throat's grooves, more of them small than large.
    static func makeBodyStars() -> [BodyStar] {
        var stars: [BodyStar] = []
        var n = 0.0
        for s in stride(from: 0.1, through: 0.93, by: 0.032) {
            for v in stride(from: -0.72, through: 0.74, by: 0.3) {
                n += 1
                let js = s + (InkDemoGlyphs.hash(n * 2.71) - 0.5) * 0.024, jv = v + (InkDemoGlyphs.hash(n * 4.13) - 0.5) * 0.2
                guard InkDemoGlyphs.hash(n * 9.31) < 0.62, !(jv < -0.3 && js < 0.46), !(js < 0.24 && abs(jv + 0.18) < 0.45) else { continue }
                let size = InkDemoGlyphs.hash(n * 6.07)
                stars.append(BodyStar(s: js, v: jv, shape: size < 0.58 ? .dot : size < 0.92 ? .small : .large))
            }
        }
        return stars + [(0.58, 0.5), (0.72, 0.12), (0.84, 0.3)].map { BodyStar(s: $0.0, v: $0.1, shape: .large) }
    }

    /// The whale with its flukes at `size` of their full size, from the tables for the small tail and
    /// the full one.
    func whaleCells(flukes size: Double) -> WhaleCells {
        if size == InkDemoWhale.smallTail { return filledIn }
        if size == 1 { return fullTail }
        return whaleCells(whale.pose(flukes: size))
    }

    func whaleCells(_ pose: InkDemoWhale.Pose) -> WhaleCells {
        let masks = rasterize([[pose.body, pose.flukes], [pose.nearFin], [pose.farFin]])
        let body = masks[0], near = masks[1], far = masks[2]
        var lit = [UInt8](repeating: 0, count: width * height)
        var solid = [UInt8](repeating: 0, count: width * height)
        func inside(_ q: Int) -> Bool { body[q] != 0 || near[q] != 0 || far[q] != 0 }
        func outside(_ i: Int, _ j: Int) -> Bool { i < 0 || j < 0 || i >= width || j >= height }
        var edge = [UInt8](repeating: 0, count: width * height)
        var interior: [Int] = []
        for j in 0..<height {
            for i in 0..<width {
                let q = j * width + i
                guard inside(q) else { continue }
                solid[q] = 1
                let neighbours = [(i - 1, j), (i + 1, j), (i, j - 1), (i, j + 1)].map { outside($0.0, $0.1) ? -1 : $0.1 * width + $0.0 }
                var isEdge = neighbours.contains { $0 < 0 || !inside($0) }
                if !isEdge, body[q] != 0, near[q] == 0 { isEdge = neighbours.contains { body[$0] == 0 && near[$0] == 0 } }
                if !isEdge, near[q] != 0 { isEdge = neighbours.contains { near[$0] == 0 } }
                if isEdge {
                    lit[q] = 1
                    edge[q] = 1
                } else if near[q] != 0 {
                    // The near flipper in MacPaint's diagonal pattern, the far one in a fine dot pattern.
                    if (i + j) % 4 == 0 { lit[q] = 1 }
                } else if body[q] == 0 {
                    if i % 3 == 0 && j % 3 == 0 { lit[q] = 1 }
                } else {
                    interior.append(q)
                }
            }
        }
        func plot(_ i: Int, _ j: Int, _ value: UInt8 = 1) { if !outside(i, j) { lit[j * width + i] = value } }
        func inBody(_ i: Int, _ j: Int) -> Bool { !outside(i, j) && body[j * width + i] != 0 && near[j * width + i] == 0 }
        /// No outline cell within two cells, so a star never touches the outline.
        func clear(_ i: Int, _ j: Int) -> Bool {
            guard inBody(i, j) else { return false }
            for b in -2...2 { for a in -2...2 where !outside(i + a, j + b) && edge[(j + b) * width + i + a] != 0 { return false } }
            return true
        }
        // The tail stock, where the body narrows into the flukes, is a fine dither.
        for q in interior where alongSpine(q) > 0.985 && InkDemoGlyphs.dither(q % width, q / width) < 0.13 { lit[q] = 1 }
        for star in bodyStars {
            let (x, y) = cellIndex(whale.at(star.s, star.v))
            let cells = star.shape.cells
            guard cells.allSatisfy({ clear(x + $0.0, y + $0.1) }) else { continue }
            for (a, b) in cells { plot(x + a, y + b) }
        }
        func polyline(_ points: [DeskPoint]) {
            for k in 1..<points.count {
                let a = cell(points[k - 1]), b = cell(points[k])
                InkDemoGlyphs.line(a.x, a.y, b.x, b.y) { if inBody($0, $1) { plot($0, $1) } }
            }
        }
        // Throat grooves, the mouth, the knobs on the head and the bumps on the flipper's leading edge, placed by hand.
        for (g, v) in [-0.52, -0.7, -0.88].enumerated() {
            polyline(stride(from: 0.04 + Double(g) * 0.015, through: 0.26 - Double(g) * 0.03, by: 0.01).map { whale.at($0, v) })
        }
        polyline(pose.mouth)
        for (s, v) in [(0.022, 0.6), (0.05, 0.62), (0.078, 0.6), (0.04, 0.25), (0.07, 0.3)] {
            let (x, y) = cellIndex(whale.at(s, v))
            if inBody(x, y) { plot(x, y) }
        }
        let lead = pose.nearLead
        for k in stride(from: 3, to: lead.count - 4, by: 5) {
            let a = cell(lead[k]), c0 = cell(lead[k - 1]), c1 = cell(lead[k + 1])
            let tx = c1.x - c0.x, ty = c1.y - c0.y, l = max(hypot(tx, ty), 1e-9)
            plot(Int((a.x + ty / l * 1.1).rounded()), Int((a.y - tx / l * 1.1).rounded()))
        }
        return WhaleCells(lit: lit, solid: solid)
    }

    /// The eye, white with a black pupil that looks where it is told; shut, it is one line.
    func drawEye(_ cells: inout [UInt8], _ eye: Eye) {
        let (ex, ey) = cellIndex(eyeAtRest), w = width, h = height
        func plot(_ i: Int, _ j: Int, _ value: UInt8 = 1) { if i >= 0, j >= 0, i < w, j < h { cells[j * w + i] = value } }
        for b in -4...5 { for a in -4...5 where abs(Double(a) - 0.5) + abs(Double(b) - 0.5) < 7.5 { plot(ex + a, ey + b, 0) } }
        switch eye {
        case .shut:
            for a in -2...3 { plot(ex + a, ey + 1) }
        case .open(let look):
            for b in -2...3 { for a in -2...3 where abs(Double(a) - 0.5) + abs(Double(b) - 0.5) < 4.5 { plot(ex + a, ey + b) } }
            for b in 0...1 { for a in 0...1 { plot(ex + a + look.0, ey + b + look.1, 0) } }
        }
    }

    /// How far along the spine the cell `q` is, from the snout.
    private func alongSpine(_ q: Int) -> Double {
        let p = desk(q % width, q / width)
        var best = 0, distance = Double.infinity
        for (k, point) in whale.spine.enumerated() {
            let d = simd_distance_squared(point, p)
            if d < distance { distance = d; best = k }
        }
        return whale.along[best]
    }

    /// Each list of polygons filled as whole cells: a cell is in when the fill covers most of it.
    func rasterize(_ layers: [[[DeskPoint]]]) -> [[UInt8]] {
        guard let context = CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                      space: CGColorSpaceCreateDeviceGray(), bitmapInfo: CGImageAlphaInfo.none.rawValue) else {
            return layers.map { _ in [UInt8](repeating: 0, count: width * height) }
        }
        context.translateBy(x: 0, y: CGFloat(height))
        context.scaleBy(x: 1, y: -1)
        let s = Self.pointsToDevice / Double(Self.cell)
        context.concatenate(CGAffineTransform(a: s, b: 0, c: 0, d: s, tx: -Double(origin.x) / Double(Self.cell), ty: -Double(origin.y) / Double(Self.cell)))
        return layers.map { polygons in
            context.saveGState()
            context.setFillColor(gray: 0, alpha: 1)
            context.fill(CGRect(x: -10_000, y: -10_000, width: 20_000, height: 20_000))
            context.restoreGState()
            context.setFillColor(gray: 1, alpha: 1)
            for polygon in polygons {
                guard let first = polygon.first else { continue }
                context.move(to: CGPoint(x: first.x, y: first.y))
                for point in polygon.dropFirst() { context.addLine(to: CGPoint(x: point.x, y: point.y)) }
                context.closePath()
            }
            context.fillPath()
            guard let data = context.data else { return [UInt8](repeating: 0, count: width * height) }
            let row = context.bytesPerRow, bytes = data.bindMemory(to: UInt8.self, capacity: row * height)
            return (0..<(width * height)).map { bytes[($0 / width) * row + $0 % width] > 127 ? 1 : 0 }
        }
    }
}
