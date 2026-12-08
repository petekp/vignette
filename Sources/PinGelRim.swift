import AppKit

/// A rim of gel round a pin's hover card, in the pin's colour, or `deep` in light mode when it has one:
/// a rod `ui.pinGelRim` wide along the inside of the card's edge, its corners `radius` round but the
/// one `sharp` names.
@MainActor
final class PinGelRim: NSView {
    private let gel = PinGel(scale: 2)
    private var wearing: (color: SRGB, deep: SRGB?, radius: CGFloat, sharp: PinGel.Corner?)?

    override var isFlipped: Bool { true }

    init() {
        super.init(frame: .zero)
        wantsLayer = true
        autoresizingMask = [.width, .height]
        gel.host = self
        layer?.addSublayer(gel)
        setAccessibilityElement(false)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func hitTest(_ point: NSPoint) -> NSView? { nil }

    func wear(_ color: SRGB, deep: SRGB?, radius: CGFloat, sharp: PinGel.Corner?) {
        guard wearing.map({ $0.color != color || $0.deep != deep || $0.radius != radius || $0.sharp != sharp }) ?? true else { return }
        wearing = (color, deep, radius, sharp)
        place()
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
