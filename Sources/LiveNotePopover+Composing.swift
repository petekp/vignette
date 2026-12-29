import AppKit

/// What the person types in the comment, with text an input method or a dead key is still composing there (marked
/// text), which counts as typed (`LiveComposingField.isComposed`).
extension LiveNotePopover {
    func controlTextDidChange(_ notification: Notification) {
        voice?.yield()
        refit()
        onTyped?()
        searchFromTypedAt()
    }

    /// Grows or shrinks to fit the words, on a spring once it shows.
    func refit() {
        content.fit(hanging.popover, over: revealed ? NoteContent.resize * Settings.shared.motionScale : 0)
    }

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

    /// The body, in global top-left points, or nil while it is not up.
    var globalFrame: CGRect? {
        guard hanging.popover.isShown, let window = content.window else { return nil }
        return StateReport.flipped(window.convertToScreen(content.convert(content.bounds, to: nil)))
    }
}
