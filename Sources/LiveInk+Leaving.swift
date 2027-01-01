import AppKit
import QuartzCore

/// A comment sent to a session leaves for its card as soon as the card and its words are on disk, before its request is stored.
extension LiveInk {
    /// What an ask to a session sends, before it leaves.
    struct Outgoing {
        let request: String
        let pins: Set<Mark.ID>
        let since = CACurrentMediaTime()
    }

    /// The person just sent ask `id` about `marks` to a session.
    func prepareToLeave(_ marks: [Mark], for id: LiveAsks.Ask.ID) {
        let about = asks.ask(id)?.about ?? []
        let pins = Set(marks.filter { $0.livePin != nil && about.contains($0.id) }.map(\.id))
        let ready = pins.isEmpty ? nil : standingBy
        if ready != nil { standingBy = nil }
        outgoing[id] = Outgoing(request: ready?.request ?? ReplyProtocol.newID(), pins: pins)
        // Out of the pins' way before they fly.
        if !pins.isEmpty, Settings.shared.motionScale > 0 { handing[id]?.close(pace: PopoverMotion.leavingPace) }
    }

    /// The copies of the pins the person has not sent yet, drawn while the field is open, so the pins can leave right after Return.
    struct StandBy {
        /// The request they will be sent with.
        let request = ReplyProtocol.newID()
        /// Those drawn so far.
        var pins: Set<Mark.ID> = []
        var mayDraw = false
    }

    /// How long after the field opens its pins' copies are drawn, so they take no frame from its opening.
    private static let standByDelay = 0.4

    /// The field opened, moved or closed, or its pins changed.
    func standBy() {
        guard note != nil, !pins.unsent.isEmpty else {
            if let standingBy { dropReadyPins?(standingBy.request) }
            standingBy = nil
            return
        }
        guard let standingBy else {
            let made = StandBy()
            standingBy = made
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.standByDelay) { [weak self] in
                guard let self, self.standingBy?.request == made.request else { return }
                self.standingBy?.mayDraw = true
                standBy()
            }
            return
        }
        let unsent = asDrawn(pins.unsent), ids = Set(unsent.map(\.entry.id))
        guard standingBy.mayDraw, !unsent.isEmpty, ids != standingBy.pins else { return }
        if readyPins?(standingBy.request, unsent, nil) == true { self.standingBy?.pins = ids }
    }

    /// Ask `id` ended or failed with its pins where they are.
    func stayPut(_ id: LiveAsks.Ask.ID) {
        guard let sending = outgoing.removeValue(forKey: id) else { return }
        dropReadyPins?(sending.request)
    }

    /// The marks with the thinking light. Pins about to leave have none, or they would wait for it to fade.
    var pulsing: Set<Mark.ID> { outgoing.values.reduce(asks.pulsing) { $0.subtracting($1.pins) } }

    /// Sends the note to a working session through Send, with the words and where the ink is in the
    /// message, as a card: the window without the ink, with the person's ink on it and their words as
    /// a note, which is what the session is sent. The ink and the note leave the window once the card is on
    /// disk, or without pins once the request is stored, and `LiveNoteCards` waits on the session's turn.
    func share(_ packet: LivePacket, words: String, pins: [Mark], with session: AgentDestination, titled title: String, from spot: CGRect?,
               for id: LiveAsks.Ask.ID) {
        var shared: Set<Mark.ID>?
        for case .share(let about) in asks.reduce(.arrived(.packetCame, for: id)) { shared = about }
        guard let about = shared else { return }
        guard let sendNote, let sending = outgoing[id] else { return letGoOfNote(of: id) }
        let sentPins = pins.filter { about.contains($0.id) && $0.livePin != nil }
        let (card, message, person) = noteCard(packet, words: words, pins: sentPins, at: spot, for: id)
        // The window is in the packet by now, so nothing drawn from here on is in the picture.
        let flying = self.sentPins(Set(card.pins.map(\.id)))
        if flying.isEmpty { dropReadyPins?(sending.request) } else { _ = readyPins?(sending.request, flying, sending.since) }
        var hasLeft = false
        let leave = { [weak self] in
            hasLeft = true
            self?.leave(with: card, as: sending.request, ink: person, for: id)
        }
        sendNote(card, session, title, message, sending.request, leave) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let (request, reached)):
                Log.write("[live-ink] sent to a session request=\(request) marks=\(card.marks.count) pins=\(card.pins.count)")
                // A row that starts a session is remembered as the session it started, so Return on the next note does not start another.
                lastTarget?.replace(session, with: reached)
                if !hasLeft { leave() }
            case .failure(let refusal):
                let reason = "Not sent. " + refusal.reason
                if hasLeft { say(reason, besidePinsAt: flying) }
                else { failed(LiveResponder.Failure(reason: reason, detail: "send refused"), for: id) }
            }
        }
    }

    /// The pins and the note of ask `id` leave with `card`, unless the person stopped the ask meanwhile.
    private func leave(with card: NoteCard, as request: String, ink: Set<Mark.ID>, for id: LiveAsks.Ask.ID) {
        let effects = asks.reduce(.arrived(.sentToSession(ink: ink), for: id))
        if effects == [.withdraw] {
            Log.write("[live-ink] note withdrawn request=\(request)")
            DispatchQueue.main.async { self.unsendNote?(request, false) }
            return
        }
        guard !effects.isEmpty else { return }
        outgoing[id] = nil
        let shown = Set(card.pins.map(\.id))
        sendOff(shown, leavingOut: ink.subtracting(shown), with: request)
        // The note leaves with its pins, before the ask's end lets it go.
        let leaving = effects.lazy.compactMap { if case .finish(_, let how) = $0 { how } else { nil } }.first
        letGoOfNote(of: id, as: leaving)
        run(effects)
    }

    /// Says why a note whose pins had left was not sent, beside the first of them. They fly back with their words.
    private func say(_ reason: String, besidePinsAt pins: [SentPin]) {
        Log.write("[live-ink] error note not sent after its pins left: \(reason)")
        guard let point = pins.first?.mark.livePin?.tip,
              let surface = activeSurfaces().first(where: { $0.overlay.globalFrame.contains(point) }) else { return }
        surface.overlay.showNotice(reason, at: point)
        DispatchQueue.main.asyncAfter(deadline: .now() + LiveNotice.duration + 1) { [weak self] in self?.closeEmpty(fade: 0) }
    }

    typealias UnstoredNote = (request: String, ask: LiveAsks.Ask.ID)

    /// What Esc stops: an ask, or a note that has left and whose request is not stored, whose ask is over.
    enum Stoppable: Equatable {
        case ask(LiveAsks.Ask.ID)
        case note(request: String)
    }

    /// The one the person sent last, after ask `first`.
    func newestToStop(after first: LiveAsks.Ask.ID = 0) -> Stoppable? {
        let ask = asks.cancellable(sendsWait: sendsWait, after: first)
        if sendsWait, let note = unstoredNote?(), note.ask > ask ?? first { return .note(request: note.request) }
        return ask.map(Stoppable.ask)
    }

    func stop(_ stoppable: Stoppable) {
        switch stoppable {
        case .ask(let id): cancelAsk(id)
        case .note(let request):
            Log.write("[live-ink] note taken back before it was stored request=\(request)")
            unsendNote?(request, true)
        }
    }
}
