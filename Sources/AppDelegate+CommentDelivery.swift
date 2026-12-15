import Foundation

// MARK: Comments reaching the screenshot's session as they are posted (ADR 0035)

extension AppDelegate {
    func connectCommentDeliveries() {
        annotator.onPinsChanged = { [weak self] shot, before, after in self?.pinsChanged(on: shot, from: before, to: after) }
        annotator.liveComments = { [weak self] key, pin in self?.liveComments(on: key, pin: pin) ?? PinLiveComments() }
        commentDeliveries.changed = { [weak self] key in self?.annotator.commentDeliveriesChanged(key) }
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
                                 last: lastSession(of: shot.key, pins: after.pins)?.address, grace: settings.data.ui.sendGraceSeconds)
    }

    /// What pin `pin`'s popover says about its comments on the image `key`.
    private func liveComments(on key: ScreenshotKey, pin: Pin) -> PinLiveComments {
        var live = PinLiveComments()
        let sent = Set(requests.requests.values.filter { $0.reachedClient == true && requests.sourceKey(of: $0) == key }
            .flatMap { $0.pins ?? [] }.flatMap(\.comments))
        for comment in pin.comments {
            let shown = commentDeliveries.shown(comment: comment.id, on: key)
            live.shown[comment.id] = shown
            // A resolved pin is left out of Send, so its comments wait for nothing.
            if shown == nil, !comment.agent, !pin.isResolved, !sent.contains(comment.id) { live.drafts.insert(comment.id) }
        }
        if let working = commentDeliveries.working(pin: pin.id, on: key) {
            // An answer on the pin since the line went ends the row, as the turn's end does.
            let since = Date(timeIntervalSince1970: working.since.timeIntervalSince1970.rounded(.down))
            if !pin.comments.contains(where: { $0.agent && ($0.at ?? .distantPast) >= since }) { live.working = working.client }
        }
        return live
    }
}
