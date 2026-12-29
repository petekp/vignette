import AppKit

/// What takes the place of the note an ask was sent in: the conversation, for an ask answered on the screen and
/// for one that failed, or nothing, for one a session took.
extension LiveInk {
    /// Fades the note ask `id` was asked in, where it is, even partway through handing over. With
    /// `how`, the ask finished with no conversation up, and the note leaves as its pins do.
    func letGoOfNote(of id: LiveAsks.Ask.ID, as how: LiveMarksLayer.Finish? = nil) {
        let leave = how.map(LiveMarksLayer.popoverLeave)
        handing.removeValue(forKey: id)?.fadeAway(after: leave?.after ?? 0, over: leave?.fade)
        handingTo[id] = nil
    }

    /// The note ask `id` was sent in hands over to the conversation, with `words` as its question, which comes
    /// up in its place at `place` once the note looks as it does. `shown` runs once it is up.
    func converse(_ words: String, at place: PopoverPlace, for id: LiveAsks.Ask.ID, then shown: (() -> Void)? = nil) {
        guard let note = handing[id], let answerer = answerers[id] else { return }
        let reply = LiveAnswerLayout.conversation(words, agent: answerer.agent, answerer: answerer.name, at: place, sizes: answerSizes)
        _ = asks.reduce(.conversed(reply, for: id))
        handingTo[id] = reply.id
        note.handOver { [weak self] in
            guard let self, handingTo[id] == reply.id else { return }
            handing[id] = nil
            handingTo[id] = nil
            // The ask may have drawn it already, or redrawn it saying why it failed.
            if let say = asks.ask(id)?.say, say.id == reply.id, !marks.contains(where: { $0.id == reply.id }) {
                put([say], window: nil, for: id)
            }
            shown?()
        }
    }

    /// Ask `id`, to a session, failed with its note still up: the conversation takes the note's place first, so its
    /// row can say why under the words. Answers whether it does.
    func converseToSayWhy(_ failure: LiveResponder.Failure, for id: LiveAsks.Ask.ID) -> Bool {
        guard let ask = asks.ask(id), ask.isUnderWay, ask.toSession, ask.say == nil, let note = handing[id], let place = note.shownPlace else { return false }
        let words = note.content.field.stringValue.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty else { return false }
        converse(words, at: place, for: id) { [weak self] in
            DispatchQueue.main.async { self?.failed(failure, for: id) }
        }
        return true
    }
}
