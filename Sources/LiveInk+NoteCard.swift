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
        let pointScale: CGFloat
        /// The window the note was on, nil for a note of no one window, and where its ink was, in
        /// global top-left points, which a result card is captured round.
        let window: CGWindowID?
        let ink: CGRect
        /// How the window looked round the ink, which the window is compared with when the turn ends.
        let before: LiveNoteCards.Before?
    }

    /// The card for ask `id`, the message its session is sent, and the marks that leave the window with it.
    func noteCard(_ packet: LivePacket, words: String, spoken: (words: [SpokenWord], began: Date)?, about: Set<Mark.ID>, at spot: CGRect?,
                  for id: LiveAsks.Ask.ID) -> (card: NoteCard, message: String, placed: Set<Mark.ID>) {
        let pins = marks.filter { about.contains($0.id) && $0.livePin != nil }
        if !pins.isEmpty {
            let shown = pins.filter(packet.shows)
            let box = Self.askedBox(shown.isEmpty ? pins : shown, spot: nil)
            let card = NoteCard(capture: packet.capture, picture: nil, marks: [],
                                pins: LivePacket.drawingPins(shown, in: packet.frame, scale: packet.scale),
                                nextPin: (pins.compactMap(\.livePin?.number).max() ?? 0) + 1, pointScale: packet.scale,
                                window: packet.windowID, ink: box, before: LiveNoteCards.before(packet, ink: box))
            return (card, packet.sessionLine(pins: pins), Set(pins.map(\.id)))
        }
        let numbered = numberedNote(spoken, packet: packet)
        let pointer = asks.ask(id)?.spot
        let message = packet.sessionLine(note: numbered ?? words, numbered: numbered != nil, pointer: pointer)
        // The same ink the picture has, so the card holds what the session sees and what leaves the window.
        let person = asks.drawnInk(ink.filter { packet.frame.intersects($0.shapeExtent ?? .null) }, for: id)
        let note = noteMark(words, about: about, packet: packet, at: spot)
        let shapes = person.filter { about.contains($0.id) && $0.kind != .text }.compactMap(\.shapeExtent)
        let box = pointer.map { Self.askedBox([], spot: $0) }
            ?? (shapes.isEmpty ? person.compactMap(\.shapeExtent) : shapes).reduce(CGRect.null) { $0.union($1) }
        let card = NoteCard(capture: packet.capture, picture: packet.picture, marks: packet.drawingMarks(person + (note.map { [$0] } ?? [])),
                            pointScale: packet.scale, window: packet.windowID, ink: box, before: LiveNoteCards.before(packet, ink: box))
        return (card, message, Set(person.map(\.id)))
    }

    /// The person's words as a note beside the ink `about`, at the note panel's tag, `spot`, or clear
    /// of the window's text, in global top-left points. Nil for no words, and for an ask with ink none
    /// of which is left. An ask without ink, by the pointer, has an empty `about`.
    func noteMark(_ words: String, about: Set<Mark.ID>, packet: LivePacket, at spot: CGRect?) -> Mark? {
        let words = words.trimmingCharacters(in: .whitespacesAndNewlines)
        let near = marks.filter { about.contains($0.id) }.compactMap(\.shapeExtent).reduce(CGRect.null) { $0.union($1) }
        guard !words.isEmpty, !near.isNull || (about.isEmpty && spot != nil) else { return nil }
        let scene = scene(for: packet)
        return spot.map { LiveAnswerLayout.note(words, at: $0, sizes: answerSizes) }
            ?? LiveAnswerLayout.note(words, near: near, scene: scene, obstacles: LiveAnswerLayout.obstacles(in: scene), sizes: answerSizes,
                                     agent: nil)
    }
}
