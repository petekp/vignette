import AppKit

extension ThumbnailController {
    /// Dismiss on a card's question: the card closes unsent, as after Send, and a queue goes on.
    func questionDismissed(_ shot: Screenshot) {
        refreshAsks(of: shot)
        send(.questionDismissed)
    }

    /// The tab of `shot`'s card reads again whether its question is open.
    func refreshAsks(of shot: Screenshot) {
        let asks = DecisionCard.asks(at: shot.url)
        guard model.cards.contains(where: { $0.shot.url == shot.url && $0.asks != asks }) else { return }
        model.cards = model.cards.map { card in
            guard card.shot.url == shot.url else { return card }
            var card = card
            card.asks = asks
            return card
        }
    }
}
