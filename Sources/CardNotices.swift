import Foundation

/// What a card sent to an agent shows: where it went and how the delivery went.
struct SendNotice: Equatable {
    /// `inGrace`: the send is stored and its line has not gone to the client; the card shows the grace
    /// running out and a way to cancel (`Grace`).
    /// `replyFailed`: the agent's reply to this send arrived and could not be made a card.
    /// `queued`: the client holds the send in the session's queue; `reason` says why.
    /// `awaitingPerson`: the session's turn on a live ink note waits on the person in the session's
    /// own app, at a permission prompt or a question; it lasts until the session goes on.
    /// `done`: the session's turn on a live ink note ended with nothing to show as a result card.
    /// `cutShort`: the session's turn on a live ink note ended before its work was done.
    enum State: Hashable { case inGrace, sending, sent, queued, uncertain, failed, replyFailed, awaitingPerson, done, cutShort(CutShort) }
    let request: String   // the request's id, so an answer to an earlier send is never taken for this one's
    let client: AgentClient
    /// What the card calls the session: the title the target showed when Send was pressed
    /// (`SessionMenu.cardTitle`).
    let sessionTitle: String
    var state: State
    /// The sentence under the state, such as what went wrong and what to do about it. Nil for none.
    var reason: String? = nil
    /// Set while `inGrace`.
    var grace: Grace? = nil
    /// The send starts its session before the line goes in: the session was not running at Send.
    var starts = false
    /// A queued send whose line Don't send can take back out of the session's queue.
    var withdrawable = false

    /// A send's grace period, in `ProcessInfo.systemUptime` seconds: the clock of the deadline the
    /// request will be handed over at, so a card shown late still counts down to the same moment.
    struct Grace: Equatable {
        let deadline: TimeInterval
        let length: TimeInterval

        /// How much of the grace is left at `now`: 1 at its start, 0 at the deadline, clamped.
        func remaining(at now: TimeInterval) -> Double {
            guard length > 0 else { return 0 }
            return min(1, max(0, (deadline - now) / length))
        }
    }

    /// What the card says under "Waiting for you" (docs/voice.md): where the session `title` asks.
    static func awaitingPersonReason(client: AgentClient, title: String) -> String {
        switch client {
        case .claude: return "\(title) is asking you something in its terminal."
        case .codex: return "\(title) is asking you something in Codex."
        case .antigravity: return "\(title) is asking you something in Antigravity."
        }
    }

    /// What the card says about how the turn of the session `title` was cut short (docs/voice.md).
    static func cutShortReason(_ how: CutShort, title: String) -> String {
        switch how {
        case .failed: return "\(title) ran into an error."
        case .interrupted: return "\(title) was stopped before it finished."
        }
    }

    /// The states a card shows, in order, when its notice goes from `previous` to `next`. A line that
    /// went and was answered in one turn still shows Sending in between.
    static func steps(from previous: State, to next: State) -> [State] {
        previous == .inGrace && next != .sending ? [.sending, next] : [next]
    }
}

/// What a card says about something that happened to it, by screenshot: a card shown again for the
/// same file says the same, and a lone thumbnail's card leaves the panel while it is in the annotator.
///
/// A card shows one notice at a time, and the newest wins. A send waiting for its answer keeps its
/// claim to that answer whatever the card shows meanwhile, so a failure is never lost behind a copy
/// made while the send was out.
struct CardNotices {
    /// How dark the layer behind a copy's or a send's notice is.
    static let veil = 0.55

    enum Notice: Equatable {
        case copied(label: String)
        case notCopied(reason: String)
        case notSaved(reason: String)
        case send(SendNotice)
        /// An agent showed the card (`vignette://show`). It has no hold: it goes when the shown state ends.
        case shown(Shown)

        enum Kind: Hashable { case copied, notCopied, notSaved, send, shown }
        var kind: Kind {
            switch self {
            case .copied: return .copied
            case .notCopied: return .notCopied
            case .notSaved: return .notSaved
            case .send: return .send
            case .shown: return .shown
            }
        }
    }

    enum Event: Equatable {
        case copied(label: String)
        case notCopied(reason: String)
        /// The file's drawing could not be written.
        case notSaved(reason: String)
        /// A send is stored and its card is going home; it waits for `answered`. With a `grace` the
        /// line has not gone yet: the card counts it down until `released` or `cancelled`.
        case sending(request: String, client: AgentClient, sessionTitle: String, grace: SendNotice.Grace? = nil, starts: Bool = false)
        /// The grace of `request` ended and its line is going to the client.
        case released(request: String)
        /// `request` was cancelled before its line went: its notice goes and no answer is waited for.
        case cancelled(request: String)
        /// The client answered for `request`. `withdrawable`: a queued line Don't send can take out.
        case answered(request: String, state: SendNotice.State, reason: String?, withdrawable: Bool = false)
        /// Don't send is taking `request`'s queued line out. Its notice goes, as for a send in its
        /// grace: the press is the confirmation.
        case withdrawing(request: String)
        /// More to say about `request`, whose answer the card already showed.
        case later(request: String, client: AgentClient, sessionTitle: String, state: SendNotice.State, reason: String)
        /// The agent's reply to `request` arrived and could not be made a card.
        case replyFailed(request: String, client: AgentClient, reason: String)
        /// The session's turn on `request`, a live ink note, waits on the person in the session's own
        /// app. It has no hold: it goes on `wentOn`, and comes back when a notice that covered it goes.
        case awaitingPerson(request: String, client: AgentClient, sessionTitle: String, reason: String)
        /// The session's turn on `request` no longer waits on the person.
        case wentOn(request: String)
        /// The session's turn on `request`, a live ink note, ended with no result card.
        case finished(request: String, client: AgentClient, sessionTitle: String)
        /// The session's turn on `request`, a live ink note, ended before its work was done.
        case cutShort(request: String, client: AgentClient, sessionTitle: String, CutShort)
        /// An agent showed the card; a later `shown` replaces it.
        case shown(Shown)
        /// The card's shown state ended: its notice goes, if it is still the one on the card.
        case unshown
    }

    /// A notice the card now shows. `hold`: when to call `expire(_:)`, nil for one that
    /// only a later event takes down.
    struct Posted: Equatable {
        let id: Int
        let hold: TimeInterval?
    }

    private var shown: [ScreenshotKey: (id: Int, notice: Notice)] = [:]
    private var awaitingAnswer: [ScreenshotKey: SendNotice] = [:]
    /// A live ink note's session waiting on the person, by its card's file, while it waits.
    private var awaitingPerson: [ScreenshotKey: SendNotice] = [:]
    private var lastID = 0

    /// Nil when there is nothing to show: an answer to a request that is not the one waiting, a
    /// failed reply while a later send waits, or a send that worked on a card nobody will see.
    /// `seen`: the card is on screen, in the annotator, or on its way home; a card that is not
    /// comes up to say anything else. `noticeHold` is how long a notice holds; one that explains
    /// something holds three times as long.
    mutating func post(_ event: Event, on file: ScreenshotKey, seen: Bool, noticeHold: TimeInterval) -> Posted? {
        let notice: Notice
        switch event {
        case .copied(let label):
            notice = .copied(label: label)
        case .notCopied(let reason):
            notice = .notCopied(reason: reason)
        case .notSaved(let reason):
            notice = .notSaved(reason: reason)
        case .shown(let what):
            return show(.shown(what), on: file, hold: nil)
        case .unshown:
            if let current = shown[file], case .shown = current.notice { expire(current.id) }
            return nil
        case .sending(let request, let client, let sessionTitle, let grace, let starts):
            let send = SendNotice(request: request, client: client, sessionTitle: sessionTitle, state: grace == nil ? .sending : .inGrace, grace: grace,
                                  starts: starts)
            awaitingAnswer[file] = send
            awaitingPerson[file] = nil
            return show(.send(send), on: file, hold: nil)
        case .released(let request):
            guard var send = awaitingAnswer[file], send.request == request, send.state == .inGrace else { return nil }
            send.state = .sending
            send.grace = nil
            awaitingAnswer[file] = send
            if let current = shown[file], case .send(let shownSend) = current.notice, shownSend.request == request {
                shown[file] = (current.id, .send(send))
            }
            return nil
        case .cancelled(let request):
            if awaitingAnswer[file]?.request == request { awaitingAnswer[file] = nil }
            if case .send(let shownSend)? = shown[file]?.notice, shownSend.request == request { shown[file] = nil }
            return nil
        case .answered(let request, let state, let reason, let withdrawable):
            guard var send = awaitingAnswer[file], send.request == request else { return nil }
            awaitingAnswer[file] = nil
            send.state = state
            send.reason = reason
            send.withdrawable = withdrawable
            // A card no longer on screen says nothing more about a delivery that worked.
            guard seen || Self.explains(state) else {
                if case .send(let shownSend)? = shown[file]?.notice, shownSend.request == request { shown[file] = nil }
                return nil
            }
            notice = .send(send)
        case .withdrawing(let request):
            if case .send(let shownSend)? = shown[file]?.notice, shownSend.request == request { shown[file] = nil }
            return nil
        case .later(let request, let client, let sessionTitle, let state, let reason):
            if let later = awaitingAnswer[file], later.request != request { return nil }
            notice = .send(SendNotice(request: request, client: client, sessionTitle: sessionTitle, state: state, reason: reason))
        case .replyFailed(let request, let client, let reason):
            if let later = awaitingAnswer[file], later.request != request { return nil }
            notice = .send(SendNotice(request: request, client: client, sessionTitle: client.label, state: .replyFailed, reason: reason))
        case .awaitingPerson(let request, let client, let sessionTitle, let reason):
            if let later = awaitingAnswer[file], later.request != request { return nil }
            let send = SendNotice(request: request, client: client, sessionTitle: sessionTitle, state: .awaitingPerson, reason: reason)
            awaitingPerson[file] = send
            return show(.send(send), on: file, hold: nil)
        case .wentOn(let request):
            guard awaitingPerson[file]?.request == request else { return nil }
            awaitingPerson[file] = nil
            if case .send(let shownSend)? = shown[file]?.notice, shownSend.request == request, shownSend.state == .awaitingPerson {
                shown[file] = nil
            }
            return nil
        case .finished(let request, let client, let sessionTitle):
            if let later = awaitingAnswer[file], later.request != request { return nil }
            notice = .send(SendNotice(request: request, client: client, sessionTitle: sessionTitle, state: .done))
        case .cutShort(let request, let client, let sessionTitle, let how):
            if let later = awaitingAnswer[file], later.request != request { return nil }
            notice = .send(SendNotice(request: request, client: client, sessionTitle: sessionTitle, state: .cutShort(how),
                                      reason: SendNotice.cutShortReason(how, title: sessionTitle)))
        }
        return show(notice, on: file, hold: noticeHold * (Self.explains(notice) ? 3 : 1))
    }

    /// Takes a notice down if it is still the one `id` posted, on whichever file a rename moved it to.
    /// A send still in its grace comes back when a notice that covered it goes, so Don't send is
    /// never lost behind a Copied, and so does a session still waiting on the person.
    mutating func expire(_ id: Int) {
        guard let file = shown.first(where: { $0.value.id == id })?.key else { return }
        shown[file] = nil
        if let send = awaitingAnswer[file], send.state == .inGrace { _ = show(.send(send), on: file, hold: nil) }
        else if let send = awaitingPerson[file] { _ = show(.send(send), on: file, hold: nil) }
    }

    /// The file was renamed: what its card says, and a send still waiting for its answer, follow it.
    mutating func rename(from old: ScreenshotKey, to new: ScreenshotKey) {
        if let notice = shown.removeValue(forKey: old) { shown[new] = notice }
        if let send = awaitingAnswer.removeValue(forKey: old) { awaitingAnswer[new] = send }
        if let send = awaitingPerson.removeValue(forKey: old) { awaitingPerson[new] = send }
    }

    func notice(on file: ScreenshotKey) -> Notice? { shown[file]?.notice }

    /// The session list named `session`: every shown notice from it that has no name yet says it, in
    /// place, so the notice neither comes up again nor starts over.
    mutating func name(_ sender: String, of session: AgentAddress) {
        for (file, current) in shown {
            guard case .shown(var what) = current.notice, what.session == session, what.sender == nil else { continue }
            what.sender = sender
            shown[file] = (current.id, .shown(what))
        }
    }

    func awaitsAnswer(on files: some Sequence<ScreenshotKey>) -> Bool {
        files.contains { awaitingAnswer[$0] != nil }
    }

    private mutating func show(_ notice: Notice, on file: ScreenshotKey, hold: TimeInterval?) -> Posted {
        lastID += 1
        shown[file] = (lastID, notice)
        return Posted(id: lastID, hold: hold)
    }

    /// A notice with a sentence to read and act on.
    private static func explains(_ notice: Notice) -> Bool {
        switch notice {
        case .copied, .shown: return false
        case .notCopied, .notSaved: return true
        case .send(let send): return explains(send)
        }
    }

    private static func explains(_ notice: SendNotice) -> Bool {
        explains(notice.state) || (notice.state == .sent && notice.reason != nil)
    }

    private static func explains(_ state: SendNotice.State) -> Bool { state != .inGrace && state != .sending && state != .sent && state != .done }
}
