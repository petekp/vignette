import Foundation

extension LiveInk {
    /// The pointer is on one of ask `id`'s actions, or nil when it left them: the marks it acts on
    /// stand out and the rest of that answer's findings fade, so "Header only" shows which. One that
    /// acts on every mark changes nothing.
    func point(at action: LiveAnswer.Action?, of id: LiveAsks.Ask.ID) {
        let findings = asks.ask(id)?.findings ?? []
        let all = Set(findings.joined())
        let lit = action?.marks.map { Set($0.flatMap { $0 < findings.count ? findings[$0] : [] }) } ?? all
        windows.light(lit, among: all)
    }

    /// The person answered ask `id`'s reply, with one of its actions or with words typed after Reply:
    /// the words go to the responder as a follow-up ask about the same ink, in its turn. The
    /// conversation stays where it is, with their words as its question and no answer yet, as a first
    /// ask's does, and it and the ink carry the thinking light until the next answer fills it. A turn
    /// that starts is a use of the responder, as a note sent to it is, for where the next note starts.
    func respond(_ words: String, by pick: LiveAnswerActions.Pick, to id: LiveAsks.Ask.ID) {
        Log.write("[live-ink] \(pick == .reply ? "reply typed" : "action picked") words=\(words.count) id=\(id)")
        hideDismissButton()
        point(at: nil, of: id)
        guard let answered = asks.ask(id), let said = answered.say, shownReply(of: answered) != nil,
              let agent = answerers[id]?.agent else { return }
        hideActions(of: id)
        // A new ask starts from the reply where it is now. Refused, it puts the answer back.
        guard var reply = marks.first(where: { $0.id == said.id }) else { return }
        reply.quote = words
        reply.notice = nil
        reply = LiveAnswerLayout.grown(reply, to: "", sizes: answerSizes)
        if case .success = ask(words, to: agent, following: reply, picked: pick) {
            lastTarget = LiveNotePopover.Sent(target: .responder(agent), at: Date())
        }
    }
}
