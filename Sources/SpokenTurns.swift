import Foundation

/// Which pin each word heard goes to: the one the comment field was on when the word began. A pure
/// value, on the clock the words' times count on, from when listening began.
struct SpokenTurns: Equatable {
    private struct Turn: Equatable {
        var pin: Mark.ID?
        let from: TimeInterval
        let isCarriedOver: Bool
    }

    private var turns: [Turn] = []

    /// No pin has had the field since listening began, so what was said waits for the first.
    var isEmpty: Bool { turns.isEmpty }

    /// The pins that take what was said.
    var takers: Set<Mark.ID> { Set(turns.compactMap(\.pin)) }

    /// The field went to `pin` at `time`, or, with nil, closed or went to a pin that takes no words. The
    /// first turn takes what was said before it. It is `carriedOver` when the field is still where an earlier
    /// listening left it.
    mutating func turn(to pin: Mark.ID?, at time: TimeInterval, carriedOver: Bool = false) {
        turns.append(Turn(pin: pin, from: turns.isEmpty ? 0 : time, isCarriedOver: carriedOver))
    }

    /// What was said on `pin` so far goes to no pin: the person deleted it.
    mutating func forget(_ pin: Mark.ID) {
        for index in turns.indices where turns[index].pin == pin { turns[index].pin = nil }
    }

    /// What was said on each pin, for every pin that took words. Words that have no times yet all go to the first pin
    /// the field went to during this listening.
    func texts(of words: [SpokenWord]) -> [Mark.ID: String] {
        var texts: [Mark.ID: String] = Dictionary(turns.compactMap { turn in turn.pin.map { ($0, "") } }, uniquingKeysWith: { first, _ in first })
        let haveTimes = words.contains { $0.start > 0 || $0.duration > 0 }
        let turnWithoutTimes = turns.first { !$0.isCarriedOver } ?? turns.first
        for word in words {
            let turn = haveTimes ? turns.last { $0.from <= max(word.start, 0) } : turnWithoutTimes
            guard let pin = turn?.pin else { continue }
            texts[pin, default: ""] += (texts[pin]?.isEmpty == false ? " " : "") + word.text
        }
        return texts
    }
}
