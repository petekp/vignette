import AppKit

/// The copies of a comment's pins that fly to its card, on a panel over each screen, and how far the display has come with them.
/// They can stand by, all but clear, while the person writes the comment.
@MainActor
struct SentPinsCopies {
    /// How many refreshes a new panel can take to show.
    private static let refreshes = 6
    /// How many of the pictures its drawings need a panel makes in each refresh before the pins take off. One is too few for many pins,
    /// whose last would make theirs in the air.
    static let sparesARefresh = 2

    private let panels: [SentPinsPanel]
    /// For how many refreshes they have been drawn.
    private var drawn = 0

    init() { panels = NSScreen.screens.map(SentPinsPanel.init) }

    var coverTheScreens: Bool { panels.map(\.frame) == NSScreen.screens.map(\.frame) }

    mutating func refreshed() { drawn += 1 }

    /// Other pins are to be drawn.
    mutating func drawAgain() { drawn = 0 }

    /// The `count` copies are to move to where their pins are now, which takes one refresh when they show already.
    mutating func willMove(_ count: Int) { drawn = min(drawn, Self.refreshes + count) }

    /// Whether the display has shown each of the `count` copies, so they can take the windows' pins' place.
    func areShown(_ count: Int) -> Bool { drawn > Self.refreshes + count + 1 }

    /// The copies' first drawings are made one a refresh.
    func hasTurn(_ place: Int) -> Bool { place < drawn }

    func show(_ strength: Float) { panels.forEach { $0.strength = max(strength, SentPinsPanel.allButClear) } }

    func place(_ look: SentPinsLook, light: CommentPinLook.Light, own: [Int], markStyle: MarkStyle) -> [PinGel] {
        panels.flatMap { $0.place(look, light: light, own: own, markStyle: markStyle) }
    }

    /// False when they have them all.
    func makeSpares() -> Bool {
        var made = false
        for panel in panels {
            for _ in 0..<Self.sparesARefresh where panel.makeSpare() { made = true }
        }
        return made
    }

    func close() {
        for panel in panels {
            panel.orderOut(nil)
            panel.close()
        }
    }
}
