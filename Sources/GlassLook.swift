import CoreGraphics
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

    /// How far past its edge the light and the shadow of a marker `height` high go (`PinHeight`), in points.
    static func reach(at height: CGFloat, softness: CGFloat) -> CGFloat {
        max(reach * (1 + 0.05 * height), 0.874 * height + 1.6 * softness * (0.45 + 0.5 * height))
    }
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
