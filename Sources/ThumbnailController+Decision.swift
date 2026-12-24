import AppKit

extension ThumbnailController {
    /// The tab of `shot`'s card reads again whether its question is open.
    func refreshAsks(of shot: Screenshot) {
        setCards(of: shot, \.asks, to: DecisionCard.asks(at: shot.url))
    }
}
