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
/// the chord, and `SpokenTurns` shares its words out among the pins.
@MainActor
final class LiveListening {
    private let microphone = Microphone()
    private let transcriber: Transcriber
    private var end: ListeningEnd
    private var timer: Timer?
    private(set) var finishing = false
    /// When listening began, the time the words' times count from.
    let began = Date()
    /// When the chord went down for this listening, which the log counts the first sound from.
    private let keysDown: Date
    private var soundCame = false
    private(set) var words: [SpokenWord] = []
    var onWords: (([SpokenWord]) -> Void)?
    /// The input's level, 0 to 1, a slice at a time (`Microphone.start`).
    var onLevels: (([Float]) -> Void)?
    /// The final words, once listening has ended by itself or by `finish`.
    var onFinished: (([SpokenWord]) -> Void)?

    var text: String { Self.text(of: words) }

    static func text(of words: [SpokenWord]) -> String { words.map(\.text).joined(separator: " ") }

    init(transcriber: Transcriber, keysDown: Date) {
        self.transcriber = transcriber
        self.keysDown = keysDown
        end = ListeningEnd(began: CACurrentMediaTime())
    }

    /// Starts listening and answers at once: the microphone starts on its own queue. `failed` runs on
    /// the main thread when it could not start, and listening is over then.
    func start(failed: @escaping @MainActor @Sendable (TranscriberFailure) -> Void) {
        transcriber.onWords = { [weak self] words in
            guard let self, !self.finishing else { return }
            self.words = words
            self.onWords?(words)
        }
        let onLevels: @MainActor @Sendable ([Float]) -> Void = { [weak self] levels in
            guard let self, !self.finishing else { return }
            if !self.soundCame { self.firstSound() }
            self.onLevels?(levels)
        }
        microphone.start(into: transcriber, onLevels: onLevels) { [weak self] failure in
            guard let self, !self.finishing else { return }
            guard let failure else {
                Log.write("[speech] listening engine=\(self.transcriber.name)")
                return
            }
            self.finishing = true
            self.timer?.invalidate()
            failed(failure)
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

    /// The chord went down again once this listening was finishing: that hold waits for its words.
    private(set) var pressedWhileFinishing = false

    func pressedAgain() {
        if finishing { pressedWhileFinishing = true }
        end.pressAgain()
    }

    /// Ends as `finish` does, and drops a `pressedAgain` that came while it was finishing.
    func finishForGood() {
        pressedWhileFinishing = false
        finish()
    }

    /// Stops the microphone and answers the final words through `onFinished`.
    func finish() {
        guard !finishing else { return }
        finishing = true
        timer?.invalidate()
        let seconds = Date().timeIntervalSince(began)
        microphone.stop { [weak self, transcriber] in
            Task { @MainActor [weak self, transcriber] in
                let words = await transcriber.finish(timeout: 2)
                guard let self else { return }
                self.words = words
                Log.write("[speech] heard words=\(words.count) seconds=\(String(format: "%.1f", seconds))")
                self.onFinished?(words)
            }
        }
    }

    /// Stops listening and drops what was heard.
    func cancel() {
        guard !finishing else { return }
        finishing = true
        timer?.invalidate()
        microphone.stop { [transcriber] in transcriber.cancel() }
        Log.write("[speech] stopped listening")
    }
}
