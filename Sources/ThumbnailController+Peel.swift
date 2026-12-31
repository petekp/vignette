import AppKit
import Combine
import SwiftUI

/// Deleting a card peels its picture off the stack, and undoing the Delete brings it back
/// (`docs/rules/peel.md`).
extension ThumbnailController {
    /// How far apart the badges of a resting stack are made.
    private static let badgeStep = 0.05
    /// How long a deleted card takes to fade where nothing may move, or without Metal.
    private static let fadeSeconds = 0.22

    /// Sheets run. Under Reduce Motion, or on a Mac without Metal, the cards fade in place instead.
    var peelsRun: Bool { Settings.shared.motionScale > 0 && PeelRenderer.shared != nil }

    func connectPeels() {
        // The first use builds the pipelines, which a delete must not wait for.
        DispatchQueue.global(qos: .utility).async { _ = PeelRenderer.shared }
        peels.covered = { [weak self] ids in self?.atOnce { $0.model.coverGaps(ids) } }
        peels.letGo = { [weak self] in self?.closeGaps() }
        peels.slots = { [weak self] in self?.slotPlaces() ?? [:] }
        peels.landed = { [weak self] id in
            guard let self else { return }
            atOnce { $0.show([id]) }
            if visible, let card = model.cards.first(where: { $0.id == id }) { hover(landing: card) }
        }
        peels.emptied = { [weak self] in
            guard let self else { return }
            peels.followLevel(of: panel)
            if !visible, !panel.isVisible { peels.stackGone() }
        }
        model.columnDrawn = { [weak self] moves in self?.peels.columnDrawn(moves: moves) }
        peels.fade = { [weak self] in self?.columnFade ?? PeelDrawing.unfaded }
        // Any change to the stack drops what is left to make, and the wait starts again.
        badgeWatch = model.objectWillChange.map { [weak self] _ in self?.badgesAfterRest() ?? Empty().eraseToAnyPublisher() }
            .switchToLatest().sink { [weak self] in self?.prepareBadge(of: $0) }
    }

    /// How long after a change every card has stopped: the last one's start, then twice the longest
    /// spring's duration, by when it is within a hundredth of a point.
    private var badgeRest: Double {
        ui.staggerTotalMax + 2 * max(ui.slideInDuration, ui.shiftUpDuration, ui.relayoutDuration, ui.expandDuration)
    }

    /// The cards in view whose badges a delete would have to draw, one at a time, once the stack rests.
    private func badgesAfterRest() -> AnyPublisher<UUID, Never> {
        Just(()).delay(for: .seconds(badgeRest), scheduler: DispatchQueue.main)
            .flatMap { [weak self] in (self?.cardsMissingBadges ?? []).publisher }
            .flatMap(maxPublishers: .max(1)) { Just($0).delay(for: .seconds(Self.badgeStep), scheduler: DispatchQueue.main) }
            .eraseToAnyPublisher()
    }

    private var cardsMissingBadges: [UUID] {
        guard visible, peelsRun, !peels.isRunning else { return [] }
        let shown = cardsInView
        return model.cards.filter { shown.contains($0.id) && PeelBadge.isMissing($0, size: layout.drawn($0.size), scale: screen.backingScaleFactor, ui: ui) }.map(\.id)
    }

    private func prepareBadge(of id: UUID) {
        guard visible, !peels.isRunning, let card = model.cards.first(where: { $0.id == id }) else { return }
        _ = PeelBadge.picture(of: card, size: layout.drawn(card.size), scale: screen.backingScaleFactor, ui: ui)
    }

    /// The cards are drawn again before this returns, so the change is part of the caller's transaction.
    private func atOnce(_ body: (ThumbnailController) -> Void) {
        withoutAnimation(body)
        panel.contentView?.layoutSubtreeIfNeeded()
    }

    func withoutAnimation(_ body: (ThumbnailController) -> Void) {
        var still = Transaction()
        still.disablesAnimations = true
        withTransaction(still) { body(self) }
    }

    // MARK: Deleting

    /// Takes deleted cards out of the stack and peels their pictures off it, while their places stay
    /// open. False when the cards leave another way: no Delete took them, or none of them is in view. True when
    /// the stack has none of them any more, so nothing is left to do.
    func peel(_ urls: Set<URL>, deleted: Bool) -> Bool {
        let leaving = model.cards.filter { urls.contains($0.shot.url) }
        // The folder reports a deleted file after its card has gone. Laying the column out again then
        // would start a second motion while the cards close the gap.
        if leaving.isEmpty { return visible && !model.slots.isEmpty }
        guard visible, deleted else { return false }
        let ids = Set(leaving.map(\.id)), shown = cardsInView
        let turned = peelsRun ? ids.intersection(peels.returning) : []
        let inView = leaving.filter { !turned.contains($0.id) && shown.contains($0.id) && isInSlot($0.id) }
        // A card whose sheet is on its way back, or about to be, has an empty slot already.
        guard !inView.isEmpty || !model.forming.isDisjoint(with: ids) else { return false }
        let sheets = peelsRun ? inView.compactMap(peelCard) : []
        for id in turned { _ = peels.leaveAgain(id) }
        model.holdGaps(for: ids, covered: ids.subtracting(inView.map(\.id)))
        if !peelsRun { fadeOut(Set(inView.map(\.id))) } else if !sheets.isEmpty { peels.peel(sheets, ui: ui) }
        if model.inSelectionMode {
            peels.nextFrame { [weak self] in self?.deselectMissing() }
        }
        if !peels.holdsSlots { closeGaps() }
        return true
    }

    func deselectMissing() {
        let ids = Set(model.cards.map(\.id))
        model.setSelection(model.selection.filter(ids.contains))
    }

    private func isInSlot(_ id: UUID) -> Bool {
        !model.outCards.contains(id) && !model.forming.contains(id) && !model.offscreen.contains(id)
    }

    var cardsInView: Set<UUID> {
        let top = model.scroll + model.viewport
        return Set(zip(model.slots, layout.cardSpans(slotSizes)).filter { $1.top > model.scroll && $1.bottom < top }.map(\.0.id))
    }

    /// The card as it is drawn now: its hover scale and dim, and a slide it is still on.
    private func peelCard(_ card: Card) -> PeelCard? {
        guard let index = model.slots.firstIndex(where: { $0.id == card.id }) else { return nil }
        let size = slotSizes[index], state = CardState(of: card, in: model), lift = model.drawnLift(card.id)
        var made = PeelCard(card: card, size: size, slot: place(of: pushed(slotFrame(index), of: card.id)), centre: place(of: drawnFrame(of: card)))
        made.speed.y = Double(lift.speed)
        if let view = model.cardViews.object(forKey: card.id as NSUUID), let window = view.window, view.bounds.width > 0 {
            let shown = window.convertToScreen(view.convert(view.bounds, to: nil))
            made.centre = place(of: shown)
            made.scale = Double(shown.width / size.width)
        }
        let shown = state.dimmed ? Double(ui.shownDim) : 0
        let hovered = state.showsButtons ? Double(ui.hoverDim) : 0
        let noticed: Double = switch state.notice {
        case nil, .shown: 0
        default: CardNotices.veil
        }
        let pressed = model.squeeze.drawn[card.id]?.shade ?? 0
        made.dim = 1 - (1 - shown) * (1 - hovered) * (1 - noticed) * (1 - pressed)
        made.state = state
        if state.showsButtons {
            let reach = ui.buttonSize + CardView.buttonPad * 2, frame = drawnFrame(of: card)
            made.onTrash = CGRect(x: frame.maxX - reach, y: frame.minY, width: reach, height: reach).contains(NSEvent.mouseLocation)
        }
        return made
    }

    /// Every sheet has let go: the others move into the places the deleted cards held, all in one movement.
    func closeGaps() {
        guard visible, !model.gaps.isEmpty, !peels.holdsSlots, model.gaps.allSatisfy(\.covered) else { return }
        guard !model.cards.isEmpty else { return dismiss(by: .removed) }
        let before = slotBottoms(), duration = ui.peelCloseDuration
        withoutAnimation {
            $0.model.dropGaps()
            $0.lift(from: before, over: duration)
        }
        peels.nextFrame { [weak self] in
            guard let self else { return }
            guard visible else { return settleLifts(over: duration) }
            // The card that will land under the pointer takes the hover once, as the close starts, so a
            // click or a key pressed meanwhile acts on it.
            holdHover(for: duration)
            layoutPanel(shrinkLater: true, animated: true, duration: duration) { self.model.liftLeft = .zero }
            peels.nextFrame { [weak self] in self?.hoverAtRest() }
            peels.nextFrame { [weak self] in self?.keepPictures() }
        }
    }

    /// The screens changed: the cards take their places with no motion, and no sheet stays up.
    func settlePeels() {
        model.forming.subtract(peels.returning)
        model.squeeze.coming = []
        model.unbuilt = []
        model.selectionEntrance = nil
        peels.drop()
        model.dropGaps()
        if visible, model.cards.isEmpty { dismiss(by: .removed) }
    }

    // MARK: Coming back

    /// The sheets of cards put back come in to their slots. `cards` are newest first.
    func bringBack(_ cards: [Card]) {
        let ids = Set(cards.map(\.id))
        guard peelsRun else {
            // The cards are built faded, and fade in from there on the next turn.
            DispatchQueue.main.async { [weak self] in
                withAnimation(Anim.spring(Self.fadeSeconds * Settings.shared.fadeScale)) { self?.model.faded.subtract(ids) }
            }
            return
        }
        model.squeeze.coming.formUnion(ids)
        let slots = slotPlaces(), shown = cardsInView
        let coming = cards.compactMap { card -> PeelCard? in
            guard !model.outCards.contains(card.id), let slot = slots[card.id]?.place, shown.contains(card.id) || peels.sheets.sheet(of: card.shot.key) != nil else { return nil }
            return PeelCard(card: card, size: layout.drawn(card.size), slot: slot, centre: slot)
        }
        let away = peels.bringBack(coming, ui: ui)
        model.squeeze.coming.subtract(ids.subtracting(away))
        let empty = model.forming.intersection(ids)
        guard away != empty else { return }
        withoutAnimation {
            $0.model.forming.formUnion(away)
            $0.show(empty.subtracting(away))
        }
    }

    /// The slots of `ids` draw their cards again.
    private func show(_ ids: Set<UUID>) {
        if !model.unbuilt.isDisjoint(with: ids) { model.unbuilt.subtract(ids) }
        model.squeeze.coming.subtract(ids)
        model.forming.subtract(ids)
    }

    /// The annotator takes `card` while its sheet is on the way back: the sheet goes, and the card's
    /// image comes from past the screen's edge instead.
    func stopsPeel(of card: Card) -> Bool {
        let isAboutToComeBack = model.forming.contains(card.id) && model.unbuilt.contains(card.id)
        guard peels.giveUp(card.id) || isAboutToComeBack else { return false }
        show([card.id])
        return true
    }

    /// The pictures or drawings of `keys` arrived while their sheets were in the air.
    func redrawPeels(_ keys: some Sequence<ScreenshotKey>) {
        guard peels.isBusy else { return }
        for key in keys {
            guard let card = model.cards.first(where: { $0.shot.key == key }), peels.returning.contains(card.id) else { continue }
            peels.redraw(card, size: layout.drawn(card.size), ui: ui)
        }
    }

    // MARK: Fading

    private func fadeOut(_ ids: Set<UUID>) {
        let seconds = Self.fadeSeconds * Settings.shared.fadeScale
        withAnimation(Anim.spring(seconds)) { model.faded.formUnion(ids) }
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { [weak self] in
            guard let self else { return }
            let held = ids.intersection(model.gaps.map(\.card.id))
            guard !held.isEmpty else { return }
            withoutAnimation {
                $0.model.coverGaps(held)
                $0.model.faded.subtract(held)
            }
            closeGaps()
        }
    }

    // MARK: Places

    /// Where the drawn column keeps slot `index` once it stands still.
    private func slotFrame(_ index: Int) -> NSRect {
        layout.cardFrame(index: index, cards: slotSizes, panelFrame: panel.frame, scroll: model.scroll, safeBottom: area.safeBottom)
    }

    /// Where `card` is drawn now, while a gap is held open, the column is moving or Shift holds it down.
    func drawnFrame(of card: Card) -> NSRect {
        guard let index = model.slots.firstIndex(where: { $0.id == card.id }) else { return cardFrame(of: card) }
        let slot = slotFrame(index).offsetBy(dx: 0, dy: -model.drawnLift(card.id).distance)
        return model.squeeze.drawn[card.id]?.frame(in: slot) ?? slot
    }

    /// The centre of `frame` from the top left of the stack's screen, y down.
    private func place(of frame: NSRect) -> PeelSheets.Place {
        PeelSheets.Place(Double(frame.midX - screen.frame.minX), Double(screen.frame.maxY - frame.midY))
    }

    /// `slot` as far down as Shift has its card now. The sheet over it takes every later step of the push (`PeelStage.push`).
    private func pushed(_ slot: NSRect, of card: UUID) -> NSRect {
        slot.offsetBy(dx: 0, dy: -(model.squeeze.drawn[card]?.drop ?? 0))
    }

    private func slotPlaces() -> [UUID: PeelSheets.Slot] {
        let sizes = slotSizes, panelFrame = panel.frame, layout = layout
        let places = zip(zip(model.slots, sizes), layout.cardSpans(sizes)).map { card, span in
            let slot = layout.cardFrame(card.1, bottom: span.bottom, panelFrame: panelFrame, scroll: model.scroll, safeBottom: area.safeBottom)
            return PeelSheets.Slot(place: place(of: pushed(slot, of: card.0.id)), width: slot.width)
        }
        return Dictionary(zip(model.slots.map(\.id), places)) { $1 }
    }

    /// The column moved to a new layout over `duration`: the sheets whose cards have a slot go with it.
    func followSlots(over duration: Double) {
        guard peels.isBusy else { return }
        peels.follow(slotPlaces(), over: duration)
    }

    /// Where the column's mask fades it out (`StackView.column`).
    private var columnFade: SIMD4<Double> {
        let inset = layout.inset, bottom = Double(screen.frame.maxY - panel.frame.minY - area.safeBottom)
        let top = Double(screen.frame.maxY - panel.frame.maxY + StackLayout.pinRoom)
        return SIMD4(top, top + Double(inset), bottom - Double(inset - layout.cardShadowRoom), bottom)
    }
}
