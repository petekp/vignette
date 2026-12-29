import AppKit
import Combine
import SwiftUI

/// What darkens Vignette's glass so the words on it are easy to read over any page: a fill of one
/// near-black over the glass and under the words, as strong as `ui.glassDark`. A bright page comes
/// down towards that near-black, and a dark page hardly changes. Light appearance has none, since the
/// words there are dark.
enum GlassShade {
    static let white: CGFloat = 0.1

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
        let fill = CGColor(gray: GlassShade.white, alpha: GlassShade.opacity(strength, dark: dark))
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
    static func shade(popoverOf content: NSView) {
        guard let window = content.window, let root = window.contentView, let frame = root.superview,
              !frame.subviews.contains(where: { $0 is GlassShadeView }) else { return }
        let shade = GlassShadeView()
        shade.frame = frame.bounds
        shade.autoresizingMask = [.width, .height]
        frame.addSubview(shade, positioned: .below, relativeTo: root)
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
