import Foundation
import simd

/// How the glass of comments' markers and outlines is lit, as the shader reads it: `GlassLook` in InkGlass.h has the same
/// values in the same order.
struct GlassLook {
    /// How much light it gives off.
    var light: Float
    /// Px a point of a marker's own size, which is less than the screen's on a stage drawn small (`GelStage`).
    var point: Float
    /// How far past an edge the light of one that lies on the page goes, in points.
    var reach = Float(Self.reach)
    /// Above 0 to draw the light alone, to lie over a marker whose own light is out.
    var onlyLight: Float = 0
    /// How soft and how dark its shadow is, each 1 as it ships.
    var softness: Float
    var strength: Float

    private static let reach: CGFloat = 17

    /// How far past its edge the light and the shadow of a marker `height` high go (`PinHeight`), in points, or `share` of the way
    /// its light goes.
    static func reach(at height: CGFloat, softness: CGFloat, share: CGFloat = 1) -> CGFloat {
        max(share * reach * (1 + 0.05 * height), 0.874 * height + 1.6 * softness * (0.45 + 0.5 * height))
    }
}

/// The thinking light that goes round the marker on a card while it moves, as the shader reads it: `GlassTide` in InkGlass.h has
/// the same values in the same order.
struct GlassTide {
    var look: GlassLook
    var middle: SIMD2<Float>
    /// How much light each of its two drawings gives off, the faint and the strong.
    var glows: SIMD2<Float>
    /// How far from the middle, across or down, it shows, px.
    var extent: Float
    /// How bright it is, 0 to 1.
    var shines: Float
    /// How many places round the rim its shares are for.
    var places: Float
}

/// Where what the glass bends is, as the shader reads it: `GlassBackdrop` in InkGlass.h has the same values in the same order.
struct GlassBackdrop {
    /// What takes a layer's px to a place on the picture, 0 to 1 across: times xy, plus zw. The same for the marks over it.
    var picture = SIMD4<Float>.zero, marks = SIMD4<Float>.zero
    /// How far the glass has gone from clear to bending, 0 to 1, and how much it bends, 1 as it ships.
    var share: Float = 0, bend: Float = 0
    /// How many times a layer's px is halved to be one of the picture's, and one of the marks'.
    var pictureFiner: Float = 0, marksFiner: Float = 0
}

/// The colours of the glass of one tint, as the shader reads them: `GlassPaint` in InkGlass.h has the same values in the same
/// order and says what each is. They are worked out here, once a tint, since the shader would do it at every pixel.
struct GlassPaint {
    let flat, base, emit, pale, through, shadow, contact, thrown: SIMD4<Float>

    init(_ tint: PinGel.Tint) {
        func colour(_ c: SRGB) -> SIMD3<Float> { SIMD3(Float(c.red), Float(c.green), Float(c.blue)) }
        let share = GelLook.deepShare, c = tint.color, ground = Float(min(max(tint.ground, 0), 1))
        let hue = colour(c), deep = colour(tint.deep ?? SRGB(red: c.red * share, green: c.green * share, blue: c.blue * share))
        let lightPage = min(ground * 2, 1), between = max(ground * 2 - 1, 0), grey: Float = tint.isResolved ? 1 : 0
        let own = simd_mix(hue, deep, SIMD3(repeating: lightPage * Float(tint.turns))), inLight = Self.decoded(own)

        let top = inLight.max() + 0.035, pure = (inLight + 0.05 * top + 0.002) / (1.05 * top + 0.002)
        let black = 1 - simd_smoothstep(0, 0.2, top)
        // A black marker gives off white light, since nothing gives off black.
        let gives = simd_mix(Self.decoded(hue), SIMD3(0.60, 0.66, 0.74), SIMD3(repeating: black))
        var passes = simd_mix(pure * (0.62 - 0.30 * black), SIMD3(0.12, 0.12, 0.128), SIMD3(repeating: grey))
        // A pale colour's glass goes deeper, so the white number and logos stand out.
        passes *= min(1, 0.125 / simd_dot(passes, SIMD3(0.2126, 0.7152, 0.0722)))
        let dim = inLight * pure * 0.12 * lightPage

        flat = SIMD4(own, lightPage)
        base = SIMD4(inLight, 1 - 0.08 * between * (1 - grey))
        emit = SIMD4(gives, 0)
        pale = SIMD4(Self.whiter(gives, 0.62 - 0.32 * lightPage), 0)
        through = SIMD4(Self.each(passes, log2), 0)
        shadow = SIMD4(Self.encoded(dim), 0)
        contact = SIMD4(Self.encoded(dim * 0.4), 0)
        thrown = SIMD4(Self.encoded(Self.whiter(gives, 0.12)), 0.55 + 0.45 * lightPage)
    }

    private static func each(_ c: SIMD3<Float>, _ change: (Float) -> Float) -> SIMD3<Float> { SIMD3(change(c.x), change(c.y), change(c.z)) }
    /// The shader's functions of the same names.
    private static func encoded(_ c: SIMD3<Float>) -> SIMD3<Float> { each(c) { pow(min(max($0, 0), 1), 1 / 2.2) } }
    private static func decoded(_ c: SIMD3<Float>) -> SIMD3<Float> { each(c) { pow(max($0, 0), 2.2) } }
    private static func whiter(_ c: SIMD3<Float>, _ w: Float) -> SIMD3<Float> { simd_mix(c, SIMD3(repeating: 1), SIMD3(w * w, pow(w, 0.84), w)) }
}
