import AppKit

extension AnnotatorToolbar {
    /// Puts `words` in the message field in place of its selection, or at its caret, or after its words
    /// when it does not have the keys, which it then takes. A space goes between them and the words
    /// already there. `asStep` runs right before the field changes.
    func insertInMessage(_ words: String, asStep: () -> Void) {
        guard model.controls.contains(.message) else { return }
        search.leavePickingNamedOrCancel()
        if fieldPanel.isKeyWindow, let field = fieldPanel.firstResponder as? NSTextView, !(field is SearchText) {
            if field.hasMarkedText() { field.unmarkText() }
            let range = field.selectedRange()
            asStep()
            field.insertText(Self.spaced(words, replacing: range, in: field.string), replacementRange: range)
            return
        }
        let end = NSRange(location: (model.message as NSString).length, length: 0)
        asStep()
        model.message += Self.spaced(words, replacing: end, in: model.message)
        typeInMessage()
    }

    nonisolated static func spaced(_ words: String, replacing range: NSRange, in text: String) -> String {
        let text = text as NSString
        func isWord(_ index: Int) -> Bool {
            guard index >= 0, index < text.length, let scalar = Unicode.Scalar(text.character(at: index)) else { return index >= 0 && index < text.length }
            return !CharacterSet.whitespacesAndNewlines.contains(scalar)
        }
        return (isWord(range.location - 1) ? " " : "") + words + (isWord(NSMaxRange(range)) ? " " : "")
    }
}
