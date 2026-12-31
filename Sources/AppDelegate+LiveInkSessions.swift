import AppKit

extension AppDelegate {
    func connectSessions(to liveInk: LiveInk) {
        liveInk.cardFrames = { [weak self] in
            guard let thumbnail = self?.thumbnail, thumbnail.visible else { return [] }
            return thumbnail.model.cards.map { StateReport.flipped(thumbnail.cardFrame(of: $0)) }
        }
        thumbnail.keys.liveInkHasKeys = { [weak liveInk] in liveInk?.hasKeys ?? false }
        liveInk.keptPick = { [weak self] in
            self?.annotator.keptPick.flatMap { $0.holds(at: Date()) ? $0 : nil }
        }
        liveInk.listSessions = { [weak self, weak liveInk] answer in
            guard let self, let liveInk else { return }
            let kept = liveInk.keptPick?()?.session
            let including = SessionListing.readByID(kept: kept, cameFrom: nil, last: liveInk.lastTarget?.target.session?.address)
            sessions.list(including: including, answer)
        }
        liveInk.sendNote = { [weak self] note, destination, title, message, request, isSafe, done in
            guard let self else { return done(.failure(ScreenshotRequests.Refusal(reason: SubmissionOutcome.internalReason))) }
            noteCards.send(note, as: request, to: destination, titled: title, message: message, isSafe: isSafe, done: done)
        }
        liveInk.unsendNote = { [weak self] request, pinsLeft in self?.noteCards.unsend(request: request, pinsLeft: pinsLeft) }
        liveInk.unstoredNote = { [weak self] in self?.noteCards.unstored }
        sentPinsTrips = SentPinsTrips(liveInk: liveInk, cards: thumbnail)
        noteCards.trips = sentPinsTrips
        liveInk.readyPins = { [weak self] request, pins, since in self?.sentPinsTrips?.getReady(request, pins, since: since) ?? false }
        liveInk.dropReadyPins = { [weak self] request in self?.sentPinsTrips?.stay(request) }
        liveInk.flyPins = { [weak self] request, pins, leftOut in
            guard let self, let trips = sentPinsTrips, let shot = noteCards.card(of: request) else { return false }
            return trips.send(request, pins, leavingOut: leftOut, to: shot, canTakeBack: noteCards.canTakeBack(request))
        }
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
