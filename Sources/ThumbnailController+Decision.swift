import AppKit

extension ThumbnailController {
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
