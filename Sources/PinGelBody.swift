import AppKit

/// A pin's teardrop body in glass, as the editor draws it, over the whole of this view. A hover card draws its pin's
/// teardrop with it while the editor leaves its own out.
@MainActor
final class PinGelBody: NSView {
    private let gel = PinGel(scale: 2, name: "hover card body")
    private var wearing: PinGel.Shape?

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

    /// Draws `glass` over `frame`, in the superview's coordinates, once for a change of look and frame together.
    func wear(_ glass: PinGel.Shape, frame: CGRect) {
        let changed = wearing != glass
        wearing = glass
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
        guard var glass = wearing, !isHidden, bounds.width > 0, bounds.height > 0 else { return }
        glass.rect = bounds
        gel.show([glass], moving: true)
    }
}
