import Foundation

/// A note's card is up before its request is stored, so its pins can fly to it at once.
extension LiveNoteCards {
    /// A note whose card is on disk and whose request is not stored yet, with all that storing it takes.
    struct Leaving {
        let request: String
        let note: LiveInk.NoteCard
        let shot: Screenshot
        let drawing: Drawing
        let destination: AgentDestination
        let title: String
        let message: String
        let done: (Result<LiveInk.SentNote, ScreenshotRequests.Refusal>) -> Void
        /// Nil for a note that brings its picture.
        var rendering: PendingRendering?
    }

    /// The note the person sent last of those whose card is up and whose request is not stored yet.
    var unstored: LiveInk.UnstoredNote? {
        notes.filter { !$0.value.isStored }.max { $0.value.ask < $1.value.ask }.map { ($0.key, $0.value.ask) }
    }

    /// Whether Don't send or Esc can still stop `request`.
    func canTakeBack(_ request: String) -> Bool { notes[request]?.isStored == false || requests.grace(of: request) != nil }

    func putUp(_ leaving: Leaving, to destination: AgentDestination) {
        let (note, shot) = (leaving.note, leaving.shot)
        notes[leaving.request] = Note(shot: shot, destination: destination, title: leaving.title, ask: note.ask, pins: Set(note.pins.map(\.id)),
                                      window: note.window, ink: note.ink, before: note.before)
        // The card comes ahead of the watcher's report, which then finds it there.
        cards.show(shot, drawing: leaving.drawing)
        folder.ready(shot)
    }

    /// Whether the note is still to be sent. The person may have taken it back, or deleted its card, which takes it back too.
    func stillLeaves(_ request: String) -> Bool {
        guard leaving[request] != nil else { return false }
        guard let note = notes[request] else { return true }
        let isThere = !folder.isLeaving(note.shot.key) && FileManager.default.fileExists(atPath: note.shot.url.path)
        if !isThere { cancelled(request, trips: trips) }
        return isThere
    }

    /// Writes the files of the request that sends `picture` off the main thread.
    func storeAhead(_ picture: ScreenshotRequests.Picture, of leaving: Leaving, done: @escaping (ScreenshotRequests.Refusal?) -> Void) {
        requests.storeAhead(picture, as: leaving.request, source: notes[leaving.request]?.shot.key ?? leaving.shot.key, to: leaving.destination,
                            message: leaving.message, cardTitle: leaving.title, done: done)
    }

    /// Stores the request that sends `picture`, whose files are written already when `isStoredAhead`. Answers the session it goes to.
    func storeRequest(_ picture: ScreenshotRequests.Picture, of leaving: Leaving, grace: TimeInterval, isStoredAhead: Bool) throws -> AgentDestination {
        let source = notes[leaving.request]?.shot.key ?? leaving.shot.key
        let record = try requests.send(picture, as: leaving.request, source: source, to: leaving.destination, message: leaving.message,
                                       instructions: Settings.shared.data.sendInstructions, grace: grace, watchingTurn: true,
                                       cardTitle: leaving.title, isStored: isStoredAhead)
        self.leaving[leaving.request] = nil
        let sent = leaving.destination.sent(as: record)
        if !picture.pins.isEmpty { onPinsSent(picture.pins, source, record.id, sent) }
        return sent
    }

    /// The note is not sent: its card goes, and its pins come back if they had left.
    func refuse(_ leaving: Leaving, _ error: Error) {
        let request = leaving.request
        requests.discardAhead(request)
        self.leaving[request] = nil
        if notes[request] == nil { folder.takeBack(leaving.shot) } else { cancelled(request, trips: trips) }
        leaving.done(.failure((error as? ScreenshotRequests.Refusal) ?? ScreenshotRequests.Refusal(reason: SubmissionOutcome.internalReason)))
    }

    /// Vignette is quitting: the notes on their way are stored now, and `ScreenshotRequests.releaseHeld` hands them over with the other
    /// sends. The card of one that cannot be stored stays in the folder with its comments, not sent.
    func storeForQuit(waitingUpTo limit: TimeInterval) {
        let deadline = Date(timeIntervalSinceNow: limit)
        for note in leaving.values.sorted(by: { $0.note.ask < $1.note.ask }) where stillLeaves(note.request) {
            do {
                guard let picture = picture(of: note, waitingUpTo: deadline.timeIntervalSinceNow) else {
                    throw ScreenshotRequests.Refusal(reason: "its picture was not made in time")
                }
                // With a wait of some length the line is held, and so handed over by the quit, which waits for the answer.
                _ = try storeRequest(picture, of: note, grace: max(Settings.shared.data.ui.sendGraceSeconds, 1), isStoredAhead: false)
                Log.write("[live-ink] note stored at quit request=\(note.request)")
            } catch {
                requests.discardAhead(note.request)
                Log.write("[live-ink] error note not sent, Vignette quit first request=\(note.request) \(note.shot.key.name): \(error)")
            }
        }
    }
}
