import AppKit
import Combine
import SwiftUI

/// What darkens Vignette's glass so the words on it are easy to read over any page: a fill of one
/// near-black over the glass and under the words, as strong as `ui.glassDark`. A bright page comes
/// down towards that near-black, and a dark page hardly changes. Light appearance has none, since the
/// words there are dark, but for a live comment without the keys, its reply and the menu bar intro (`lightCover`).
enum GlassShade {
    static let white: CGFloat = 0.1
    /// How much of the glass a near-white covers in light appearance, on a live comment while it lacks the keys, and on
    /// a reply and the menu bar intro, which never have them: macOS draws the glass of a window without the keys dark
    /// grey over a dark page.
    static let lightCover: CGFloat = 0.45
    static let lightWhite: CGFloat = 0.96

    static func opacity(_ strength: Double, dark: Bool) -> CGFloat { dark ? strength : 0 }

    /// The opaque colour of `glass` under the fill, for a popover drawn in one colour.
    static func over(_ glass: SRGB, strength: Double, dark: Bool) -> SRGB {
        let share = opacity(strength, dark: dark)
        func shaded(_ part: CGFloat) -> CGFloat { part + (white - part) * share }
        return SRGB(red: shaded(glass.red), green: shaded(glass.green), blue: shaded(glass.blue))
    }
}

/// The fill over an AppKit surface. It keeps up with `ui.glassDark` and the appearance by itself.
final class GlassShadeView: NSView {
    /// What it fills, in its own flipped coordinates. Nil fills its bounds.
    var outline: CGPath? {
        didSet { shape.path = outline }
    }
    private let shape = CAShapeLayer()
    /// How strong a near-white it is in light appearance.
    var lightCover: CGFloat = 0 {
        didSet { needsDisplay = true }
    }
    private var strength = Settings.shared.data.ui.glassDark
    private var watch: AnyCancellable?

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        layer?.addSublayer(shape)
        shape.actions = ["path": NSNull(), "fillColor": NSNull()]
        setAccessibilityElement(false)
        watch = Settings.shared.$data.map(\.ui.glassDark).removeDuplicates().sink { [weak self] strength in
            self?.strength = strength
            self?.needsDisplay = true
        }
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override var isFlipped: Bool { true }
    override var wantsUpdateLayer: Bool { true }

    override func updateLayer() {
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let fill = dark
            ? CGColor(gray: GlassShade.white, alpha: GlassShade.opacity(strength, dark: true))
            : CGColor(gray: GlassShade.lightWhite, alpha: lightCover)
        layer?.backgroundColor = outline == nil ? fill : nil
        shape.fillColor = fill
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        needsDisplay = true
    }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Shades the popover that shows `content`, its arrow and its edge with its body. AppKit draws the
    /// glass in the view round a popover's content, larger than the content by the arrow, and clips that
    /// view to the popover's outline. Call it each time the popover is shown: AppKit may make another window.
    @discardableResult
    static func shade(popoverOf content: NSView) -> GlassShadeView? {
        guard let window = content.window, let root = window.contentView, let frame = root.superview else { return nil }
        if let shade = frame.subviews.lazy.compactMap({ $0 as? GlassShadeView }).first { return shade }
        let shade = GlassShadeView()
        shade.frame = frame.bounds
        shade.autoresizingMask = [.width, .height]
        frame.addSubview(shade, positioned: .below, relativeTo: root)
        return shade
    }
}

/// The fill over a SwiftUI surface of `shape`. A wide panel covers its glass `atLeast` this much
/// whatever `ui.glassDark` is, so it does not take on the colour of the picture behind it, and does so in
/// light appearance too, in a near-white of `light`.
struct GlassShadeFill<S: Shape>: View {
    private let shape: S
    private let floor: Double
    private let light: Double
    @ObservedObject private var settings = Settings.shared
    @Environment(\.colorScheme) private var colorScheme

    init(_ shape: S, atLeast floor: Double = 0, light: Double = 1) {
        self.shape = shape
        self.floor = floor
        self.light = light
    }

    var body: some View {
        let dark = colorScheme == .dark
        let shade = GlassShade.opacity(settings.data.ui.glassDark, dark: dark)
        shape.fill(Color(white: dark ? GlassShade.white : light).opacity(max(floor, shade)))
            .allowsHitTesting(false)
    }
}

/// Shades the system popover that shows this view.
struct PopoverShade: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Finder() }
    func updateNSView(_ view: NSView, context: Context) {}

    private final class Finder: NSView {
        override func viewDidMoveToWindow() {
            super.viewDidMoveToWindow()
            GlassShadeView.shade(popoverOf: self)
        }
    }
}
