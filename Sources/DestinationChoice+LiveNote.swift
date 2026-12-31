import Foundation

private extension DestinationChoice.Candidates {
    var allClientsAnsweredAfresh: Bool { complete && fresh }
}

/// Where a live ink note's target starts. Its facts are its own pick and `NoteFacts`: the note
/// before's target, Send's kept pick, the checkout serving the page the ink is on, and whether the
/// ink is on Herdr's window. It never reads an agent's app, and herdr's focus only on Herdr's window.
extension DestinationChoice {
    /// The live ink note's own pick, a fact the note keeps. Nil is no session: the responder.
    enum LiveNotePick: Equatable {
        /// Nobody has picked on this note yet: the target the note before it was sent to.
        case remembered(AgentDestination?)
        case byHand(AgentDestination?)
    }

    /// What a live ink note knows of where its ink is, besides its own pick and the sessions listed.
    struct NoteFacts: Equatable {
        /// When the note before was sent. With `.remembered(nil)` it stands for the responder that note
        /// went to, and is set only while that conversation is on the screen. Nil when no note went before.
        var rememberedAt: Date?
        /// Send's kept pick while it holds.
        var kept: KeptPick?
        /// The top-level folder of the checkout whose process serves the page the ink is on, when this
        /// Mac serves it (`LivePageServer`).
        var pageCheckout: String?
        /// The ink is on the Herdr app's own window. Herdr keeps its focused pane while its window is
        /// behind, so its focus says where the person works only then.
        var onHerdr = false
        /// The session in Herdr's focused pane that the note before, on Herdr's window too, did not go to.
        /// While that pane keeps the focus, the person's pick over it holds.
        var passedOver: String?
    }

    /// The rule a live ink note's target starts on, as `[live-ink] note target … reason=` names it.
    enum NoteStart: String {
        /// The person picked it on this note.
        case hand
        /// The target the note before was sent to.
        case noteBefore = "note-before"
        case kept
        /// The one running session in the checkout serving the page.
        case page
        /// Herdr's focused pane, with the ink on Herdr's window.
        case herdr
        /// The responder of the conversation on the screen, else of the agent used last.
        case responder
        /// The session used last, since no responder can answer.
        case newest
    }

    static func noteTarget(in candidates: Candidates?, remembered: AgentDestination? = nil, handPick: LiveNotePopover.Target? = nil,
                           facts: NoteFacts = .init(), conversing: AgentClient?, responders: [LiveNotePopover.Responder])
        -> (target: LiveNotePopover.Target, reason: NoteStart, sessions: [AgentDestination]) {
        let pick: LiveNotePick = handPick.map { .byHand($0.session) } ?? .remembered(remembered)
        let answer = candidates.map { choose(forNote: $0, pick: pick, facts: facts) } ?? .nothingListed
        if let client = handPick?.responder { return (.responder(client), .hand, answer.sessions) }
        if let session = answer.pick, let reason = answer.noteStart { return (.session(session), reason, answer.sessions) }
        let answering = responders.filter(\.canPick).map(\.client)
        if let client = conversing ?? responder(among: answer.list, answering: answering) {
            let continues = answer.noteStart == .noteBefore && conversing != nil
            return (.responder(client), continues ? .noteBefore : .responder, answer.sessions)
        }
        if candidates?.allClientsAnsweredAfresh == true, let first = answer.list.first {
            return (.session(first), .newest, answer.sessions)
        }
        return (.responder(responders.first?.client ?? .claude), .responder, answer.sessions)
    }

    static func choose(forNote candidates: Candidates, pick: LiveNotePick, facts: NoteFacts) -> Answer {
        let list = unmarked(candidates)
        let (session, reason) = start(pick, facts: facts, in: list, candidates: candidates)
        return Answer(list: list, complete: candidates.complete, decided: true, pick: session,
                      startable: candidates.startable, noteStart: reason)
    }

    /// A cached list can fill the menu while a lookup by id is still running.
    /// Only fresh results can rule out a pick or establish a unique match.
    private static func start(_ pick: LiveNotePick, facts: NoteFacts, in list: [AgentDestination],
                              candidates: Candidates) -> (session: AgentDestination?, reason: NoteStart?) {
        let waiting = !candidates.allClientsAnsweredAfresh
        let remembered: AgentDestination?
        switch pick {
        case .byHand(let session?):
            let found = (list + candidates.startable).first { $0.id == session.id } ?? (waiting ? session : nil)
            return (found, found == nil ? nil : .hand)
        case .byHand(nil): return (nil, .hand)
        case .remembered(let session): remembered = session
        }
        let before = remembered.flatMap { again($0, in: list, allowReplacement: !waiting) }
        let noteBefore = (session: before, applies: remembered == nil ? facts.rememberedAt != nil : before != nil,
                          waits: waiting && remembered != nil && before == nil, reason: NoteStart.noteBefore)
        let keptSession = facts.kept.flatMap { kept in list.first { $0.id == kept.session.id } }
        let kept = (session: keptSession, applies: keptSession != nil, waits: waiting && facts.kept != nil && keptSession == nil,
                    reason: NoteStart.kept)
        let keptIsNewer = facts.kept.map { $0.sentAt > (facts.rememberedAt ?? .distantPast) } ?? false
        let continuesConversation = remembered == nil && facts.rememberedAt != nil && !keptIsNewer
        let focused = facts.onHerdr ? herdrFocused(in: list, herdr: candidates.herdr) : nil
        if facts.onHerdr, !continuesConversation {
            if let focused, focused.id != facts.passedOver { return (focused, .herdr) }
            if waiting, candidates.herdr == nil { return (nil, nil) }
        }
        for recent in keptIsNewer ? [kept, noteBefore] : [noteBefore, kept] {
            if recent.applies { return (recent.session, recent.reason) }
            if recent.waits { return (nil, nil) }
        }
        guard !waiting else { return (nil, nil) }
        if let page = facts.pageCheckout {
            let serving = list.filter { $0.checkoutFolder == page }
            if serving.count == 1 { return (serving[0], .page) }
        }
        return focused.map { ($0, .herdr) } ?? (nil, nil)
    }

    /// The session in herdr's focused pane, else the one session in that pane's tab, as Send marks them.
    static func herdrFocused(in list: [AgentDestination], herdr: HerdrFocus?) -> AgentDestination? {
        guard let herdr else { return nil }
        let marked = marked(list, herdr: herdr)
        guard let focused = marked.first(where: { $0.focus == .pane }) ?? marked.first(where: { $0.focus == .tab }) else { return nil }
        return list.first { $0.id == focused.id }
    }

    /// `session` again in `list`: by its id, or, after `/clear` gave it a new id, as the one session
    /// of its agent in its project. Never by `project`, which falls back to the agent's name.
    private static func again(_ session: AgentDestination, in list: [AgentDestination], allowReplacement: Bool) -> AgentDestination? {
        if let same = list.first(where: { $0.id == session.id }) { return same }
        guard allowReplacement else { return nil }
        let alike = list.filter { $0.client == session.client && !$0.detail.isEmpty && $0.detail == session.detail }
        return alike.count == 1 ? alike[0] : nil
    }
}
