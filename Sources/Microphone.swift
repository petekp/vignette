import AppKit
import AudioToolbox
import AVFoundation
import CoreAudio
import Speech

/// The microphone, while speech input listens: it starts the transcriber, hands it each buffer in
/// the transcriber's format, and reports how loud the input is, which the note's waveform shows.
/// macOS shows its microphone dot in the menu bar for exactly as long as this runs.
///
/// Starting the transcriber and the engine took 80 to 165 ms on an M4 Max, and on the
/// main thread it held back the pointer field and the first press. So both start on one queue shared by
/// every microphone, which takes starts and stops in order: a stop sent while a start is under way
/// turns the microphone off once it is on, and only then lets the transcriber end, and one
/// listening's stop is done before the next one's start.
///
/// A microphone can run while the recognition before its own still finishes: its sound is kept (`KeptSound`)
/// until `recognize`.
final class Microphone: @unchecked Sendable {
    /// Each engine and its `running` are touched only on this queue.
    private static let queue = DispatchQueue(label: "vignette.microphone", qos: .userInitiated)
    private var engine = AVAudioEngine()
    private var running = false
    private let sound = KeptSound()

    /// Starts the microphone into the transcriber, and answers on the main thread: nil once
    /// it runs, or why it could not. The recognition starts too, or with `keepingSound` at `recognize`. `onLevels` gets the input's level, 0 to 1, one for each
    /// `VoiceLevels.step` of input, a buffer's worth at a time on the main thread.
    func start(into transcriber: Transcriber, keepingSound: Bool, onLevels: @escaping @MainActor @Sendable ([Float]) -> Void,
               answer: @escaping @MainActor @Sendable (TranscriberFailure?) -> Void) {
        let report: @Sendable ([Float]) -> Void = { levels in
            DispatchQueue.main.async { MainActor.assumeIsolated { onLevels(levels) } }
        }
        Self.queue.async { [self] in
            let failure = begin(transcriber, keepingSound: keepingSound, report: report)
            DispatchQueue.main.async { MainActor.assumeIsolated { answer(failure) } }
        }
    }

    /// Starts the recognition, from the first sound this microphone heard.
    func recognize(with transcriber: Transcriber) {
        Self.queue.async { [self] in
            transcriber.begin()
            sound.pass(to: transcriber)
        }
    }

    private func begin(_ transcriber: Transcriber, keepingSound: Bool, report: @escaping @Sendable ([Float]) -> Void) -> TranscriberFailure? {
        do {
            try transcriber.prepare()
        } catch {
            return error as? TranscriberFailure ?? TranscriberFailure(reason: "Vignette couldn't start listening.", detail: "\(error)")
        }
        if !keepingSound {
            transcriber.begin()
            sound.pass(to: transcriber)
        }
        let (failure, pointed) = run(transcriber, report: report, choosing: true)
        guard let failure else { return nil }
        guard pointed else {
            transcriber.cancel()
            return failure
        }
        Log.write("[speech] microphone default: the chosen device did not start, retrying on the default input: \(failure.detail)")
        engine = AVAudioEngine()
        let retry = run(transcriber, report: report, choosing: false).failure
        if retry != nil { transcriber.cancel() }
        return retry
    }

    /// Taps the engine's input into the transcriber and starts the engine. `pointed` says the input was
    /// pointed at a device other than the default, which a retry on a fresh engine undoes.
    private func run(_ transcriber: Transcriber, report: @escaping @Sendable ([Float]) -> Void,
                     choosing: Bool) -> (failure: TranscriberFailure?, pointed: Bool) {
        let input = engine.inputNode
        let pointed = choosing && pointInput(at: MicrophoneChoice.current())
        let format = input.outputFormat(forBus: 0)
        guard format.sampleRate > 0 else {
            return (TranscriberFailure(reason: "Vignette couldn't find a microphone.", detail: "input has no format"), pointed)
        }
        let target = transcriber.format
        let converter = AVAudioConverter(from: format, to: target)
        input.installTap(onBus: 0, bufferSize: AVAudioFrameCount(format.sampleRate / 10), format: format) { [sound] buffer, _ in
            if let converted = AudioFeed.convert(buffer, with: converter, to: target) { sound.append(converted) }
            report(Self.levels(of: buffer))
        }
        engine.prepare()
        do {
            try engine.start()
        } catch {
            input.removeTap(onBus: 0)
            return (TranscriberFailure(reason: "Vignette couldn't start the microphone.", detail: "\(error)"), pointed)
        }
        running = true
        return (nil, pointed)
    }

    /// Points the engine's input at the device `MicrophoneChoice` picks, before its format is read. The
    /// input node is an audio unit, and `kAudioOutputUnitProperty_CurrentDevice` is how a unit takes
    /// a device other than the system default. Answers whether the input now differs from the default;
    /// any failure leaves the default input, and says why.
    private func pointInput(at choice: MicrophoneChoice.Choice?) -> Bool {
        guard let choice else {
            Log.write("[speech] microphone default: devices unreadable")
            return false
        }
        guard choice.replacesDefault else {
            Log.write("[speech] microphone rule=\(choice.rule.rawValue) device=default")
            return false
        }
        guard let unit = engine.inputNode.audioUnit else {
            Log.write("[speech] microphone default: input has no audio unit")
            return false
        }
        var device = choice.device
        let status = AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0,
                                          &device, UInt32(MemoryLayout<AudioDeviceID>.size))
        guard status == noErr else {
            Log.write("[speech] microphone default: could not set the device status=\(status)")
            return false
        }
        Log.write("[speech] microphone rule=\(choice.rule.rawValue) device=built-in")
        return true
    }

    /// Turns the microphone off, after any start still under way, then runs `then` on the main thread.
    func stop(then: @escaping @MainActor @Sendable () -> Void) {
        Self.queue.async { [self] in
            turnOff()
            DispatchQueue.main.async { MainActor.assumeIsolated { then() } }
        }
    }

    /// Turns the microphone off and cancels the transcriber, before the next recognition on this queue starts.
    func cancel(_ transcriber: Transcriber) {
        Self.queue.async { [self] in
            turnOff()
            transcriber.cancel()
        }
    }

    private func turnOff() {
        guard running else { return }
        engine.inputNode.removeTap(onBus: 0)
        engine.stop()
        running = false
    }

    static func levels(of buffer: AVAudioPCMBuffer) -> [Float] {
        guard let samples = buffer.floatChannelData?[0], buffer.frameLength > 0 else { return [] }
        let count = Int(buffer.frameLength)
        let slice = max(1, Int(buffer.format.sampleRate * VoiceLevels.step))
        return stride(from: 0, to: count, by: slice).map { start in
            let end = min(start + slice, count)
            var sum: Float = 0
            for i in start..<end { sum += samples[i] * samples[i] }
            return VoiceLevels.level(rms: (sum / Float(end - start)).squareRoot())
        }
    }
}

/// The sound on its way from a microphone to its transcriber: kept, in order, until `pass`, and passed on as it comes after.
final class KeptSound: @unchecked Sendable {
    /// Up to 16 s of what Apple's recognizer takes, 16 kHz at 16 bits. Sound past it is dropped.
    static let mostBytes = 512_000
    private let lock = NSLock()
    private var kept: [AVAudioPCMBuffer] = []
    private var bytes = 0
    private var transcriber: Transcriber?

    /// Called on the audio thread.
    func append(_ buffer: AVAudioPCMBuffer) {
        lock.withLock {
            if let transcriber { return transcriber.append(buffer) }
            let size = Int(buffer.frameLength * buffer.format.streamDescription.pointee.mBytesPerFrame)
            guard bytes + size <= Self.mostBytes else { return }
            kept.append(buffer)
            bytes += size
        }
    }

    func pass(to transcriber: Transcriber) {
        lock.withLock {
            kept.forEach(transcriber.append)
            kept = []
            self.transcriber = transcriber
        }
    }
}

/// The two permissions speech input needs, the microphone's and speech recognition's. Only Settings'
/// speech switch, turned on, and the row under it ask for them.
enum SpeechPermission {
    static var granted: Bool { microphone == .authorized && recognition == .authorized }

    static var microphone: AVAuthorizationStatus { AVCaptureDevice.authorizationStatus(for: .audio) }
    static var recognition: SFSpeechRecognizerAuthorizationStatus { SFSpeechRecognizer.authorizationStatus() }

    /// One of the two has not been asked yet, so macOS will show its alert.
    static var unanswered: Bool { microphone == .notDetermined || recognition == .notDetermined }

    /// Raises whichever of macOS's two alerts have not been answered, one after the other, and answers
    /// whether both are granted.
    @MainActor
    static func request(then done: @escaping @MainActor (Bool) -> Void) {
        Log.write("[speech] asking for the microphone and speech recognition")
        AVCaptureDevice.requestAccess(for: .audio) { _ in
            SFSpeechRecognizer.requestAuthorization { _ in
                DispatchQueue.main.async { MainActor.assumeIsolated { done(granted) } }
            }
        }
    }

    static func openSystemSettings() {
        let pane = microphone == .authorized ? "Privacy_SpeechRecognition" : "Privacy_Microphone"
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?\(pane)")!)
    }
}
