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

    /// Lone thumbnails lie under the annotator, and the stack over it.
    func setPanelLevel() {
        let level = keys.isStack ? NSWindow.Level.statusBar : ThumbnailPanel.thumbnailsLevel
        guard keys.presentation.mode != .hidden, panel.level != level else { return }
        panel.level = level
        guard panel.isVisible else { return }
        flights.orderBelow(panel)
        peels.ready(over: panel, on: screen)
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
            if !model.isAlone(card.id) { moveToTop(card) }
            takeOutOfPanel(card)
        }
        model.dropEndedPins(on: card.shot.key)
        areaReader.read(on: screen, layout: layout)
        flyOut(card, from: annotationFrame, marks: homeFlightMarks(for: card), caption: annotatorTitle(card.shot.key))
        if visible { leaveCorner(after: ui.thumbnailSeconds) }
    }

    private func flyOut(_ card: Card, from: NSRect, marks: MarkLayers?, caption: TransitionLayer.Caption? = nil) {
        let slot = placeOffscreen(for: card, from: from)
        leaving[card.id] = (card, FlightHome(from: from, to: slot))
        flights.fly(id: card.id, image: flightImages.image(for: card), marks: marks, caption: caption, from: from, to: slot,
                    leavingAnnotator: true, lookFrom: .annotator(ui), lookTo: .card(ui), on: screen, arrived: { [weak self] in
            self?.flights.end(id: card.id)
            self?.leaving[card.id] = nil
            card.marks?.clear()   // the card is gone for good, as `removeCards` would have it
        })
    }

    /// Past the screen's edge. The picture crosses it level with the second slot while a thumbnail has the first, and
    /// otherwise makes for the first.
    private func placeOffscreen(for card: Card, from: NSRect) -> NSRect {
        guard visible, let front = model.cards.first else { return layout.offscreen(layout.loneCardFrame(size: card.size, area: area)) }
        let slot = layout.cardFrame(index: 1, cards: [front.size, card.size], panelFrame: panel.frame, scroll: 0, safeBottom: area.safeBottom)
        // The curve works with y down.
        let flipped = { (frame: NSRect) in NSRect(x: frame.minX, y: -frame.maxY, width: frame.width, height: frame.height) }
        return flipped(FlightCurve(ui: Settings.shared.motionUI)
            .aim(leaving: flipped(from), past: screen.frame.maxX, levelWith: flipped(layout.offscreen(slot))))
    }

    /// The picture of `shot`, on its way off the screen, opens again: its card is back in the corner, with an empty slot.
    func takeBackLeaving(_ shot: Screenshot) {
        guard let card = leaving.values.first(where: { $0.card.shot.key == shot.key })?.card, self.card(for: shot) == nil else { return }
        leaving[card.id] = nil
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
        for (card, flight) in leaving.values where flight.to != placeOffscreen(for: card, from: flight.from) {
            flyOut(card, from: flight.from, marks: flights.marks(of: card.id))
        }
    }
}
