import Foundation

/// Where a live ink note's target starts. Its facts are its own pick and `NoteFacts`: the note
/// before's target, Send's kept pick, the checkout serving the page the ink is on, and whether the
/// ink is on Herdr's window. It never reads an agent's app, and herdr's focus only on Herdr's window.
extension DestinationChoice {
    /// The live ink note's own pick, a fact the note keeps. Nil is no session: the responder.
    enum LiveNotePick: Equatable {
        /// Nobody has picked on this note yet: the target the note before it was sent to.
        case remembered(AgentDestination?)
        /// The person picked on this note.
        case byHand(AgentDestination?)
    }

    /// What a live ink note knows of where its ink is, besides its own pick and the sessions listed.
    struct NoteFacts: Equatable {
        /// When the note before was sent. With `.remembered(nil)` it stands for the responder that note
        /// went to, and is set only while that conversation is on the screen. Nil when no note went before.
        var rememberedAt: Date?
        /// Send's kept pick while it holds.
        var kept: KeptPick?
        /// The checkout of the process serving the page the ink is on, when this Mac serves it
        /// (`LivePageServer`).
        var page: Place?
        /// The ink is on the Herdr app's own window. Herdr keeps its focused pane while its window is
        /// behind, so its focus says where the person works only then.
        var onHerdr = false
    }

    /// The rule a live ink note's target starts on, as `[live-ink] note target … reason=` names it.
    enum NoteStart: String {
        /// The person picked it on this note.
        case hand
        /// The target the note before was sent to.
        case noteBefore = "note-before"
        /// Send's kept pick.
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

    static func choose(forNote candidates: Candidates, pick: LiveNotePick, facts: NoteFacts) -> Answer {
        let list = unmarked(candidates)
        let (session, reason) = start(pick, facts: facts, in: list, candidates: candidates)
        return Answer(list: list, complete: candidates.complete, decided: true, pick: session,
                      startable: candidates.startable, noteStart: reason)
    }

    /// Where a live ink note starts, and the rule that put it there. A hand pick stays while the list,
    /// or the sessions Vignette can start, has its id, or may still list it, before every client has
    /// answered; a whole list without it drops the note to the responder. Else the more recent of the
    /// note before's target and the kept pick, the newer first, each waiting while its session may still
    /// be listed: a guess never overrides a choice the person made. The note before's session is found
    /// again, even after `/clear`. Else, once every client has
    /// answered, the one session in the page's checkout, then herdr's focus on Herdr's window. A nil
    /// session leaves the note on a responder: with `noteBefore`, the one the note before went to.
    private static func start(_ pick: LiveNotePick, facts: NoteFacts, in list: [AgentDestination],
                              candidates: Candidates) -> (session: AgentDestination?, reason: NoteStart?) {
        let remembered: AgentDestination?
        switch pick {
        case .byHand(let session?):
            let found = (list + candidates.startable).first { $0.id == session.id } ?? (candidates.complete ? nil : session)
            return (found, found == nil ? nil : .hand)
        case .byHand(nil): return (nil, .hand)
        case .remembered(let session): remembered = session
        }
        let waiting = !candidates.complete
        let before = remembered.flatMap { again($0, in: list) }
        let noteBefore = (session: before, applies: remembered == nil ? facts.rememberedAt != nil : before != nil,
                          waits: waiting && remembered != nil && before == nil, reason: NoteStart.noteBefore)
        let keptSession = facts.kept.flatMap { kept in list.first { $0.id == kept.session.id } }
        let kept = (session: keptSession, applies: keptSession != nil, waits: waiting && facts.kept != nil && keptSession == nil,
                    reason: NoteStart.kept)
        let keptIsNewer = facts.kept.map { $0.sentAt > (facts.rememberedAt ?? .distantPast) } ?? false
        for recent in keptIsNewer ? [kept, noteBefore] : [noteBefore, kept] {
            if recent.applies { return (recent.session, recent.reason) }
            if recent.waits { return (nil, nil) }
        }
        // Until every client has answered, a second match may still come.
        guard !waiting else { return (nil, nil) }
        if let page = facts.page {
            let serving = list.filter { sameCheckout($0.place, page) }
            if serving.count == 1 { return (serving[0], .page) }
        }
        if facts.onHerdr, let focused = herdrFocused(in: list, herdr: candidates.herdr) { return (focused, .herdr) }
        return (nil, nil)
    }

    /// The session in herdr's focused pane, else the one session in that pane's tab, as Send marks them.
    private static func herdrFocused(in list: [AgentDestination], herdr: HerdrFocus?) -> AgentDestination? {
        guard let herdr else { return nil }
        let marked = marked(list, herdr: herdr)
        guard let focused = marked.first(where: { $0.focus == .pane }) ?? marked.first(where: { $0.focus == .tab }) else { return nil }
        return list.first { $0.id == focused.id }
    }

    /// Whether two places are one checkout: the same repository and the same worktree of it, in any
    /// subfolder. A folder with no repository is no checkout.
    static func sameCheckout(_ a: Place, _ b: Place) -> Bool {
        guard case .repository(_, let rootA?, _, let worktreeA, _) = a,
              case .repository(_, let rootB?, _, let worktreeB, _) = b else { return false }
        return rootA == rootB && worktreeA == worktreeB
    }

    /// `session` again in `list`: by its id, or, after `/clear` gave it a new id, as the one session
    /// of its agent in its project. Never by `project`, which falls back to the agent's name.
    private static func again(_ session: AgentDestination, in list: [AgentDestination]) -> AgentDestination? {
        if let same = list.first(where: { $0.id == session.id }) { return same }
        let alike = list.filter { $0.client == session.client && !$0.detail.isEmpty && $0.detail == session.detail }
        return alike.count == 1 ? alike[0] : nil
    }
}
