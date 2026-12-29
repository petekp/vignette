import AppKit
import SwiftUI

/// Where the picture leaving the annotator lands among lone thumbnails (`docs/rules/flights-and-presses.md`).
extension ThumbnailController {
    /// A flight on its way from the annotator to a card's slot.
    struct FlightHome {
        let from: NSRect
        let to: NSRect
    }

    /// Thumbnails come up in the empty corner. One that was alone there and is in the annotator now takes its
    /// empty slot behind the first of them here. A slot added as it comes home would grow the panel in an
    /// update SwiftUI animates, and the others would jump by it.
    func comeUp(_ cards: [Card], entrance: Entrance = .slide, ordersPanel: Bool = true) {
        guard let open = annotating, !cards.contains(where: { $0.shot.key == open.shot.key }) else {
            return present(cards: cards, entrance: entrance, ordersPanel: ordersPanel)
        }
        present(cards: Array(cards.prefix(1)) + [open] + cards.dropFirst(), entrance: entrance, ordersPanel: ordersPanel)
        _ = model.outCards.insert(open.id)
        model.arrivals = cards.map(\.id) + [open.id]
    }

    /// Gives `card`, which is in the annotator or on its way home, the empty slot behind the first thumbnail.
    /// Another card on its way home counts as in the corner; one in the annotator does not.
    func moveBehindFront(_ card: Card) {
        let others = model.cards.filter { $0.id != card.id }
        let front = model.isStack ? nil : others.firstIndex { $0.id != annotating?.id }
        var next = others
        next.insert(card, at: front.map { $0 + 1 } ?? 0)
        guard next.map(\.id) != model.cards.map(\.id) else { return }
        if !model.isStack {
            let column = model.cards.map(\.id), came = model.arrivals ?? column
            model.arrivals = column.filter { !came.contains($0) } + came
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
