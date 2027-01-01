import AppKit

/// The panel a pin's comment is in.
@MainActor
final class PinPopoverPanel: PopoverPanel, TypingWindow {
    let fieldName = "comment"
    /// Esc with the focus on a button or a comment, and the menu's Close.
    var onCancel: (() -> Void)?
    /// Takes keys and presses. False while its pin is out of view and once it is closing, so neither reaches what nobody can see.
    var takesKeys = true

    override init() {
        super.init()
        // With the toolbar, above the stack's column.
        level = NSWindow.Level(rawValue: NSWindow.Level.statusBar.rawValue + 1)
        collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
        setAccessibilitySubrole(.dialog)
    }

    override func sendEvent(_ event: NSEvent) {
        let isPress = [.leftMouseDown, .rightMouseDown, .otherMouseDown].contains(event.type)
        guard takesKeys || !isPress else { return }
        super.sendEvent(event)
    }

    override var canBecomeKey: Bool { takesKeys }
    override func cancelOperation(_ sender: Any?) { onCancel?() }
    override func performClose(_ sender: Any?) { onCancel?() }
    /// AppKit turns the menu's Close off for a window with no close button.
    override func validateMenuItem(_ item: NSMenuItem) -> Bool { item.action == #selector(performClose(_:)) || super.validateMenuItem(item) }
    override func validateUserInterfaceItem(_ item: any NSValidatedUserInterfaceItem) -> Bool {
        item.action == #selector(performClose(_:)) || super.validateUserInterfaceItem(item)
    }

    /// A comment that Tab reaches scrolls into view.
    override func makeFirstResponder(_ responder: NSResponder?) -> Bool {
        let made = super.makeFirstResponder(responder)
        guard made else { return false }
        let view = firstResponder as? NSView
        let row = view.flatMap { sequence(first: $0, next: \.superview).lazy.compactMap { $0 as? CommentRow }.first }
        (held as? PinPopoverColumn)?.focused = row
        if let view, let row { row.scrollToVisible(view.convert(view.bounds, to: row)) }
        return true
    }

    /// What VoiceOver calls it.
    func name(_ name: String) {
        guard name != title else { return }
        title = name
        setAccessibilityLabel(name)
    }
}
