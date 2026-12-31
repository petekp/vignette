import Foundation

/// A note's card is up before its request is stored, so its pins can fly to it at once.
extension LiveNoteCards {
    /// The note whose card is up and whose request is not stored yet.
    var unstored: String? { notes.first { !$0.value.isStored }?.key }

    func putUp(_ shot: Screenshot, _ drawing: Drawing, _ note: LiveInk.NoteCard, as request: String, to destination: AgentDestination,
               titled title: String) {
        notes[request] = Note(shot: shot, destination: destination, title: title, window: note.window, ink: note.ink, before: note.before)
        // The card comes ahead of the watcher's report, which then finds it there.
        cards.show(shot, drawing: drawing)
        folder.ready(shot)
    }

    /// Whether the note is still to be sent. The person may have taken it back, or deleted its card, which takes it back too.
    func stillLeaves(_ request: String) -> Bool {
        guard let note = notes[request] else { return false }
        let isThere = !folder.isLeaving(note.shot.key) && FileManager.default.fileExists(atPath: note.shot.url.path)
        if !isThere { cancelled(request, trips: trips) }
        return isThere
    }

    /// The note is not sent: its card goes, and its pins come back if they had left.
    func refuse(_ request: String, _ shot: Screenshot, _ refusal: ScreenshotRequests.Refusal,
                done: (Result<LiveInk.SentNote, ScreenshotRequests.Refusal>) -> Void) {
        requests.discardAhead(request)
        if notes[request] == nil { folder.takeBack(shot) } else { cancelled(request, trips: trips) }
        done(.failure(refusal))
    }
}
