import simd

/// Where a card's sheet is and how it is bent, in points from the card's own centre: x right, y down,
/// z toward the viewer.
struct SheetPose: Equatable {
    /// The sheet's centre, and in `w` how far the sheet has turned over there, in radians.
    var place = SIMD4<Double>(repeating: 0)
    /// The sheet's curvature before the curl, in it and past it.
    var curl = SIMD3<Double>(repeating: 0)
    /// The turn the air gives the whole sheet about x, y and z.
    var tilt = SIMD3<Double>(repeating: 0)

    static func + (a: SheetPose, b: SheetPose) -> SheetPose {
        SheetPose(place: a.place + b.place, curl: a.curl + b.curl, tilt: a.tilt + b.tilt)
    }
    static func - (a: SheetPose, b: SheetPose) -> SheetPose { a + b * -1 }
    static func * (a: SheetPose, b: Double) -> SheetPose {
        SheetPose(place: a.place * b, curl: a.curl * b, tilt: a.tilt * b)
    }
}

/// A sheet's pose with the line it bends about. `Peel.metal` bends the mesh with the same functions;
/// a change here goes there too.
struct SheetShape {
    /// The way the sheet peels, from its stuck side to its lifted side.
    let line: SIMD2<Double>
    /// Where along `line` the curl starts, and where it hands over to the free flap.
    let curlStart: Double
    let curlEnd: Double
    private(set) var pose: SheetPose
    /// The bend at the sheet's centre: how far along `line`, how high, and the angle there.
    let middle: SIMD3<Double>

    /// A sheet in the air, bent as `line`, `curlStart` and `curlEnd` say.
    init(line: SIMD2<Double>, curlStart: Double, curlEnd: Double, pose: SheetPose) {
        self.line = line
        self.curlStart = curlStart
        self.curlEnd = curlEnd
        self.pose = pose
        middle = Self.bend(0, curl: pose.curl, from: curlStart, to: curlEnd)
    }

    /// A sheet still stuck before `curlStart`: its centre and its turn follow from the bend.
    init(stuckAlong line: SIMD2<Double>, curlStart: Double, curlEnd: Double, curl: SIMD3<Double>) {
        self.init(line: line, curlStart: curlStart, curlEnd: curlEnd, pose: SheetPose(curl: curl))
        let along = line * (curlStart + middle.x)
        pose.place = SIMD4(along.x, along.y, middle.y, middle.z)
    }

    private static func arc(_ length: Double, from angle: Double, curvature: Double) -> SIMD3<Double> {
        let half = 0.5 * curvature * length
        let chord = length * (abs(half) < 1e-3 ? 1 - half * half / 6 : sin(half) / half)
        return SIMD3(chord * cos(angle + half), chord * sin(angle + half), angle + 2 * half)
    }

    private static func bend(_ along: Double, curl: SIMD3<Double>, from: Double, to: Double) -> SIMD3<Double> {
        if along <= from { return arc(along - from, from: 0, curvature: curl.x) }
        let bent = arc(min(along, to) - from, from: 0, curvature: curl.y)
        guard along > to else { return bent }
        let flap = arc(along - to, from: bent.z, curvature: curl.z)
        return SIMD3(bent.x + flap.x, bent.y + flap.y, flap.z)
    }

    /// The turn of the whole sheet about its centre: what the bend does not already turn the centre by, then the tilt.
    var turn: simd_double3x3 {
        let angle = pose.place.w - middle.z, c = cos(angle), s = sin(angle)
        let across = SIMD3(-line.y, line.x, 0), along = SIMD3(line.x, line.y, 0), up = SIMD3<Double>(0, 0, 1)
        func outer(_ a: SIMD3<Double>, _ b: SIMD3<Double>) -> simd_double3x3 { simd_double3x3(a * b.x, a * b.y, a * b.z) }
        let axis = outer(across, across)
        let roll = c * (matrix_identity_double3x3 - axis) + axis + s * (outer(up, along) - outer(along, up))
        let cx = cos(pose.tilt.x), sx = sin(pose.tilt.x), cy = cos(pose.tilt.y), sy = sin(pose.tilt.y)
        let cz = cos(pose.tilt.z), sz = sin(pose.tilt.z)
        let aboutX = simd_double3x3(SIMD3(1, 0, 0), SIMD3(0, cx, sx), SIMD3(0, -sx, cx))
        let aboutY = simd_double3x3(SIMD3(cy, 0, -sy), SIMD3(0, 1, 0), SIMD3(sy, 0, cy))
        let aboutZ = simd_double3x3(SIMD3(cz, sz, 0), SIMD3(-sz, cz, 0), SIMD3(0, 0, 1))
        return aboutZ * aboutY * aboutX * roll
    }

    /// Where `points` of the flat card are on the sheet.
    func place(_ points: [SIMD2<Double>]) -> [SIMD3<Double>] {
        let turn = turn, centre = SIMD3(pose.place.x, pose.place.y, pose.place.z)
        return points.map { point in
            let across = -point.x * line.y + point.y * line.x
            let bent = Self.bend(point.x * line.x + point.y * line.y, curl: pose.curl, from: curlStart, to: curlEnd)
            let along = bent.x - middle.x
            return centre + turn * SIMD3(line.x * along - line.y * across, line.y * along + line.x * across, bent.y - middle.y)
        }
    }
}
