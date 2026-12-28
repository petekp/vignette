import AppKit

// MARK: The pointer

extension LiveInk {
    /// Holds the pointer as the annotator's Comment cursor while the tap takes the presses that place pins.
    func holdCursor() {
        guard isInking, inking.contains(where: { $0.overlay.tapTakesPresses }) else { return }
        let comment = EditorView.cursor(.comment(Settings.shared.data.ui.pinStyle.personColor))
        cursor.hold { [weak self] in self?.cursorOverNotes ?? comment }
    }

    func letGoOfCursor() {
        cursor.letGo(to: cursorOverNotes ?? .arrow)
    }

    /// The cursor where a press starts no pin (`pressed(at:)`): a text cursor over the comment field's words, and an
    /// arrow over the rest of its note, the sessions an `@` lists and a reply. Nil anywhere else, and through a press.
    private var cursorOverNotes: NSCursor? {
        guard press == nil else { return nil }
        let point = Self.pointer
        if let note, note.isShown {
            if note.hasList(at: point) { return .arrow }
            if note.globalFrame?.contains(point) == true { return note.tagFrame?.contains(point) == true ? .iBeam : .arrow }
        }
        return shownReplies().values.contains { $0.note.contains(point) } ? .arrow : nil
    }
}
