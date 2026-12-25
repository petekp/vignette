import AppKit

/// A field of live ink's in which an input method or a dead key may compose text: the comment's, or Reply's. Live ink
/// holds Esc as a hotkey, so it lets go of the key while the field with the keys is composing (`LiveEscape`).
@MainActor
protocol LiveComposingField: AnyObject {
    /// The field's editor, while it is being typed in.
    var messageText: NSTextView? { get }
    /// Set by `readComposing`.
    var wasComposing: Bool { get set }
}

extension LiveComposingField {
    var isComposing: Bool { messageText?.hasMarkedText() == true }

    /// Whether the composition there was at the last call has ended. Live ink asks before each wait of the main run loop.
    func readComposing() -> Bool {
        let ended = wasComposing && !isComposing
        wasComposing = isComposing
        return ended
    }

    /// Whether the Esc under way was for the composition. After a dead key AppKit confirms the accent and then still
    /// sends the field `cancelOperation:`. An input method with no use for Esc leaves its text, which goes here.
    func escapeEndsComposing() -> Bool {
        guard wasComposing || isComposing else { return false }
        if isComposing {
            messageText?.setMarkedText("", selectedRange: NSRange(), replacementRange: NSRange(location: NSNotFound, length: 0))
            messageText?.inputContext?.discardMarkedText()
        }
        return true
    }
}
