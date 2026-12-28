import CoreGraphics

/// How the glass of comments' markers and outlines is lit, as the shader reads it: `GlassLook` in InkGlass.h has the same
/// values in the same order.
struct GlassLook {
    /// How much light it gives off.
    var light: Float = 1
    /// Px a point of a marker's own size, which is less than the screen's on a stage drawn small (`GelStage`).
    var point: Float
    /// How far past an edge its light goes, in points.
    var reach = Float(Self.reach)
    /// Above 0 to draw the light alone, to lie over a marker whose own light is out.
    var onlyLight: Float = 0

    static let reach: CGFloat = 17
}
