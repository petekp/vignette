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

/// A field in which all marked text is text being composed. AppKit shows an inline prediction as marked text too, and its
/// text view does not say which of the two it holds, so predictions are off here.
class LiveTextField: NSTextField {
    override class var cellClass: AnyClass? {
        get { LiveTextFieldCell.self }
        set {}
    }
}

private final class LiveTextFieldCell: NSTextFieldCell {
    override func setUpFieldEditorAttributes(_ textObj: NSText) -> NSText {
        let editor = super.setUpFieldEditorAttributes(textObj)
        guard let text = editor as? NSTextView else { return editor }
        text.inlinePredictionType = .no
        if #available(macOS 15.0, *) { text.mathExpressionCompletionType = .no }
        return editor
    }
}

extension LiveComposingField {
    var isComposing: Bool { messageText?.hasMarkedText() == true }

    /// Whether `change`, an `NSTextView.didChangeSelectionNotification`, is text being composed in this field. AppKit
    /// reports no change to a field for composed text until it is confirmed: only the selection changes.
    func isComposed(by change: Notification) -> Bool {
        guard let editor = change.object as? NSTextView, editor === messageText else { return false }
        return editor.hasMarkedText()
    }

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
