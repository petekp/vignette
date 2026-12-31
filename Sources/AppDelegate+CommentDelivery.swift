import Foundation

// MARK: Comments reaching the screenshot's session as they are posted (ADR 0035)

extension AppDelegate {
    func connectCommentDeliveries() {
        annotator.onPinsChanged = { [weak self] shot, before, after in self?.pinsChanged(on: shot, from: before, to: after) }
        annotator.liveComments = { [weak self] key, pin in self?.liveComments(on: key, pin: pin) ?? PinLiveComments() }
        commentDeliveries.changed = { [weak self] key in self?.annotator.commentDeliveriesChanged(key) }
        noteCards.onPinsSent = { [weak self] pins, key, request, destination in
            guard let self else { return }
            commentDeliveries.sendCarried(pins, on: key, request: request, to: destination, isHeld: requests.grace(of: request) != nil)
        }
        // A request old enough to be removed counts as arrived.
        commentDeliveries.sendArrived = { [weak self] request in self?.requests.requests[request]?.arrived ?? true }
    }

    /// The line of a send leaves next. What it carries is on disk first, or a crash could show a comment that went as not sent.
    func sendReleased(_ record: ScreenshotRequests.Record) {
        commentDeliveries.finishSaves()
        sentPinsTrips?.release(record.id)
        guard let shot = noteCards.released(record.id) ?? sentShots[record.id] else { return }
        thumbnail.released(shot, request: record.id)
    }

    /// Tells the comments that joined a Send what its client answered.
    func sendAnswered(_ record: ScreenshotRequests.Record, _ outcome: SubmissionOutcome) {
        let status = CommentDeliveries.Status(outcome)
        let isUnwatched = record.status == .cleared && status == .queued
        if isUnwatched { return commentDeliveries.sendChanged(record.id, to: .uncertain) }
        commentDeliveries.sendChanged(record.id, to: status, reason: outcome.reason, line: outcome.queuedLine)
    }

    /// Tells them that its line was taken or removed, waits for another reason, or is watched no more.
    func sendQueueChanged(_ record: ScreenshotRequests.Record) {
        if let watch = requests.queueWatches[record.id], let reason = watch.shown {
            return commentDeliveries.sendChanged(record.id, to: .queued, reason: reason, line: watch.line)
        }
        switch record.status {
        case .submitted: commentDeliveries.sendChanged(record.id, to: .sent)
        case .cleared where record.reachedClient != true: commentDeliveries.sendTakenBack(record.id)
        case .cleared: commentDeliveries.sendChanged(record.id, to: .uncertain)
        case .prepared, .uncertain, .failed: break
        }
    }

    /// At launch: reads what the requests recorded as the app quit. Codex may still hold a line it took
    /// then, so that one stays unconfirmed.
    func settleUnansweredSends() {
        for id in commentDeliveries.unansweredSends {
            guard let record = requests.requests[id] else { continue }
            switch record.status {
            case .submitted where record.address.client != .codex: commentDeliveries.sendChanged(id, to: .sent)
            case .failed: commentDeliveries.sendChanged(id, to: .failed)
            case .cleared where record.handedOver == nil: commentDeliveries.sendTakenBack(id)
            case .submitted, .cleared, .prepared, .uncertain: break
            }
        }
    }

    /// The session the screenshot last exchanged with (`CommentTarget.last`), from what the file, its
    /// records and its pins keep. Send starts on it, and the pins' comments go to it.
    func lastSession(of key: ScreenshotKey, pins: [Pin]) -> DestinationChoice.LastSession? {
        let opening = annotator.opening
        let showedIt = thumbnail.model.openedShown.flatMap { $0.opening == opening ? $0.session : nil }
        var exchanges = CommentTarget.exchanges(on: pins)
        if let sent = Agent.sent(of: key.url) { exchanges.append(CommentTarget.Exchange(session: sent.address, at: sent.at)) }
        if let reply = requests.replyExchange(of: key.url) { exchanges.append(reply) }
        let last = CommentTarget.last(showedIt: showedIt, exchanges: exchanges, origin: Agent.origin(of: key.url)?.address)
        return last.map { DestinationChoice.LastSession(address: $0, showedIt: $0 == showedIt) }
    }

    private func pinsChanged(on shot: Screenshot, from before: Drawing, to after: Drawing) {
        commentDeliveries.update(on: shot.key, from: before.pins, to: after, running: annotator.runningSessions,
                                 last: lastSession(of: shot.key, pins: after.pins)?.address, picked: annotator.handPick,
                                 onBar: annotator.tagSession, grace: settings.data.ui.sendGraceSeconds)
    }

    private func liveComments(on key: ScreenshotKey, pin: Pin) -> PinLiveComments {
        var live = PinLiveComments()
        for comment in pin.comments {
            live.shown[comment.id] = commentDeliveries.shown(comment: comment.id, on: key)
            live.workingOn[comment.id] = commentDeliveries.working(on: comment.id, in: key)
        }
        let pins = annotator.editor.core.drawing.pins
        let last = lastSession(of: key, pins: pins.contains { $0.id == pin.id } ? pins : pins + [pin])?.address
        let isDraft = commentDeliveries.isDraft(pin, on: key)
        live.session = commentDeliveries.tagSession(for: pin, isDraft: isDraft, on: key, running: annotator.runningSessions, last: last,
                                                    picked: annotator.handPick, onBar: annotator.tagSession)
        live.offersTag = isDraft && live.session != nil
        if let working = commentDeliveries.working(pin: pin.id, on: key) {
            // An answer on the pin since the line went ends the row, as the turn's end does.
            let since = Date(timeIntervalSince1970: working.since.timeIntervalSince1970.rounded(.down))
            if !pin.comments.contains(where: { $0.agent && ($0.at ?? .distantPast) >= since }) { live.working = working.client }
        }
        return live
    }
}
