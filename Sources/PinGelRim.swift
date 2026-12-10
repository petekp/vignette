import AppKit

/// A rim of gel round a pin's hover card, in the pin's colour, or `deep` in light mode when it has one:
/// a rod `ui.pinGelRim` wide along the inside of the card's edge, its corners `radius` round but the
/// one `sharp` names.
@MainActor
final class PinGelRim: NSView {
    private let gel = PinGel(scale: 2, name: "hover card rim", bordered: false)
    private var wearing: (color: SRGB, deep: SRGB?, radius: CGFloat, sharp: PinGel.Corner?)?

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        gel.host = self
        layer?.addSublayer(gel)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    /// Draws the rim over `frame`, in the superview's coordinates, once for a change of look and frame together.
    func wear(_ color: SRGB, deep: SRGB?, radius: CGFloat, sharp: PinGel.Corner?, frame: CGRect) {
        let changed = wearing.map({ $0.color != color || $0.deep != deep || $0.radius != radius || $0.sharp != sharp }) ?? true
        wearing = (color, deep, radius, sharp)
        let resized = frame.size != self.frame.size
        self.frame = frame
        if changed, !resized { place() }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        place()
    }

    override func viewDidChangeBackingProperties() {
        super.viewDidChangeBackingProperties()
        gel.setScale(window?.backingScaleFactor ?? 2)
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        place()
    }

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window { gel.setScale(window.backingScaleFactor) }
        place()
    }

    private func place() {
        guard let wearing, bounds.width > 0, bounds.height > 0 else { return }
        let width = Settings.shared.data.ui.pinGelRim
        let dark = effectiveAppearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
        let tint = PinGel.Tint(color: wearing.color, deepness: dark ? 0 : 1, deep: wearing.deep)
        let rect = bounds.insetBy(dx: width / 2, dy: width / 2)
        gel.show([PinGel.Shape(rect: rect, radius: max(wearing.radius - width / 2, 0), sharp: wearing.sharp, rod: width, tint: tint)], drifting: false, moving: true)
    }
}
