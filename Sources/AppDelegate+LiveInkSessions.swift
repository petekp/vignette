import AppKit

// MARK: Live ink's sessions

extension AppDelegate {
    /// Gives `liveInk` the sessions Send lists, Send's kept pick while it holds, and the way a note reaches
    /// a session. Codex and
    /// Antigravity list only the sessions used last, so the kept pick and the session the note before
    /// went to are each asked for by id (`SessionListing.readByID`).
    func connectSessions(to liveInk: LiveInk) {
        liveInk.cardFrames = { [weak self] in
            guard let thumbnail = self?.thumbnail, thumbnail.visible else { return [] }
            return thumbnail.model.cards.map { StateReport.flipped(thumbnail.cardFrame(of: $0)) }
        }
        liveInk.keptPick = { [weak self] in
            self?.annotator.keptPick.flatMap { $0.holds(at: Date()) ? $0 : nil }
        }
        liveInk.listSessions = { [weak self, weak liveInk] answer in
            guard let self, let liveInk else { return }
            let kept = liveInk.keptPick?()?.session
            let including = SessionListing.readByID(kept: kept, cameFrom: nil, last: liveInk.lastTarget?.target.session?.address)
            sessions.list(including: including, answer)
        }
        liveInk.sendNote = { [weak self] note, destination, title, message, done in
            guard let self else { return done(.failure(ScreenshotRequests.Refusal(reason: SubmissionOutcome.internalReason))) }
            noteCards.send(note, to: destination, titled: title, message: message, done: done)
        }
        liveInk.unsendNote = { [weak self] request in self?.noteCards.unsend(request: request) }
    }

    func showSession(_ shots: [Screenshot]) {
        let what = shots.count == 1 ? shots[0].url.lastPathComponent : "\(shots.count) files"
        guard let destination = shots.lazy.compactMap({ self.noteCards.destination(of: $0) }).first else {
            return Commands.error("show-session", .noSessionToShow, "\(what): no live ink note sent this launch")
        }
        let claude = AppDelegate.connections[.claude] as? ClaudeCodeConnection
        Task { @MainActor in
            let found = await Task.detached(priority: .userInitiated) { () -> (place: SessionShowing.Place, app: Int32)? in
                // The live inbox holding the session now: the process it was listed from may have ended, and a session Send started has none.
                let process = claude?.liveInbox(holding: destination.id)?.pid
                guard let place = SessionShowing.place(of: destination, claudeProcess: process),
                      let app = SessionShowing.showInside(place) else { return nil }
                return (place, app)
            }.value
            guard let found, SessionShowing.bringForward(found.app) else {
                NSSound.beep()
                return Commands.error("show-session", .noSessionToShow, "\(what): found nowhere \(destination.id) runs")
            }
            Commands.ok("show-session", "\(found.place.forLog) session=\(destination.id)")
        }
    }
}
