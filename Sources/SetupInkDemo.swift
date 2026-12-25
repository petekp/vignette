import Foundation

/// What the live ink page shows when it appears, as steps at times from then. Pure, so a test can
/// play it without a window. The title writes itself. Then a hand holds live ink's keys, drags a box
/// round them, types a comment and sends it to a Claude Code session, which makes them bigger.
enum SetupInkDemo {
    enum Beat: Equatable {
        /// Writes stroke `index` of the title, over `SetupInkDemo.writing[index]`.
        case write(Int)
        /// The page's words come in, once the title is written.
        case showWords
        /// The hand holds live ink's keys, or lets go.
        case chord(down: Bool)
        /// The pointer comes in to the corner the box starts from, over `reaching`.
        case reach
        /// The pointer presses and drags the box, over `dragging`. Its end drops the pin and opens the note.
        case drag
        /// The note's words, as typed so far.
        case type(String)
        /// Tab: the note's target moves to the next in its list.
        case nextTarget
        /// Return.
        case send
        /// The session has the note: the pin and the note leave.
        case leave
        /// The session's change: the page's keys grow.
        case growKeys
    }

    struct Step: Equatable {
        let at: TimeInterval
        let beat: Beat
    }

    static let writing: [TimeInterval] = [1.15, 0.2, 1.2]
    /// The hand's pause after each stroke of the title but the last, before the next.
    static let writingPauses: [TimeInterval] = [0.12, 0.16]
    /// When each stroke of the title starts, from the first stroke's start.
    static let writingStarts: [TimeInterval] = [0, writing[0] + writingPauses[0], writing[0] + writingPauses[0] + writing[1] + writingPauses[1]]
    static let reaching: TimeInterval = 0.6
    static let dragging: TimeInterval = 0.75
    static let words = "make these keys bigger"
    /// How long the keys take to grow, at full motion: slowly, so it reads as the session's work.
    static let growing: TimeInterval = 1.4

    static let steps: [Step] = {
        var steps: [Step] = []
        var at: TimeInterval = 0.65
        func add(_ beat: Beat, after gap: TimeInterval = 0) {
            at += gap
            steps.append(Step(at: at, beat: beat))
        }
        add(.write(0))
        add(.write(1), after: writing[0] + writingPauses[0])
        add(.write(2), after: writing[1] + writingPauses[1])
        add(.showWords, after: writing[2] + 0.35)
        add(.chord(down: true), after: 0.9)
        add(.reach, after: 0.15)
        add(.drag, after: reaching + 0.1)
        at += dragging + 0.45
        for count in 1...words.count { add(.type(String(words.prefix(count))), after: 0.055) }
        add(.chord(down: false), after: 0.25)
        add(.nextTarget, after: 0.35)
        add(.nextTarget, after: 0.6)
        add(.send, after: 0.7)
        add(.leave, after: 0.35)
        add(.growKeys, after: 0.45)
        return steps
    }()
}
