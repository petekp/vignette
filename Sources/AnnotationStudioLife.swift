import CoreGraphics

/// The Annotation Studio's timeline: a comment's life in seconds, from the press that places its pin to the pin's
/// finish. The animated parts take the time they take in live ink, and the waits between them are the studio's.
struct AnnotationStudioLife: Equatable {
    enum Stage: String, CaseIterable, Identifiable {
        case placed, typed, sent, thinking, done
        var id: String { rawValue }
        var label: String { rawValue.capitalized }
    }

    static let words = "Make this a bit warmer"

    /// How long an area is dragged for, or 0 for a click.
    let drag: Double
    let bloom: Double
    /// The finish's own length at the motion in force.
    let finish: Double

    private static let fieldWait: Double = 0.1
    private static let beforeTyping: Double = 0.8
    private static let perLetter: Double = 0.05
    private static let beforeSending: Double = 0.5
    private static let beforeThinking: Double = 0.3
    /// Two laps of the thinking light and part of a third.
    private static let thinks: Double = 2.6
    private static let restAfter: Double = 0.6
    static let areaDrag: Double = 0.6

    var fieldOpens: Double { drag + Self.fieldWait }

    func start(of stage: Stage) -> Double {
        switch stage {
        case .placed: 0
        case .typed: fieldOpens + Self.beforeTyping
        case .sent: start(of: .typed) + Double(Self.words.count) * Self.perLetter + Self.beforeSending
        case .thinking: start(of: .sent) + Self.beforeThinking
        case .done: start(of: .thinking) + Self.thinks
        }
    }

    var length: Double { start(of: .done) + finish + Self.restAfter }

    func stage(at time: Double) -> Stage { Stage.allCases.last { start(of: $0) <= time } ?? .placed }

    /// What the comment field holds, or nil while it is closed.
    func typed(at time: Double) -> String? {
        guard time >= fieldOpens, time < start(of: .sent) else { return nil }
        return String(Self.words.prefix(max(0, Int((time - start(of: .typed)) / Self.perLetter) + 1)))
    }

    /// How far a drag has got, 0 to 1.
    func dragged(at time: Double) -> CGFloat { drag > 0 ? CommentFinish.faded(time, over: drag) : 1 }
}
