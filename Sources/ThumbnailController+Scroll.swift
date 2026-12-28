import SwiftUI

extension ThumbnailController {
    /// How long the column stands still after the wheel moved it before the hover follows the
    /// pointer again. A mouse wheel's events, and a script's, carry no phase that says the scroll
    /// ended, so a quiet interval is the end every device gives. Chromium waits up to 100 ms after a
    /// trackpad's fingers lift for momentum to begin; this is longer, so a fling's momentum keeps
    /// the hold.
    static let wheelSettle: TimeInterval = 0.15

    /// Keeps the hover, and with it the focus, where they are while the wheel moves the column, or
    /// for `seconds`. Otherwise every card passing under the pointer takes the hover and runs its
    /// springs. With `keepsFocus`, the focus stays on a card the keys chose while the hover was held.
    func holdHover(for seconds: TimeInterval = wheelSettle, keepsFocus: Bool = false) {
        let ends = Date(timeIntervalSinceNow: seconds)
        if let hoverHold, hoverHold.isValid, hoverHold.fireDate > ends { return }
        model.holdsHover = true
        hoverHold?.invalidate()
        hoverHold = Timer.scheduledTimer(withTimeInterval: seconds, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.model.holdsHover = false
                self?.hoverAtRest(keepsFocus: keepsFocus)
            }
        }
    }

    /// The card under the pointer takes the hover, tested as `hover(landing:)` tests one card, where Shift holds it down:
    /// SwiftUI reported the cards passing under the pointer while the hover was held, and reports
    /// nothing more once the column stops.
    func hoverAtRest(keepsFocus: Bool = false) {
        guard visible else { return }
        let point = NSEvent.mouseLocation
        let overThisApp = NSApp.window(withWindowNumber: NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)) != nil
        let under = overThisApp ? layout.cardIndex(at: point, sizes: slotSizes, panelFrame: panel.frame,
                                                    scroll: model.scroll, safeBottom: area.safeBottom,
                                                    drawn: { [model] in model.squeeze.drawn[model.slots[$0].id]?.frame(in: $1) ?? $1 }) : nil
        let id = under.flatMap { model.slots[$0].index }.map { model.cards[$0].id }
        guard model.hoveredCard != id else { return }
        let focused = model.focused, isFocusFromKeys = focused != model.hoveredCard
        model.hoveredCard = id
        if keepsFocus, isFocusFromKeys { model.focused = focused }
    }

    /// Scrolls the column, on a spring, just far enough that card `index` is in view, where it is
    /// now and where it will be once the gaps of deleted cards have closed.
    func scrollToReveal(_ index: Int) {
        let slot = model.slots.firstIndex { $0.index == index } ?? index
        var target = model.scroll
        for span in [layout.cardSpan(index: slot, cards: slotSizes), layout.cardSpan(index: index, cards: cardSizes)] {
            if span.top - target > model.viewport { target = span.top - model.viewport }
            if span.bottom - target < 0 { target = span.bottom }
        }
        target = min(maxScroll, max(0, target))
        guard target != model.scroll else { return }
        withAnimation(Anim.spring(ui.relayoutDuration)) { model.scroll = target }
        followSlots(over: ui.relayoutDuration)
    }

    /// Takes cards out of the visible column. The cards above them slide down by their height,
    /// which can be more than the margin the column builds past the view, so every card whose slot
    /// passes through the view on the way stays built until the relayout is over (`StackModel.carried`).
    func removeCards(where leaves: (Card) -> Bool) {
        let sizes = cardSizes, reach = model.viewport * StackLayout.reach
        let builtTop = model.scroll + model.viewport + reach
        var bottom: CGFloat = 0, fall: CGFloat = 0
        for (card, size) in zip(model.cards, sizes) {
            if bottom < builtTop && leaves(card) { fall += size.height + layout.spacing }
            bottom += size.height + layout.spacing
        }
        let passing = layout.cards(meeting: (model.scroll - reach)...(builtTop + fall), sizes: sizes)
        let carried = Set(passing.map { model.cards[$0] }.filter { !leaves($0) }.map(\.id))
        model.carried = carried
        model.removeCards(where: leaves)
        // The cards above slide down with no scroll, which can bring cards without pictures into view.
        keepPictures()
        DispatchQueue.main.asyncAfter(deadline: .now() + 2 * ui.relayoutDuration) { [weak self] in
            guard let self, self.model.carried == carried else { return }
            self.model.carried = []
        }
    }
}
