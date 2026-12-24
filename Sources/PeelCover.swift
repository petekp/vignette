import Foundation

/// The sheets laid flat over the cards of one delete, until they may leave.
struct PeelCover {
    /// How many refreshes the covering sheets are given to reach the screen, once drawn, when the
    /// display does not say, and how many to be drawn at all.
    private static let coverTicks = 3
    private static let mostCoverTicks = 30

    let run: Int
    var cards: Set<UUID>
    var isDrawn = false
    var isShown = false
    /// Refreshes since the sheets were asked for, and since they were first drawn.
    var ticks = (asked: 0, drawn: 0)

    var mayLeave: Bool { isShown || ticks.drawn >= Self.coverTicks || ticks.asked >= Self.mostCoverTicks }
}
