import AppKit

/// A part of the annotator's window outside the picture that takes a press. `AnnotationWindow` hands it
/// the press itself, so the window does not become key, and a message being typed in the bar keeps its
/// keys and its caret.
@MainActor
final class PressArea: NSView {
    var onPress: (() -> Void)?
    var onHover: ((Bool) -> Void)?
    /// Whether a press does anything now. A press on an area where it does not reaches nothing.
    var takesPress: () -> Bool = { false }
    private(set) var hovered = false
    private var pressed = false
    private lazy var glow = Tween(initial: 0) { [weak self] level in self?.fill(level) }

    static let radius: CGFloat = 7
    private static let hoverOpacity: CGFloat = 0.1, pressOpacity: CGFloat = 0.18, fade = 0.12
    /// The window server gives a press to this window only where a pixel is not clear.
    private static let leastOpacity: CGFloat = 0.01

    override init(frame: NSRect) {
        super.init(frame: frame)
        wantsLayer = true
        layer?.cornerRadius = Self.radius
        layer?.cornerCurve = .continuous
        fill(0)
        addTrackingArea(NSTrackingArea(rect: .zero, options: [.mouseEnteredAndExited, .activeAlways, .inVisibleRect], owner: self))
        setAccessibilityElement(true)
    }

    required init?(coder: NSCoder) { fatalError("not used") }

    override func mouseEntered(with event: NSEvent) { hover(true) }
    override func mouseExited(with event: NSEvent) { hover(false) }

    private func hover(_ inside: Bool) {
        guard inside != hovered else { return }
        hovered = inside
        settle()
        onHover?(inside)
    }

    /// A left press on the area, or the drag or release that follows it.
    func track(_ event: NSEvent) {
        let inside = bounds.contains(convert(event.locationInWindow, from: nil))
        pressed = inside && event.type != .leftMouseUp
        settle()
        if inside, event.type == .leftMouseUp, takesPress() { onPress?() }
    }

    private func settle() {
        let level = !takesPress() ? 0 : pressed ? Self.pressOpacity : hovered ? Self.hoverOpacity : 0
        glow.animate(to: level, duration: Self.fade * Settings.shared.fadeScale)
    }

    private func fill(_ level: CGFloat) {
        effectiveAppearance.performAsCurrentDrawingAppearance {
            layer?.backgroundColor = NSColor.labelColor.withAlphaComponent(max(level, Self.leastOpacity)).cgColor
        }
    }

    override func viewDidChangeEffectiveAppearance() {
        super.viewDidChangeEffectiveAppearance()
        fill(glow.value)
    }

    override func accessibilityRole() -> NSAccessibility.Role? { takesPress() ? .button : .staticText }

    override func accessibilityPerformPress() -> Bool {
        guard takesPress() else { return false }
        onPress?()
        return true
    }
}
