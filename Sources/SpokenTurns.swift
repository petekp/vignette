import Foundation

/// Which pin each word heard goes to: the one the comment field was on when the word began. A pure
/// value, on the clock the words' times count on, from when listening began.
struct SpokenTurns: Equatable {
    private struct Turn: Equatable {
        let pin: Mark.ID?
        let from: TimeInterval
    }

    private var turns: [Turn] = []

    /// No pin has had the field since listening began, so what was said waits for the first.
    var isEmpty: Bool { turns.isEmpty }

    /// The pins that take what was said.
    var takers: Set<Mark.ID> { Set(turns.compactMap(\.pin)) }

    /// The field went to `pin` at `time`, or, with nil, closed or went to a pin that takes no words. The
    /// first turn takes what was said before it.
    mutating func turn(to pin: Mark.ID?, at time: TimeInterval) {
        turns.append(Turn(pin: pin, from: turns.isEmpty ? 0 : time))
    }

    /// What was said on `pin` so far goes to no pin: the person deleted it.
    mutating func forget(_ pin: Mark.ID) {
        turns = turns.map { $0.pin == pin ? Turn(pin: nil, from: $0.from) : $0 }
    }

    /// What was said on each pin, for every pin that took words.
    func texts(of words: [SpokenWord]) -> [Mark.ID: String] {
        var texts: [Mark.ID: String] = Dictionary(turns.compactMap { turn in turn.pin.map { ($0, "") } }, uniquingKeysWith: { first, _ in first })
        for word in words {
            guard let turn = turns.last(where: { $0.from <= max(word.start, 0) }), let pin = turn.pin else { continue }
            texts[pin, default: ""] += (texts[pin]?.isEmpty == false ? " " : "") + word.text
        }
        return texts
    }
}
