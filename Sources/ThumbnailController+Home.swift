import AppKit
import SwiftUI

/// Where the picture leaving the annotator goes among lone thumbnails (`docs/rules/flights-and-presses.md`).
extension ThumbnailController {
    /// A flight on its way from the annotator to a card's slot, or past it off the screen's edge.
    struct FlightHome {
        let from: NSRect
        let to: NSRect
    }

    /// The card in the annotator, unless it was deleted or leaves with the panel once the editor has parked.
    private var comingHome: Card? { run.returnsCard ? annotating : nil }

    /// The stack lies over the annotator, and lone thumbnails under it. They go down as its window comes up behind the
    /// flight that covers it, and back up once no picture is open or in the air, so none changes sides with one.
    func setPanelLevel() {
        guard keys.presentation.mode != .hidden else { return }
        let pictureIsOut = annotatorIsUp || flights.hasFlights
        // Cards already on screen stay where they are under a flight with no window behind it.
        let staysPut = !annotatorIsUp && panel.isVisible
        let level: NSWindow.Level
        if keys.isStack || !pictureIsOut { level = .statusBar }
        else if staysPut { return }
        else { level = ThumbnailPanel.underAnnotator }
        guard panel.level != level else { return }
        panel.level = level
        guard panel.isVisible else { return }
        if level == .statusBar { flights.orderBelow(panel) }
        peels.followLevel(of: panel)
    }

    // MARK: Slots

    /// Thumbnails come up in the empty corner. One that was alone there and is in the annotator now takes an
    /// empty slot above them here. A slot added as it comes home would grow the panel in an update SwiftUI
    /// animates, and the others would jump by it.
    func comeUp(_ cards: [Card]) {
        guard let open = comingHome, !cards.contains(where: { $0.shot.key == open.shot.key }) else { return present(cards: cards) }
        present(cards: cards + [open])
        _ = model.outCards.insert(open.id)
        model.arrivals = cards.map(\.id) + [open.id]
    }

    /// The stack of `shots` comes up. A picture still in the annotator, which left the corner when it opened,
    /// is in it as the card it was, with its slot empty, so its flight home lands there. One on its way off the
    /// screen turns back to its slot.
    func presentStack(_ shots: [Screenshot]) -> [Card] {
        closeLeftSlots()
        // A notice can have brought up a card of the same file meanwhile.
        let open = comingHome, gone = leaving.values.filter { card(for: $0.card.shot) == nil }
        let cards = keptShown() + shots.filter { shownCard(of: $0) == nil }.compactMap { shot in
            ([open].compactMap { $0 } + gone.map(\.card)).first { $0.shot.key == shot.key } ?? makeCard(shot)
        }
        guard !cards.isEmpty else { return [] }
        let turnBack = gone.filter { gone in cards.contains { $0.id == gone.card.id } }
        for gone in turnBack { leaving[gone.card.id] = nil }
        present(cards: cards)
        if let open, cards.contains(where: { $0.id == open.id }) { _ = model.outCards.insert(open.id) }
        for gone in turnBack {
            _ = model.outCards.insert(gone.card.id)
            flyHome(gone.card, from: gone.flight.from, marks: flights.marks(of: gone.card.id))
        }
        return cards
    }

    /// Moves the empty slot of `card`, which is in the annotator, above the other lone thumbnails, where nothing
    /// shows it. They close up under it, and none of them moves again if the picture leaves the screen.
    func moveToTop(_ card: Card) {
        move(card, to: model.cards.count - (model.cards.contains { $0.id == card.id } ? 1 : 0))
    }

    /// Gives `card`, which is on its way home, the empty slot above the first lone thumbnail, or the first slot of
    /// the stack. Another card on its way home counts as in the corner; one in the annotator, or about to open
    /// there, does not.
    func moveBehindFront(_ card: Card) {
        let front = model.isStack ? nil : model.cards.filter { $0.id != card.id }.firstIndex { $0.shot.key != run.key }
        move(card, to: front.map { $0 + 1 } ?? 0)
    }

    private func move(_ card: Card, to index: Int) {
        var next = model.cards.filter { $0.id != card.id }
        next.insert(card, at: index)
        guard next.map(\.id) != model.cards.map(\.id) else { return }
        if !model.isStack {
            let column = model.cards.map(\.id), came = model.arrivals ?? column
            // One that was alone in the corner left the column when it opened, so the ones here came after it.
            let left = column.contains(card.id) || came.contains(card.id) ? [] : [card.id]
            model.arrivals = column.filter { !came.contains($0) } + came + left
        }
        shiftUp(to: next, entering: [], scrollsHome: true)
    }

    // MARK: Leaving the screen

    /// For a thumbnail alone in the corner as it opens, and one whose picture left the screen.
    /// Its marks stay with it, for the flight home.
    func takeOutOfPanel(_ card: Card) {
        model.cards.removeAll { $0.id == card.id }
        model.outCards.remove(card.id)
        if model.hoveredCard == card.id { model.hoveredCard = nil }
        guard model.cards.isEmpty else { return relayout() }
        visible = false
        model.squeeze.isListening = false
        panel.orderOut(nil)
        peels.stackGone()
    }

    /// A picture that closes with no notice to show on its card is done, and leaves the screen. One that makes room
    /// for the next picture in the annotator goes back to the corner, since Left and Right come back to it.
    func leavesAtOnce(_ card: Card, copied: Bool) -> Bool {
        keys.leavesOnItsOwn && !run.isActive && !copied && !showsNotice(card)
    }

    func showsNotice(_ card: Card) -> Bool { model.notices.notice(on: card.shot.key) != nil }

    /// The picture flies from the annotator off the screen's edge, level with the slot it would have had.
    func flyAway(_ card: Card) {
        // Closed during the flight out, its slot can still be under the others (see `.show`).
        if model.cards.contains(where: { $0.id == card.id }) {
            if model.isAlone(card.id) { takeOutOfPanel(card) } else { moveToTop(card) }
            if model.hoveredCard == card.id { model.hoveredCard = nil }
        }
        model.dropEndedPins(on: card.shot.key)
        areaReader.read(on: screen, layout: layout)
        flyOut(card, from: annotationFrame, levelsFirst: visible && front(besides: card) != nil, marks: homeFlightMarks(for: card),
               caption: annotatorTitle(card.shot.key))
        if visible { leaveCorner(after: ui.thumbnailSeconds) }
    }

    /// The thumbnail in the first slot, not counting `card` or another picture on its way off the screen.
    private func front(besides card: Card) -> Card? {
        model.cards.first { $0.id != card.id && leaving[$0.id] == nil }
    }

    /// Closes the slots of the pictures on their way off the screen now, as something else is about to change the column.
    /// Otherwise each closes once its picture is gone, so the close need not lay out the column before anything moves.
    func closeLeftSlots() {
        let left = Set(model.cards.map(\.id)).intersection(leaving.keys)
        guard !left.isEmpty else { return }
        model.cards.removeAll { left.contains($0.id) }
        model.outCards.subtract(left)
    }

    /// With `levelsFirst`, it crosses the edge level with that slot, above the thumbnail that has the first.
    private func flyOut(_ card: Card, from: NSRect, levelsFirst: Bool, marks: MarkLayers?, caption: TransitionLayer.Caption? = nil) {
        let slot = slotOffscreen(for: card)
        leaving[card.id] = (card, FlightHome(from: from, to: slot), levelsFirst)
        flights.fly(id: card.id, image: flightImages.image(for: card), marks: marks, caption: caption, from: from, to: slot,
                    leavingAnnotator: true, lookFrom: .annotator(ui), lookTo: .card(ui), levelsFirst: levelsFirst, on: screen, arrived: { [weak self] in
            self?.flights.end(id: card.id)
            self?.leaving[card.id] = nil
            if self?.model.cards.contains(where: { $0.id == card.id }) == true { self?.takeOutOfPanel(card) }
            card.marks?.clear()   // the card is gone for good, as `removeCards` would have it
        })
    }

    /// Past the screen's edge, level with the second slot while a thumbnail has the first, and with the first otherwise.
    private func slotOffscreen(for card: Card) -> NSRect {
        guard visible, let front = front(besides: card) else { return layout.offscreen(layout.loneCardFrame(size: card.size, area: area)) }
        return layout.offscreen(layout.cardFrame(index: 1, cards: [front.size, card.size], panelFrame: panel.frame, scroll: 0,
                                                 safeBottom: area.safeBottom))
    }

    /// The picture of `shot`, on its way off the screen, opens again: its card is back in the corner, with an empty slot.
    func takeBackLeaving(_ shot: Screenshot) {
        guard let card = leaving.values.first(where: { $0.card.shot.key == shot.key })?.card, self.card(for: shot) == nil else { return }
        leaving[card.id] = nil
        guard !model.cards.contains(where: { $0.id == card.id }) else { return }
        guard visible else { return holdPlace(alone: card) }
        _ = model.outCards.insert(card.id)
        moveToTop(card)
    }

    /// The slots moved: each flight from the annotator turns to where its slot is now, from where it is and at the
    /// speed it has.
    func turnFlightsHome() {
        for card in model.cards {
            guard let home = flightsHome[card.id], model.outCards.contains(card.id), flights.isFlying(card.id),
                  home.to != cardFrame(of: card) else { continue }
            flyHome(card, from: home.from, marks: flights.marks(of: card.id))
        }
        guard visible else { return }
        for (card, flight, levelsFirst) in leaving.values where flight.to != slotOffscreen(for: card) {
            flyOut(card, from: flight.from, levelsFirst: levelsFirst, marks: flights.marks(of: card.id))
        }
    }
}
