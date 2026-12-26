import AVFoundation
import Speech

/// Apple's `SFSpeechRecognizer`, on the Mac only. It is the on-device
/// recognizer macOS 14 and 15 have; `SpeechAnalyzer` needs macOS 26.
final class AppleTranscriber: Transcriber, @unchecked Sendable {
    let name = "apple"
    private let recognizer: SFSpeechRecognizer
    /// Guards everything below it, which is reached from the audio thread (`append`), the
    /// recognizer's queue (the result handler), the microphone's queue (`begin`, and `cancel` when
    /// the microphone fails to start) and the main thread.
    private let lock = NSLock()
    private var request: SFSpeechAudioBufferRecognitionRequest?
    private var task: SFSpeechRecognitionTask?
    private var latest: [SpokenWord] = []
    private var final: [SpokenWord]?
    private var waiting: CheckedContinuation<[SpokenWord], Never>?
    private var handler: (@MainActor ([SpokenWord]) -> Void)?

    var onWords: (@MainActor ([SpokenWord]) -> Void)? {
        get { lock.withLock { handler } }
        set { lock.withLock { handler = newValue } }
    }

    /// Nil when macOS has no recognizer for `locale`.
    init?(locale: Locale = .current) {
        guard let recognizer = SFSpeechRecognizer(locale: locale) else { return nil }
        self.recognizer = recognizer
    }

    var format: AVAudioFormat {
        lock.withLock { request?.nativeAudioFormat } ?? SFSpeechAudioBufferRecognitionRequest().nativeAudioFormat
    }

    func prepare() throws {
        // Without an on-device model the request would go to Apple's servers, which speech input
        // never does.
        guard recognizer.supportsOnDeviceRecognition else {
            throw TranscriberFailure(reason: Self.noModel, detail: "no on-device model for \(recognizer.locale.identifier)")
        }
        guard recognizer.isAvailable else {
            throw TranscriberFailure(reason: "Speech recognition isn't available right now.", detail: "recognizer unavailable")
        }
    }

    func begin() {
        let request = SFSpeechAudioBufferRecognitionRequest()
        request.requiresOnDeviceRecognition = true
        request.shouldReportPartialResults = true
        request.addsPunctuation = true
        request.taskHint = .dictation
        lock.withLock {
            self.request = request
            latest = []
            final = nil
        }
        let task = recognizer.recognitionTask(with: request) { [weak self] result, error in
            self?.received(result, error: error)
        }
        lock.withLock { self.task = task }
    }

    /// For the person, when this Mac has no on-device recognizer for their language.
    static let noModel = "This Mac can't turn speech into words on its own yet."

    func append(_ buffer: AVAudioPCMBuffer) {
        lock.withLock { request }?.append(buffer)
    }

    func finish(timeout: TimeInterval) async -> [SpokenWord] {
        let request = lock.withLock { () -> SFSpeechAudioBufferRecognitionRequest? in
            defer { self.request = nil }
            return self.request
        }
        request?.endAudio()
        let words = await withCheckedContinuation { (continuation: CheckedContinuation<[SpokenWord], Never>) in
            let done: [SpokenWord]? = lock.withLock {
                if let final { return final }
                if task == nil { return latest }
                waiting = continuation
                return nil
            }
            if let done { continuation.resume(returning: done) }
            DispatchQueue.main.asyncAfter(deadline: .now() + timeout) { [weak self] in self?.giveUp() }
        }
        lock.withLock { task = nil }
        return words
    }

    func cancel() {
        let task = lock.withLock { () -> SFSpeechRecognitionTask? in
            defer { self.task = nil; self.request = nil }
            return self.task
        }
        task?.cancel()
        answer()
    }

    /// The final words are late. The recognition is cancelled, so the next one does not start beside it.
    private func giveUp() {
        let kept = lock.withLock { waiting == nil || final != nil ? nil : latest.count }
        guard let kept else { return }
        Log.write("[speech] \(name) final words late, kept \(kept) partial")
        cancel()
    }

    private func received(_ result: SFSpeechRecognitionResult?, error: Error?) {
        if let result {
            let words = result.bestTranscription.segments.map {
                SpokenWord(text: $0.substring, start: $0.timestamp, duration: $0.duration)
            }
            let handler = lock.withLock { () -> (@MainActor ([SpokenWord]) -> Void)? in
                latest = words
                if result.isFinal { final = words }
                return self.handler
            }
            if let handler { DispatchQueue.main.async { MainActor.assumeIsolated { handler(words) } } }
            if result.isFinal { answer() }
        }
        if let error {
            // "No speech detected" ends a request that heard nothing; it is not a failure.
            Log.write("[speech] \(name) ended: \((error as NSError).domain) \((error as NSError).code)")
            lock.withLock { final = final ?? latest }
            answer()
        }
    }

    /// Answers a waiting `finish` with the final words, or the latest ones when there are none.
    private func answer() {
        let (waiting, words) = lock.withLock { () -> (CheckedContinuation<[SpokenWord], Never>?, [SpokenWord]) in
            defer { self.waiting = nil }
            return (self.waiting, final ?? latest)
        }
        waiting?.resume(returning: words)
    }
}
