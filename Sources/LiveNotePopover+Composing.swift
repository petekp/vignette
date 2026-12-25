import AppKit

/// Text an input method or a dead key is still composing in the comment (marked text). It counts as typed, though
/// AppKit reports no change to the field until it is confirmed: only the selection changes.
extension LiveNotePopover {
    func watchComposing() {
        NotificationCenter.default.addObserver(self, selector: #selector(selectionChanged), name: NSTextView.didChangeSelectionNotification, object: nil)
    }

    @objc private func selectionChanged(_ notification: Notification) {
        let isPutting = content.field.delegate == nil
        guard !isPutting, let editor = notification.object as? NSTextView, editor === messageText, editor.hasMarkedText() else { return }
        voice?.yield()
        onTyped?()
    }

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

    /// Confirms text still being composed, as the field leaves its pin. AppKit would report it as typed, and only
    /// once the field is on the next pin.
    func endComposing() {
        guard let editor = messageText, editor.hasMarkedText() else { return }
        content.field.delegate = nil
        editor.unmarkText()
        editor.inputContext?.discardMarkedText()
        content.field.delegate = self
    }

    func replaceWords(with words: String) {
        endComposing()
        content.field.stringValue = words
    }
}
