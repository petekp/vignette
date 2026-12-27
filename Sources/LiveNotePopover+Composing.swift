import AppKit

/// Text an input method or a dead key is still composing in the comment (marked text). It counts as typed
/// (`LiveComposingField.isComposed`).
extension LiveNotePopover {
    func watchComposing() {
        NotificationCenter.default.addObserver(self, selector: #selector(selectionChanged), name: NSTextView.didChangeSelectionNotification, object: nil)
    }

    @objc private func selectionChanged(_ notification: Notification) {
        let isPutting = content.field.delegate == nil
        guard !isPutting, isComposed(by: notification) else { return }
        voice?.yield()
        onTyped?()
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
