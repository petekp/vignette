import CoreGraphics

/// How far a sent comment's pins have crossed from their flight's panel to their card.
struct SentPinsCrossing {
    /// What a commit of the panel takes to reach the display, in seconds, with room to spare: a busy Mac showed one 2 refreshes of 60 a second late.
    private static let arrives = 0.05
    /// How many steps go in a refresh while a card waits to move.
    private static let hurries = 2
    /// How far apart the copies may show meanwhile, in points. A little more than where they began, so a card's last swings don't cut it short.
    private static let sways: CGFloat = 1.5

    /// The steps of the `CopyCrossing` that the card's copy has taken, and the panel's.
    private var onCardsStep = 0, onPanelsStep = 0
    /// How long the panel has drawn no copy, in seconds.
    private var gone: Double = 0

    static var done: SentPinsCrossing {
        var crossing = SentPinsCrossing()
        (crossing.onCardsStep, crossing.onPanelsStep, crossing.gone) = (CopyCrossing.steps, CopyCrossing.steps, arrives)
        return crossing
    }

    var onCard: Float { CopyCrossing(step: onCardsStep).under }
    var onPanel: Float { CopyCrossing(step: onPanelsStep).over }
    var isOnPanel: Bool { onPanelsStep < CopyCrossing.steps }
    /// The display no longer shows the panel's copy, so the card may move.
    var isOver: Bool { gone >= Self.arrives }

    /// One refresh, `time` after the last. `apart` is how far apart the display may show the copies. A card that moves fast parts the copies, so it takes the pins whole, and the panel's copy goes a refresh later.
    mutating func step(for time: Double, apart: CGFloat, isAwaited: Bool) {
        if !isOnPanel { gone += time }
        if apart > Self.sways, onCardsStep < CopyCrossing.steps {
            onCardsStep = CopyCrossing.steps
        } else {
            onCardsStep = min(onCardsStep + (isAwaited ? Self.hurries : 1), CopyCrossing.steps)
            onPanelsStep = onCardsStep
        }
    }
}
