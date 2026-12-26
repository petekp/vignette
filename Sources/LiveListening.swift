import Foundation
import QuartzCore

/// When live ink stops listening, from the chord and a time limit. Times are seconds
/// on one clock, whichever the caller uses.
struct ListeningEnd: Equatable {
    /// How long listening goes on after the chord is let go, so the end of the last word is heard.
    static let tail: TimeInterval = 0.3
    static let longest: TimeInterval = 60

    let began: TimeInterval
    private(set) var released: TimeInterval?

    init(began: TimeInterval) {
        self.began = began
    }

    /// The chord was let go.
    mutating func release(at time: TimeInterval) { released = time }

    /// The chord was pressed again to place more pins: listening goes on until it is let go again.
    mutating func pressAgain() { released = nil }

    func isOver(at time: TimeInterval) -> Bool {
        if time >= began + Self.longest { return true }
        guard let released else { return false }
        return time >= released + Self.tail
    }
}

/// Live ink listening to the person while they place pins: the microphone into a transcriber, the words
/// as they come, and the end that `ListeningEnd` decides. One listening can span several presses of
/// the chord, and its `turns` share its words out among the pins. It may start while the one before is still
/// getting its final words: it hears from the start, and its own words come from `takeTurn` on.
@MainActor
final class LiveListening {
    private let microphone = Microphone()
    private let transcriber: Transcriber
    private var end: ListeningEnd
    private var timer: Timer?
    private(set) var finishing = false
    /// Its final words are in, or it was cancelled.
    private(set) var isDone = false
    private var waitsForTurn = false
    /// Which pin each word goes to.
    var turns = SpokenTurns()
    /// It began while a Return waited for earlier words. Until a pin takes its words, they are for what comes after
    /// that Return.
    var isAfterReturn = false
    /// Whether its words may send the pins by themselves (`LiveInk.stopListening`).
    var maySend = true
    /// When listening began, the time the words' times count from.
    let began = Date()
    private var ended: Date?
    /// When the chord went down for this listening, which the log counts the first sound from.
    private let keysDown: Date
    private var soundCame = false
    private(set) var words: [SpokenWord] = []
    var onWords: (() -> Void)?
    /// The input's level, 0 to 1, a slice at a time (`Microphone.start`).
    var onLevels: (([Float]) -> Void)?
    /// The final words, once listening has ended by itself or by `finish`.
    var onFinished: (() -> Void)?
    /// It could not start, and is over.
    var onFailed: ((TranscriberFailure) -> Void)?

    var text: String { Self.text(of: words) }

    static func text(of words: [SpokenWord]) -> String { words.map(\.text).joined(separator: " ") }

    init(transcriber: Transcriber, keysDown: Date) {
        self.transcriber = transcriber
        self.keysDown = keysDown
        end = ListeningEnd(began: CACurrentMediaTime())
    }

    /// Starts listening and answers at once: the microphone starts on its own queue. With `waitsForTurn`, what it
    /// hears is recognized from `takeTurn` on, since only one recognition runs at a time.
    func start(waitsForTurn: Bool) {
        self.waitsForTurn = waitsForTurn
        transcriber.onWords = { [weak self] words in
            guard let self, !self.finishing else { return }
            self.words = words
            self.onWords?()
        }
        let onLevels: @MainActor @Sendable ([Float]) -> Void = { [weak self] levels in
            guard let self, !self.finishing else { return }
            if !self.soundCame { self.firstSound() }
            self.onLevels?(levels)
        }
        microphone.start(into: transcriber, keepingSound: waitsForTurn, onLevels: onLevels) { [weak self] failure in
            guard let self, !self.finishing else { return }
            guard let failure else {
                Log.write("[speech] listening engine=\(self.transcriber.name)")
                return
            }
            Log.write("[speech] error \(failure.detail)")
            self.finishing = true
            self.isDone = true
            self.timer?.invalidate()
            // `takeTurn` may have started its recognition meanwhile.
            self.microphone.cancel(self.transcriber)
            self.onFailed?(failure)
        }
        timer = Timer.scheduledTimer(withTimeInterval: 0.1, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.end.isOver(at: CACurrentMediaTime()) else { return }
                self.finish()
            }
        }
    }

    /// The microphone's first buffer reached the main thread: what was said before it is lost.
    private func firstSound() {
        soundCame = true
        let now = Date()
        Log.write("[speech] first audio ms=\(Int(now.timeIntervalSince(keysDown) * 1000)) listening-ms=\(Int(now.timeIntervalSince(began) * 1000))")
    }

    func released() { end.release(at: CACurrentMediaTime()) }

    func pressedAgain() { end.pressAgain() }

    /// Whether the microphone was still on at `time`.
    func heard(at time: Date) -> Bool { ended.map { time < $0 } ?? true }

    /// The recognition before this one is over, so its own starts, from the first sound kept.
    func takeTurn() {
        guard waitsForTurn else { return }
        waitsForTurn = false
        microphone.recognize(with: transcriber)
        if finishing { getFinalWords() }
    }

    /// Stops the microphone, and `words` are final once `onFinished` runs.
    func finish() {
        guard !finishing else { return }
        finishing = true
        ended = Date()
        timer?.invalidate()
        if waitsForTurn { microphone.stop {} } else { getFinalWords() }
    }

    private func getFinalWords() {
        let seconds = (ended ?? Date()).timeIntervalSince(began)
        microphone.stop { [weak self, transcriber] in
            Task { @MainActor [weak self, transcriber] in
                let words = await transcriber.finish(timeout: 2)
                guard let self, !self.isDone else { return }
                if !words.isEmpty { self.words = words }
                self.isDone = true
                Log.write("[speech] heard words=\(words.count) seconds=\(String(format: "%.1f", seconds))")
                self.onFinished?()
            }
        }
    }

    /// Stops listening and drops what was heard, and a recognition still getting its final words.
    func cancel() {
        guard !isDone else { return }
        finishing = true
        isDone = true
        timer?.invalidate()
        microphone.cancel(transcriber)
        Log.write("[speech] stopped listening")
    }
}
