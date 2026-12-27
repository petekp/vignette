import CoreGraphics

/// Which of live ink's two colours stands out from what is behind it: the one with the higher
/// contrast ratio (WCAG 2) against the content's luminance.
struct InkContrast: Equatable {
    /// The relative luminance of the ice and of the deep blue, 0 to 1.
    let ice: Double
    let deep: Double

    init(ice: CGColor, deep: CGColor) {
        self.ice = Self.luminance(of: ice)
        self.deep = Self.luminance(of: deep)
    }

    init(_ ui: UITweaks) {
        self.init(ice: SRGB(hex: ui.inkGelLight)?.cgColor ?? InkGel.defaultIce, deep: SRGB(hex: ui.inkGelDeep)?.cgColor ?? InkGel.defaultDeep)
    }

    /// Whether the deep blue stands out more than the ice from a cell of the backdrop, whose value is
    /// its brightness as the maps keep it: sRGB encoded, 0 to 1.
    func deepWins(behind cell: CGFloat) -> Bool {
        let behind = Self.linear(Double(cell))
        return Self.ratio(deep, behind) > Self.ratio(ice, behind)
    }

    /// What gel lies on, which its edge answers: 0 dark content, 0.5 white content and 1 content between, from its brightness
    /// as the maps keep it. With `was`, what it was judged to lie on before, that holds within `margin`, as a share of
    /// contrast ratio.
    static func ground(behind cell: CGFloat, was: CGFloat? = nil, margin: Double = 0) -> CGFloat {
        let behind = linear(Double(cell)) + 0.05
        // Black is always dark content and white always white content, however wide the margin.
        func isPast(_ limit: Double, held: Bool) -> Bool {
            behind > min(max((limit + 0.05) * (held ? 1 / (1 + margin) : was == nil ? 1 : 1 + margin), 0.055), 1)
        }
        if !isPast(darkest, held: was.map { $0 > 0 } ?? false) { return 0 }
        return isPast(whitest, held: was == 0.5) ? 0.5 : 1
    }

    /// How light what a `ground` stands for is, from 0 for dark content to 1 for white content and content between.
    static func lightness(of ground: CGFloat) -> CGFloat { min(max(ground * 2, 0), 1) }

    /// The same for a line that crosses `dark` of one, `between` of the next and `white` of the last. Its edge is dark once a
    /// real part of it is not over dark content, and full where a real part is over content between.
    static func ground(dark: CGFloat, between: CGFloat, white: CGFloat) -> CGFloat {
        let all = dark + between + white
        guard all > 0 else { return 0 }
        func smoothstep(_ a: CGFloat, _ b: CGFloat, _ x: CGFloat) -> CGFloat {
            let t = min(max((x - a) / (b - a), 0), 1)
            return t * t * (3 - 2 * t)
        }
        return (1 - smoothstep(0.5, 0.95, dark / all)) * (0.5 + 0.5 * smoothstep(0.05, 0.3, between / all))
    }

    /// The most luminance content that counts as dark has, and the least of content that counts as white.
    private static let darkest = 0.1, whitest = 0.6

    /// The contrast ratio of `colour` against content of brightness `cell`.
    static func ratio(of colour: CGColor, behind cell: CGFloat) -> CGFloat { CGFloat(ratio(luminance(of: colour), linear(Double(cell)))) }

    /// The WCAG 2 contrast ratio between two relative luminances.
    static func ratio(_ a: Double, _ b: Double) -> Double { (max(a, b) + 0.05) / (min(a, b) + 0.05) }

    /// An sRGB-encoded value, 0 to 1, as linear light.
    static func linear(_ c: Double) -> Double { c <= 0.04045 ? c / 12.92 : pow((c + 0.055) / 1.055, 2.4) }

    private static func luminance(of colour: CGColor) -> Double {
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let c = colour.converted(to: space, intent: .defaultIntent, options: nil)?.components, c.count >= 3 else { return 0 }
        return 0.2126 * linear(Double(c[0])) + 0.7152 * linear(Double(c[1])) + 0.0722 * linear(Double(c[2]))
    }
}
