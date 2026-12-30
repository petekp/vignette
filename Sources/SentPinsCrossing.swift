import CoreGraphics

/// How far a sent comment's pins have crossed from their flight's panel to their card.
struct SentPinsCrossing {
    /// What a commit of the panel takes to reach the display, in seconds, with room to spare: a busy Mac showed one 2 refreshes of 60 a second late.
    private static let arrives = 0.05
    /// How many steps go in a refresh while a card waits to move.
    private static let hurries = 2
    /// How far the card may move meanwhile, in points. A card's spring ends with a last step of a pixel, which does not show two pins.
    private static let sways: CGFloat = 0.75

    /// Where the card was as they began.
    private let began: CGPoint
    /// The steps of the `CopyCrossing` that the card's copy has taken, and the panel's.
    private var onCardsStep = 0, onPanelsStep = 0
    /// How long the panel has drawn no copy, in seconds.
    private var gone: Double = 0

    init(on card: CGPoint) { began = card }

    static func done(on card: CGPoint) -> SentPinsCrossing {
        var crossing = SentPinsCrossing(on: card)
        (crossing.onCardsStep, crossing.onPanelsStep, crossing.gone) = (CopyCrossing.steps, CopyCrossing.steps, arrives)
        return crossing
    }

    var onCard: Float { CopyCrossing(step: onCardsStep).under }
    var onPanel: Float { CopyCrossing(step: onPanelsStep).over }
    var isOnPanel: Bool { onPanelsStep < CopyCrossing.steps }
    /// The display no longer shows the panel's copy, so the card may move.
    var isOver: Bool { gone >= Self.arrives }

    /// One refresh, `time` after the last. A card that moves parts the copies, so it takes the pins whole, and the panel's copy goes a refresh later.
    mutating func step(for time: Double, card: CGPoint, isAwaited: Bool) {
        if !isOnPanel { gone += time }
        let cardMoves = hypot(card.x - began.x, card.y - began.y) > Self.sways
        if cardMoves, onCardsStep < CopyCrossing.steps {
            onCardsStep = CopyCrossing.steps
        } else {
            onCardsStep = min(onCardsStep + (isAwaited ? Self.hurries : 1), CopyCrossing.steps)
            onPanelsStep = onCardsStep
        }
    }
}
