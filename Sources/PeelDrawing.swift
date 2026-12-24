import Metal
import QuartzCore
import simd

/// One sheet as a frame draws it. Lengths are points from the top left of the stack's screen, y down.
struct PeelDrawing: @unchecked Sendable {
    var shape: SheetShape
    /// The centre of the card's slot.
    var place: SIMD2<Double>
    var scale: Double
    /// How dark the hover dim on the card's picture is.
    var dim: Double
    var mesh: PeelMesh
    var picture: MTLTexture
    var castsShadow: Bool
    /// The curl can shade the part still stuck.
    var touching: Bool
    /// How much of the sheet is unstuck, up to 1.
    var loose: Double
    /// Where the column fades out over a card partly out of view: its top fade's start and end, and its bottom one's.
    var fade: SIMD4<Double>

    /// The `fade` of a column that shows all of every card.
    static let unfaded = SIMD4<Double>(-2, -1, 1e6, 1e6 + 1)

    /// Where the sheet and its shadow are on the screen.
    func shadowFrame(drop: Double) -> CGRect { Self.shadowFrame(of: shape, mesh: mesh, place: place, scale: scale, drop: drop) }

    static func shadowFrame(of shape: SheetShape, mesh: PeelMesh, place: SIMD2<Double>, scale: Double, drop: Double) -> CGRect {
        var low = SIMD2(repeating: Double.infinity), high = SIMD2(repeating: -Double.infinity)
        for point in shape.place(mesh.outline) {
            let height = max(0, point.z) * scale, soft = 3.6 * (3.9 * scale + 0.17 * height) + 3
            let at = place + SIMD2(point.x, point.y) * scale + SIMD2(0.10 * height, drop * scale + 0.38 * height)
            low = min(low, at - soft)
            high = max(high, at + soft)
        }
        return CGRect(x: low.x, y: low.y, width: high.x - low.x, height: high.y - low.y)
    }
}

/// `PeelUniforms` in Peel.metal, in its order and alignment.
struct PeelUniforms {
    var turn = matrix_identity_float3x3
    var place = SIMD3<Float>(repeating: 0)
    var curl = SIMD3<Float>(repeating: 0)
    var tile = SIMD4<Float>(repeating: 0)
    var slot = SIMD4<Float>(repeating: 0)
    var fade = SIMD4<Float>(repeating: 0)
    var line = SIMD2<Float>(repeating: 0)
    var middle = SIMD2<Float>(repeating: 0)
    var origin = SIMD2<Float>(repeating: 0)
    var viewOrigin = SIMD2<Float>(repeating: 0)
    var view = SIMD2<Float>(repeating: 0)
    var size = SIMD2<Float>(repeating: 0)
    var curlStart: Float = 0
    var curlEnd: Float = 0
    var scale: Float = 1
    var dim: Float = 0
    var shadowSoft: Float = 0
    var shadowDrop: Float = 0
    var shadowWeight: Float = 0
    var spread: Float = 0
    var touching: Float = 0
    var loose: Float = 0
    var texel: Float = 0
    var rim: Float = 0
    var rimWeight: Float = 0
    var backOpacity: Float = 1

    /// `area` is the part of the screen the frame shows.
    init(_ sheet: PeelDrawing, surround: PeelSurround, area: CGRect) {
        let shape = sheet.shape, centre = shape.pose.place, turned = shape.turn
        let reach = sheet.shadowFrame(drop: surround.shadowDrop)
        func single(_ v: SIMD3<Double>) -> SIMD3<Float> { SIMD3<Float>(v) }
        turn = simd_float3x3(single(turned.columns.0), single(turned.columns.1), single(turned.columns.2))
        place = SIMD3(Float(centre.x), Float(centre.y), Float(centre.z))
        curl = single(shape.pose.curl)
        tile = SIMD4(Float(reach.minX), Float(reach.minY), Float(reach.width), Float(reach.height))
        line = SIMD2<Float>(shape.line)
        middle = SIMD2(Float(shape.middle.x), Float(shape.middle.y))
        origin = SIMD2<Float>(sheet.place)
        viewOrigin = SIMD2(Float(area.minX), Float(area.minY))
        view = SIMD2(Float(area.width), Float(area.height))
        size = SIMD2(Float(sheet.mesh.size.width), Float(sheet.mesh.size.height))
        curlStart = Float(shape.curlStart)
        curlEnd = Float(shape.curlEnd)
        scale = Float(sheet.scale)
        dim = Float(sheet.dim)
        shadowSoft = Float(surround.shadowSoft)
        shadowDrop = Float(surround.shadowDrop)
        shadowWeight = Float(surround.shadowWeight)
        rim = Float(surround.rim)
        rimWeight = Float(surround.rimWeight)
        backOpacity = Float(surround.backOpacity)
        spread = Float(max(0.45, 0.032 * max(0, centre.z)))
        touching = sheet.touching ? 1 : 0
        loose = Float(min(max(sheet.loose, 0), 1))
        fade = SIMD4<Float>(sheet.fade)
    }
}

/// What a resting card has round it, which a sheet starts from and lands on: its shadow, and the half
/// of its border that lies outside its edge. And how solid a sheet's back is.
struct PeelSurround: Equatable, Sendable {
    var shadowSoft: Double
    var shadowDrop: Double
    var shadowWeight: Double
    var rim: Double
    var rimWeight: Double
    var backOpacity: Double

    init(_ ui: UITweaks) {
        // The spread of the light that gives SwiftUI's shadow of this radius.
        shadowSoft = ui.cardShadowRadius * 0.9625
        shadowDrop = ui.cardShadowY
        shadowWeight = ui.cardShadowOpacity
        rim = ui.cardBorderWidth / 2
        rimWeight = ui.cardBorderOpacity
        backOpacity = ui.peelBackOpacity
    }
}
