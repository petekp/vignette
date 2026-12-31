import AppKit

/// Borderless windows refuse key status by default; the editor needs it for typing and shortcuts.
final class AnnotationWindow: NSWindow, TypingWindow {
    let fieldName = "text mark"
    /// Above the stack's backdrop blur (19) and the Dock (20), so the blur never paints over the
    /// image, and above lone thumbnails (21) and their peeling sheets (22) while it is up. Under the stack and the flight
    /// layer (`.statusBar`, 25), so a flight image still covers this window and the stack draws over its shadow.
    static let level = NSWindow.Level(rawValue: 23)
    var onCloseRequest: (() -> Void)?
    override var canBecomeKey: Bool { true }
    override var canBecomeMain: Bool { true }
    private weak var pressed: PressArea?

    /// A press on a `PressArea` goes to it past `super`, which would make this window key.
    override func sendEvent(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown: pressed = area(under: event)
        case .leftMouseDragged, .leftMouseUp: break
        default: return super.sendEvent(event)
        }
        guard let pressed else { return super.sendEvent(event) }
        pressed.track(event)
        if event.type == .leftMouseUp { self.pressed = nil }
    }

    private func area(under event: NSEvent) -> PressArea? {
        guard let content = contentView else { return nil }
        return content.hitTest(content.superview?.convert(event.locationInWindow, from: nil) ?? event.locationInWindow) as? PressArea
    }

    override func performClose(_ sender: Any?) { onCloseRequest?() }
    /// Esc reaches the window only when no view took it, which means the editor was not the first
    /// responder. It still closes, as Esc does from the editor, and says what held the keys.
    override func keyDown(with event: NSEvent) {
        guard event.keyCode == 53 else { return super.keyDown(with: event) }
        Log.write("[annotate] esc reached the window firstResponder=\(firstResponder.map { String(describing: type(of: $0)) } ?? "none")")
        onCloseRequest?()
    }
}
