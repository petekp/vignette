import AppKit

/// A pin's teardrop body in gel, as the editor draws it, over the whole of this view: a box with every corner
/// `radius` round but the one `sharp` names, domed `dome` pt and tinted `tint`. A hover card starts as its
/// pin's teardrop and stretches this body with it as it grows.
@MainActor
final class PinGelBody: NSView {
    private let gel = PinGel(scale: 2, name: "hover card body")
    private var wearing: (tint: PinGel.Tint, dome: CGFloat, radius: CGFloat, sharp: PinGel.Corner?)?
    private let cut = CAShapeLayer()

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

    override var isHidden: Bool {
        didSet { if !isHidden, oldValue { place() } }
    }

    /// Cuts the body to `outline`, in this view's coordinates, or shows all of it for nil.
    func cut(to outline: CGPath?) {
        CATransaction.begin()
        CATransaction.setDisableActions(true)
        cut.path = outline
        cut.frame = CGRect(origin: .zero, size: bounds.size)
        gel.mask = outline == nil ? nil : cut
        CATransaction.commit()
    }

    /// Draws the body over `frame`, in the superview's coordinates, once for a change of look and frame together.
    func wear(_ tint: PinGel.Tint, dome: CGFloat, radius: CGFloat, sharp: PinGel.Corner?, frame: CGRect) {
        let changed = wearing.map({ $0.tint != tint || $0.dome != dome || $0.radius != radius || $0.sharp != sharp }) ?? true
        wearing = (tint, dome, radius, sharp)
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

    override func viewDidMoveToWindow() {
        super.viewDidMoveToWindow()
        if let window { gel.setScale(window.backingScaleFactor) }
        place()
    }

    private func place() {
        guard let wearing, !isHidden, bounds.width > 0, bounds.height > 0 else { return }
        gel.show([PinGel.Shape(rect: bounds, radius: min(wearing.radius, bounds.width / 2, bounds.height / 2), sharp: wearing.sharp, rod: nil,
                               dome: wearing.dome, tint: wearing.tint)], drifting: false, moving: true)
    }
}
