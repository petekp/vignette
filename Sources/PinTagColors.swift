import AppKit

/// A posted comment's tag, from the person's accent colour: its letters at rest and fully lit, and the glow
/// behind them. The two are mixed in linear light, where halfway between them looks halfway.
struct TagColors {
    private typealias Linear = SIMD3<Double>
    private let rest: Linear
    private let lit: Linear
    private let glow: Linear
    private let restGlow: Double
    private let litGlow: Double

    /// `tag` is `CommentWords.tagColor` and `accent` the plain accent colour, both as they are in the view's appearance.
    init(tag: NSColor, accent: NSColor, isDark: Bool) {
        if isDark {
            rest = Self.linear(tag, towardSecondary: 6, saturation: 0.857)
            lit = Self.linear(tag, towardSecondary: 8, saturation: 0.2875, dimness: 0.3)
            glow = Self.linear(accent, towardSecondary: 4.5, saturation: 0.88)
            (restGlow, litGlow) = (0.38, 0.5)
        } else {
            // Darker than the plain tag by what its glow takes from the contrast around it.
            rest = Self.linear(tag, brightness: 0.94)
            lit = Self.linear(accent, towardSecondary: -9.4, brightness: 0.77)
            glow = Self.linear(accent, towardSecondary: 3, saturation: 0.816)
            (restGlow, litGlow) = (0.26, 0.24)
        }
    }

    func letters(at level: Double) -> CGColor { Self.color(rest + (lit - rest) * level, alpha: 1) }

    func glow(at level: Double, strength: Double) -> CGColor {
        Self.color(glow, alpha: min(max((restGlow + litGlow * level) * strength, 0), 1))
    }

    /// `color` with its hue turned by `degrees` toward the nearest of yellow, cyan and magenta, which look
    /// brighter than the hues between them, or away from it. `dimness` is the share kept of what its brightness lacks.
    private static func linear(_ color: NSColor, towardSecondary degrees: Double = 0, saturation: Double = 1,
                               brightness: Double = 1, dimness: Double = 1) -> Linear {
        guard let color = color.usingColorSpace(.sRGB) else { return Linear() }
        let hue = Double(color.hueComponent) * 360
        let secondary = [-60, 60, 180, 300, 420].min { abs($0 - hue) < abs($1 - hue) } ?? hue
        let room = degrees < 0 ? 60 - abs(secondary - hue) : abs(secondary - hue)
        let turned = hue + (secondary < hue ? -1 : 1) * (degrees < 0 ? -min(-degrees, room) : min(degrees, room))
        let bright = (1 - (1 - Double(color.brightnessComponent)) * dimness) * brightness
        let made = NSColor(colorSpace: .sRGB, hue: CGFloat((turned + 360).truncatingRemainder(dividingBy: 360) / 360),
                           saturation: color.saturationComponent * CGFloat(saturation), brightness: CGFloat(bright), alpha: 1)
        return Linear(decoded(made.redComponent), decoded(made.greenComponent), decoded(made.blueComponent))
    }

    private static func color(_ linear: Linear, alpha: Double) -> CGColor {
        CGColor(srgbRed: encoded(linear.x), green: encoded(linear.y), blue: encoded(linear.z), alpha: CGFloat(alpha))
    }

    private static func decoded(_ value: CGFloat) -> Double {
        let value = Double(value)
        return value <= 0.04045 ? value / 12.92 : pow((value + 0.055) / 1.055, 2.4)
    }

    private static func encoded(_ value: Double) -> CGFloat {
        let value = min(max(value, 0), 1)
        return CGFloat(value <= 0.0031308 ? value * 12.92 : 1.055 * pow(value, 1 / 2.4) - 0.055)
    }
}
