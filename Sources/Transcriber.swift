import AVFoundation

/// One word heard, with when it was said, in seconds from the start of the audio.
struct SpokenWord: Equatable, Sendable {
    let text: String
    let start: TimeInterval
    let duration: TimeInterval

    var end: TimeInterval { start + duration }
}

/// Turns audio into timed words, on the Mac.
///
/// `append` is called on the audio thread. `onWords` is called on the main thread.
protocol Transcriber: AnyObject, Sendable {
    /// The engine's name, for the log.
    var name: String { get }
    /// The format `append` takes.
    var format: AVAudioFormat { get }
    /// The words so far, each time they change. Their times may be zero until `finish` answers.
    var onWords: (@MainActor ([SpokenWord]) -> Void)? { get set }
    /// Throws when the engine cannot transcribe on the Mac. Called before the microphone goes on.
    func prepare() throws
    /// Starts the recognition that `append` feeds.
    func begin()
    func append(_ buffer: AVAudioPCMBuffer)
    /// Ends the audio and answers the final words, or after `timeout` the last partial ones, with the recognition cancelled.
    func finish(timeout: TimeInterval) async -> [SpokenWord]
    func cancel()
}

struct TranscriberFailure: Error, Equatable {
    /// For the person, in Vignette's voice.
    let reason: String
    /// For the log.
    let detail: String
}

/// Audio converted to a transcriber's format as it is heard.
enum AudioFeed {
    static func convert(_ buffer: AVAudioPCMBuffer, with converter: AVAudioConverter?, to format: AVAudioFormat) -> AVAudioPCMBuffer? {
        if buffer.format == format { return buffer }
        guard let converter else { return nil }
        let capacity = AVAudioFrameCount(Double(buffer.frameLength) * format.sampleRate / buffer.format.sampleRate) + 1
        guard let out = AVAudioPCMBuffer(pcmFormat: format, frameCapacity: capacity) else { return nil }
        var given = false
        var error: NSError?
        converter.convert(to: out, error: &error) { _, status in
            if given {
                status.pointee = .noDataNow
                return nil
            }
            given = true
            status.pointee = .haveData
            return buffer
        }
        return error == nil ? out : nil
    }
}

/// The one place that picks the speech engine, so another engine replaces Apple's here.
enum SpeechEngine {
    static func make() -> Transcriber? { AppleTranscriber() }

    /// What a hold's speech goes through, or why it cannot listen. Nil with speech off in Settings.
    @MainActor
    static func forHold() -> Result<Transcriber, TranscriberFailure>? {
        guard Settings.shared.data.liveInkSpeech else { return nil }
        guard SpeechPermission.granted else {
            return .failure(TranscriberFailure(reason: LiveInk.speechNotice,
                                               detail: "not listening: the microphone or speech recognition is not allowed"))
        }
        guard let transcriber = make() else {
            return .failure(TranscriberFailure(reason: AppleTranscriber.noModel,
                                               detail: "error no recognizer for \(Locale.current.identifier)"))
        }
        return .success(transcriber)
    }
}
