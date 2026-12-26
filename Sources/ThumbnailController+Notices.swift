import AppKit

extension ThumbnailController {
    /// A copy of `shot` that failed: the card says why, and a card still on its way back from the
    /// annotator does not take the Copied notice when it lands. A card not on screen comes up as the
    /// lone thumbnail; one in the annotator, or on its way home, shows the notice when it lands.
    func showNotCopied(_ shot: Screenshot, reason: String, in opening: Opening? = nil) {
        showFailed(.notCopied(reason: reason), on: shot, in: opening)
    }

    /// Copied on `shots` once `rendering`, their copy, is done, or at once with none. A rendering that
    /// failed adds nothing: whoever copied it says Not copied.
    func showCopied(_ shots: [Screenshot], after rendering: PendingRendering?) {
        guard let rendering else { return showCopied(shots) }
        rendering.whenDone { [weak self] output in
            if output.failure == nil { self?.showCopied(shots) }
        }
    }

    /// `shot`'s drawing could not be written after the editor let go of it: the card says so, and
    /// when the card is parking after Done it lands without Copied, as for a failed copy.
    func showNotSaved(_ shot: Screenshot) {
        showFailed(.notSaved(reason: Drawings.notSaved), on: shot, in: opening(of: shot))
    }

    /// The request for `shot` is stored and its card is going home: the card shows where it is going
    /// from the moment it lands, calling the session `title`.
    func showSending(_ shot: Screenshot, request: String, to destination: AgentDestination, titled title: String, grace: SendNotice.Grace? = nil) {
        post(.sending(request: request, client: destination.client, sessionTitle: title, grace: grace,
                      starts: destination.startsProcess), on: shot)
    }

    /// The grace of the send `request` ended and its line is going to the client.
    func released(_ shot: Screenshot, request: String) {
        post(.released(request: request), on: shot)
    }

    /// The send `request` was cancelled before its line went. Its notice goes and the card is as it
    /// was; a lone thumbnail that stayed for the grace leaves after the usual hold.
    func cancelled(_ shot: Screenshot, request: String) {
        post(.cancelled(request: request), on: shot)
        if isSeen(shot) { leaveCorner(after: ui.markSeconds + ui.expandDuration) }
    }

    /// The client answered for the request `request` about `shot`. A card no longer on screen says
    /// nothing more about a delivery that worked, and comes back as a lone thumbnail about any other.
    /// A queued answer offers Don't send while Codex's queue holds the line (`queuedSend`).
    func delivered(_ shot: Screenshot, request: String, _ state: SendNotice.State, reason: String?) {
        if state == .sent || state == .queued { refreshSent(of: shot) }
        let withdrawable = state == .queued && queuedSend(shot.url) != nil
        post(.answered(request: request, state: state, reason: reason, withdrawable: withdrawable), on: shot)
    }

    /// What the card's tab says about the last send of the file at `url` (`Agent.sent(of:)`), and
    /// whether the session still holds that send's line in its queue (`queuedSend`).
    func sent(of url: URL) -> Card.Sent? {
        guard let sent = Agent.sent(of: url) else { return nil }
        let tab = Card.Sent.of(sent, agent: Agent.of(url), origin: origin(url))
        guard case .to(let client, let title)? = tab, let queued = queuedSend(url) else { return tab }
        return .queued(client, title: title, queued)
    }

    /// The tab of `shot`'s card reads the last send again. It changes in place and posts no notice, so
    /// a card off screen stays off.
    func refreshSent(of shot: Screenshot) {
        setSent(sent(of: shot.url), of: shot)
        refreshAsks(of: shot)
    }

    /// Don't send is taking the queued line of `request` out: the notice that offered it goes.
    func withdrawing(_ shot: Screenshot, request: String) {
        post(.withdrawing(request: request), on: shot)
        refreshSent(of: shot)
    }

    /// More to say about the send `request`, whose answer `shot`'s card already showed.
    func later(_ shot: Screenshot, request: String, client: AgentClient, titled title: String, _ state: SendNotice.State, reason: String) {
        post(.later(request: request, client: client, sessionTitle: title, state: state, reason: reason), on: shot)
    }

    /// The session's turn on the live ink note `shot` ended with nothing to show as a result card.
    /// A card not on screen comes up as the lone thumbnail to say it, as a result card would, unless
    /// `quietly`: it then says it in place, and a card off screen stays off.
    func finished(_ shot: Screenshot, request: String, in destination: AgentDestination, titled title: String, quietly: Bool = false) {
        post(.finished(request: request, client: destination.client, sessionTitle: title), on: shot, comesUp: !quietly)
    }

    /// The session's turn on the live ink note `shot` was cut short, which its card says as `finished` says Done.
    func cutShort(_ shot: Screenshot, request: String, in destination: AgentDestination, titled title: String, _ how: CutShort, quietly: Bool) {
        post(.cutShort(request: request, client: destination.client, sessionTitle: title, how), on: shot, comesUp: !quietly)
    }

    /// The session's turn on the live ink note `shot` waits on the person in the session's own app.
    /// The card says so until `wentOn`, and a card not on screen comes up as the lone thumbnail to
    /// say it, staying as long as a notice that explains something. A card whose file is gone says nothing.
    func awaitingPerson(_ shot: Screenshot, request: String, in destination: AgentDestination, titled title: String) {
        guard FileManager.default.fileExists(atPath: shot.url.path) else { return }
        let reason = SendNotice.awaitingPersonReason(client: destination.client, title: title)
        let comesUp = !isSeen(shot)
        post(.awaitingPerson(request: request, client: destination.client, sessionTitle: title, reason: reason), on: shot)
        if comesUp { leaveCorner(after: (ui.markSeconds + ui.expandDuration) * 3) }
    }

    /// The session's turn on the live ink note `shot` no longer waits on the person: the card goes
    /// back to what it showed while the turn ran.
    func wentOn(_ shot: Screenshot, request: String) {
        post(.wentOn(request: request), on: shot)
    }

    /// A reply to a send could not be made a card, so the card that was sent says so, as it says a
    /// failed send.
    func replyFailed(_ shot: Screenshot, request: String, client: AgentClient, reason: String) {
        post(.replyFailed(request: request, client: client, reason: reason), on: shot)
    }
}
