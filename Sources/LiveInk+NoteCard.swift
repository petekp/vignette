import AppKit

// MARK: A note sent to a session

extension LiveInk {
    /// What a session is sent for an ask: the card it becomes, which is the window without what the
    /// person placed on it, with that as its drawing.
    struct NoteCard {
        let capture: CGImage
        /// The picture the session is sent. Nil with `pins`, which are drawn into the card's own file.
        let picture: Data?
        /// In `capture`'s pixels, with sizes in points of `pointScale`.
        let marks: [Mark]
        /// The pins the capture shows, in its pixels, and the number after the highest of the ask's.
        var pins: [Pin] = []
        var nextPin = 1
        /// Whether the pins it shows are all the ask's. The words of the others are only in the message.
        var showsEveryPin = true
        /// The ask it is sent for.
        var ask: LiveAsks.Ask.ID = 0
        let pointScale: CGFloat
        /// The window the note was on, nil for a note of no one window, and where its ink was, in
        /// global top-left points, which a result card is captured round.
        let window: CGWindowID?
        let ink: CGRect
        /// How the window looked round the ink, which the window is compared with when the turn ends.
        let before: LiveNoteCards.Before?

        /// Whether its card has all the person wrote, so that with the card on disk the pins can leave.
        var holdsEveryWord: Bool { !pins.isEmpty && showsEveryPin }
    }

    /// The card for ask `id` about `pins`, where the packet shows them, the message its session is sent, and
    /// the marks that leave the window with it.
    func noteCard(_ packet: LivePacket, words: String, pins: [Mark], at spot: CGRect?,
                  for id: LiveAsks.Ask.ID) -> (card: NoteCard, message: String, placed: Set<Mark.ID>) {
        if !pins.isEmpty {
            let shown = pins.filter(packet.shows)
            let box = Self.askedBox(shown.isEmpty ? pins : shown, spot: nil)
            let drawn = LivePacket.drawingPins(shown, in: packet.frame, scale: packet.scale)
            let card = NoteCard(capture: packet.capture, picture: nil, marks: [], pins: drawn,
                                nextPin: (pins.compactMap(\.livePin?.number).max() ?? 0) + 1, showsEveryPin: drawn.count == pins.count,
                                ask: id, pointScale: packet.scale,
                                window: packet.windowID, ink: box, before: LiveNoteCards.before(packet, ink: box))
            return (card, packet.sessionLine(pins: pins), Set(pins.map(\.id)))
        }
        let pointer = asks.ask(id)?.spot
        let marks = [noteMark(words, at: spot)].compactMap { $0.flatMap(packet.drawingNote) }
        let box = Self.askedBox([], spot: pointer)
        let card = NoteCard(capture: packet.capture, picture: packet.picture, marks: marks, ask: id, pointScale: packet.scale,
                            window: packet.windowID, ink: box, before: LiveNoteCards.before(packet, ink: box))
        return (card, packet.sessionLine(note: words, pointer: pointer), [])
    }

    /// The words of an ask without a pin, as a note at the note panel's tag, `spot`, in global top-left
    /// points. Nil for no words.
    private func noteMark(_ words: String, at spot: CGRect?) -> Mark? {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !words.isEmpty, let spot else { return nil }
        return LiveAnswerLayout.note(words, at: spot, sizes: answerSizes)
    }
}
