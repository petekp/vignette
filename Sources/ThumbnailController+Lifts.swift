import AppKit
import SwiftUI

extension ThumbnailController {
    /// The bottom of each slot, up from the bottom of the column.
    func slotBottoms() -> [UUID: CGFloat] {
        var bottoms: [UUID: CGFloat] = [:], bottom: CGFloat = 0
        for (slot, size) in zip(model.slots, slotSizes) {
            bottoms[slot.id] = bottom
            bottom += size.height + layout.spacing
        }
        return bottoms
    }

    /// Lifts the cards whose slots were at `before` back there, in the update that moved them. The empty slot of a
    /// card in the annotator or in flight goes at once to where the flight lands.
    func lift(from before: [UUID: CGFloat], over duration: Double) {
        let now = slotBottoms(), lifts = before.reduce(into: [UUID: CGFloat]()) { lifts, was in
            if !model.outCards.contains(was.key), let bottom = now[was.key], abs(bottom - was.value) > 0.5 { lifts[was.key] = bottom - was.value }
        }
        model.addLifts(lifts, over: duration)
    }

    /// The lifts spring to nothing on the next turn, or once no sent pins cross to a card. `first` runs before the spring
    /// starts, unless the column was dismissed meanwhile, and `alongside` inside it.
    func springLifts(over duration: Double, first: @escaping () -> Void = {}, alongside: @escaping () -> Void = {}) {
        DispatchQueue.main.async { [weak self] in
            self?.pinsHold.whenClear { [weak self] in
                guard let self else { return }
                if visible { first() }
                withAnimation(Anim.spring(duration)) {
                    self.model.liftLeft = .zero
                    alongside()
                }
                followSlots(over: duration)
            }
        }
    }

    func settleLifts(over duration: Double) {
        withAnimation(Anim.spring(duration)) { model.liftLeft = .zero }
    }

    /// One card joining a visible column. The others shift up on `ui.shiftUpDuration`'s spring, and
    /// the card slides in as a lone thumbnail does once its slot is clear (`CardView.insertLead`).
    /// The layout changes in one update with no animation, the panel's growth included, and every
    /// card that was there is lifted back to where it was drawn; the lifts spring to 0 on the next
    /// turn. Animated as a layout change instead, the panel's top edge moved at once while the
    /// column's height sprang, so the cards jumped half a slot in one frame and the new card rode
    /// the column's motion.
    func shiftUp(for card: Card) { shiftUp(to: [card] + model.cards, entering: [card.id], scrollsHome: true) }

    /// `entering` join the column as `next`; with `scrollsHome` the column drops back from its scroll too.
    func shiftUp(to next: [Card], entering ids: [UUID], scrollsHome: Bool) {
        let before = slotBottoms().mapValues { $0 - (scrollsHome ? model.scroll : 0) }
        layoutPanel(shrinkLater: false, animated: false, followsSlots: false) {
            model.slidingOut = false
            model.offscreen.formUnion(ids)
            model.entering = ids.count == 1 ? ids[0] : nil
            model.fillGaps(with: next)
            if scrollsHome { model.scroll = 0 }
            lift(from: before, over: ui.shiftUpDuration)
        }
        orderPanelIn()
        springLifts(over: ui.shiftUpDuration, first: { [weak self] in if self?.steppedAside == false { self?.model.offscreen.subtract(ids) } }) { [weak self] in
            // The oldest card leaves the top with its transition, once the column is moving.
            guard let self else { return }
            if self.removeOverflow() { self.relayout() }
            // The card's slide reads `entering` when it starts, with this.
            DispatchQueue.main.asyncAfter(deadline: .now() + ui.shiftUpDuration) { [weak self] in
                guard let self, let entering = model.entering, ids.contains(entering) else { return }
                model.entering = nil
            }
        }
    }

    /// Cards of files put back in the folder come back to the open stack where they were in
    /// `column`, on `shiftUp`'s motion (`docs/rules/undo-timeline.md`), or with `peeled` as sheets,
    /// which undoing a Delete brings back (`docs/rules/peel.md`).
    func putBack(_ shots: [Screenshot], in column: [ScreenshotKey], peeled: Bool) {
        guard visible, model.isStack else { return }
        let held = Dictionary(model.gaps.map { ($0.card.shot.key, $0.card.id) }, uniquingKeysWith: { first, _ in first })
        let returning = shots.filter { card(for: $0) == nil }.compactMap { makeCard($0, id: held[$0.key] ?? UUID()) }
        guard !returning.isEmpty else { return }
        var next = model.cards
        for card in returning { next.insert(card, at: UndoTimeline.place(of: card.shot.key, in: column, among: next.map(\.shot.key))) }
        let ids = Set(returning.map(\.id))
        dismissGeneration += 1
        sweep.end()
        Log.write("[stack] put back cards=\(ids.count)")
        if peeled { return reopen(ids, in: next) }
        shiftUp(to: next, entering: returning.map(\.id), scrollsHome: false)
        keepPictures()
        if ids.count > 1 || model.inSelectionMode { select(only: ids) }
        focus(newestOf: ids)
        layoutPanel(shrinkLater: true, animated: true)
        revealFocused()
    }

    /// The places of `ids` open in one frame. The next one starts the motion and brings the cards back, and
    /// the ones after select and build them, so no frame holds the work of two.
    private func reopen(_ ids: Set<UUID>, in next: [Card]) {
        let before = slotBottoms(), duration = ui.peelRoomDuration
        let empty = ids.subtracting(model.gaps.filter { !$0.covered }.map(\.card.id))
        layoutPanel(shrinkLater: false, animated: false, followsSlots: false) {
            if peelsRun {
                model.forming.formUnion(empty)
                model.unbuilt.formUnion(empty)
            } else {
                model.faded.formUnion(ids)
            }
            model.fillGaps(with: next)
            lift(from: before, over: duration)
        }
        peels.nextFrame { [weak self] in
            guard let self else { return }
            guard visible else { return settleLifts(over: duration) }
            layoutPanel(shrinkLater: true, animated: true, duration: duration) {
                self.model.liftLeft = .zero
                self.focus(newestOf: ids)
                _ = self.removeOverflow()
            }
            revealFocused()
            bringBack(model.cards.filter { ids.contains($0.id) })
            // The sheet that just turned round may have been the last to hold the other gaps open.
            closeGaps()
            let selects = ids.count > 1 || model.inSelectionMode
            guard selects else { return build(ids) }
            peels.nextFrame { [weak self] in
                guard let self, visible else { return }
                widenForStrip()
                peels.nextFrame { [weak self] in
                    guard let self, visible else { return }
                    model.selectionEntrance = .init(cards: cardsInView)
                    layoutPanel(shrinkLater: true, animated: true, duration: duration) { self.select(only: ids) }
                    showSelection()
                    build(ids)
                }
            }
        }
    }

    /// The rest of a new selection, a piece in each frame: the cards out of view, the strip's rows, and the strip.
    private func showSelection() {
        let rows = Config.stripRows.count
        let steps: [(inout StackModel.SelectionEntrance, StackModel) -> Void] = [
            { $0.cards = Set($1.cards.map(\.id)) }, { entrance, _ in entrance.rows = rows / 2 }, { entrance, _ in entrance.rows = rows }
        ]
        for step in steps {
            peels.nextFrame { [weak self] in
                guard let self, var entrance = model.selectionEntrance else { return }
                step(&entrance, model)
                withoutAnimation { $0.model.selectionEntrance = entrance }
            }
        }
        peels.nextFrame { [weak self] in
            guard let self, model.selectionEntrance != nil else { return }
            withAnimation(Anim.spring(0.15 * Settings.shared.motionScale)) { self.model.selectionEntrance = nil }
        }
    }

    /// Builds the cards of `ids`, one in each frame from the next.
    private func build(_ ids: Set<UUID>) {
        peels.nextFrame { [weak self] in
            guard let self else { return }
            guard let next = model.cards.first(where: { ids.contains($0.id) && self.model.unbuilt.contains($0.id) }) else {
                if !model.unbuilt.isDisjoint(with: ids) { model.unbuilt.subtract(ids) }
                return keepPictures()
            }
            withoutAnimation { $0.model.unbuilt.remove(next.id) }
            build(ids)
        }
    }

    private func select(only ids: Set<UUID>) { model.setSelection(model.cards.map(\.id).reversed().filter(ids.contains)) }

    private func focus(newestOf ids: Set<UUID>) {
        if let newest = model.cards.first(where: { ids.contains($0.id) }) { model.focused = newest.id }
    }
}
