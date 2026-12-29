import AppKit
import SwiftUI

/// Where the picture leaving the annotator lands among lone thumbnails (`docs/rules/flights-and-presses.md`).
extension ThumbnailController {
    /// A flight on its way from the annotator to a card's slot.
    struct FlightHome {
        let from: NSRect
        let to: NSRect
    }

    /// The card in the annotator, unless it was deleted or leaves with the panel once the editor has parked.
    private var comingHome: Card? { run.returnsCard ? annotating : nil }

    /// Thumbnails come up in the empty corner. One that was alone there and is in the annotator now takes its
    /// empty slot behind the first of them here. A slot added as it comes home would grow the panel in an
    /// update SwiftUI animates, and the others would jump by it.
    func comeUp(_ cards: [Card]) {
        guard let open = comingHome, !cards.contains(where: { $0.shot.key == open.shot.key }) else { return present(cards: cards) }
        present(cards: Array(cards.prefix(1)) + [open] + cards.dropFirst())
        _ = model.outCards.insert(open.id)
        model.arrivals = cards.map(\.id) + [open.id]
    }

    /// The stack of `shots` comes up. A picture still in the annotator, which left the corner when it opened,
    /// is in it as the card it was, with its slot empty, so its flight home lands there.
    func presentStack(_ shots: [Screenshot]) -> [Card] {
        let open = comingHome
        let cards = keptShown() + shots.filter { shownCard(of: $0) == nil }.compactMap { $0.key == open?.shot.key ? open : makeCard($0) }
        guard !cards.isEmpty else { return [] }
        present(cards: cards)
        if let open, cards.contains(where: { $0.id == open.id }) { _ = model.outCards.insert(open.id) }
        return cards
    }

    /// A thumbnail comes up in the empty corner while a picture is flying through it off the screen: the
    /// picture turns back and lands behind the new one, as it would have a moment later.
    func turnBackLeaving() {
        guard let card = leavingAlone else { return }
        leavingAlone = nil
        guard !visible, flights.isFlying(card.id), !model.cards.contains(where: { $0.id == card.id }) else { return }
        holdPlace(alone: card)
        flyHome(card, from: annotationFrame, marks: flights.marks(of: card.id))
    }

    /// Gives `card`, which is in the annotator or on its way home, the empty slot behind the first thumbnail.
    /// Another card on its way home counts as in the corner; one in the annotator, or about to open there, does not.
    func moveBehindFront(_ card: Card) {
        let others = model.cards.filter { $0.id != card.id }
        let front = model.isStack ? nil : others.firstIndex { $0.shot.key != run.key }
        var next = others
        next.insert(card, at: front.map { $0 + 1 } ?? 0)
        guard next.map(\.id) != model.cards.map(\.id) else { return }
        if !model.isStack {
            let column = model.cards.map(\.id), came = model.arrivals ?? column
            // One that was alone in the corner left the column when it opened, so the ones here came after it.
            let left = column.contains(card.id) || came.contains(card.id) ? [] : [card.id]
            model.arrivals = column.filter { !came.contains($0) } + came + left
        }
        shiftUp(to: next, entering: [], scrollsHome: true)
    }

    /// The slots moved: each flight home turns to where its slot is now, from where it is and at the speed it has.
    func turnFlightsHome() {
        for card in model.cards {
            guard let home = flightsHome[card.id], model.outCards.contains(card.id), flights.isFlying(card.id),
                  home.to != cardFrame(of: card) else { continue }
            flyHome(card, from: home.from, marks: flights.marks(of: card.id))
        }
    }

    /// How large card `index` is drawn at rest, away from the pointer.
    func scaleAtRest(_ index: Int, among sizes: [NSSize]) -> CGFloat {
        guard sizes.indices.contains(index) else { return 1 }
        return layout.scaleBehind(rise: layout.cardSpan(index: index, cards: sizes).bottom, loneness: model.loneness)
    }

    /// The thumbnails become the stack, or the stack thumbnails: the ones behind the first change size on the
    /// column's spring where they are on screen, and at once where none is.
    func setLoneness() {
        let next: CGFloat = model.isStack ? 0 : 1
        guard model.loneness != next else { return }
        let anyOnScreen = panel.isVisible && model.cards.contains { !model.offscreen.contains($0.id) }
        guard anyOnScreen else { return withoutAnimation { $0.model.loneness = next } }
        DispatchQueue.main.async { [weak self] in
            guard let self else { return }
            withAnimation(Anim.spring(ui.relayoutDuration)) { self.model.loneness = self.model.isStack ? 0 : 1 }
            turnFlightsHome()
        }
    }
}

extension NSRect {
    func scaled(by scale: CGFloat) -> NSRect {
        insetBy(dx: width * (1 - scale) / 2, dy: height * (1 - scale) / 2)
    }
}
