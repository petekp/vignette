import AVFoundation
import XCTest

@MainActor
class LiveInkListeningCase: XCTestCase {
    final class KeyWindow: NSWindow {
        override var canBecomeKey: Bool { true }
        override var isKeyWindow: Bool { true }
    }

    final class StandInTranscriber: Transcriber, @unchecked Sendable {
        let name = "stand-in"
        let format: AVAudioFormat
        var onWords: (@MainActor ([SpokenWord]) -> Void)?
        var said: [SpokenWord] = []
        var framesHeard: [AVAudioFrameCount] = []
        var finalWordsAreLate = false
        private(set) var recognizing = false
        let microphoneHeldOff = DispatchSemaphore(value: 0)

        init(format: AVAudioFormat) { self.format = format }

        func prepare() throws {
            microphoneHeldOff.wait()
            throw TranscriberFailure(reason: "", detail: "a stand-in takes no microphone")
        }

        func end() { microphoneHeldOff.signal() }
        func begin() { recognizing = true }
        func append(_ buffer: AVAudioPCMBuffer) { framesHeard.append(buffer.frameLength) }
        func finish(timeout: TimeInterval) async -> [SpokenWord] {
            while finalWordsAreLate { try? await Task.sleep(nanoseconds: 5_000_000) }
            return said
        }
        func cancel() {}
    }

    let a = UUID(), b = UUID()
    let inbox = AgentDestination(id: "i", name: "Inbox", detail: "/Users/p/Code/vignette", address: .claudeSession("i"),
                                         lastUsed: Date(timeIntervalSince1970: 0))
    var liveInk = LiveInk(mayInk: { true })
    var window: NSWindow?
    var standIns: [StandInTranscriber] = []
    var transcriber: StandInTranscriber? { standIns.last }

    override func tearDown() async throws {
        liveInk.stopListening()
        standIns.forEach { $0.end() }
        standIns = []
        window = nil
    }

    func place(on pin: Mark.ID?) -> PopoverPlace {
        var place = PopoverPlace(at: .zero, edge: .below, body: .zero, foot: .zero)
        place.anchor = pin
        return place
    }

    func standIn() throws -> StandInTranscriber {
        let transcriber = StandInTranscriber(format: try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)))
        standIns.append(transcriber)
        return transcriber
    }

    func openNote(on pin: Mark.ID?, sessions: [AgentDestination]? = [], mayInk: @escaping () -> Bool = { true }) -> LiveNotePopover {
        liveInk.stopListening()
        liveInk = LiveInk(mayInk: mayInk)
        standIns.forEach { $0.end() }
        standIns = []
        liveInk.transcriberForHold = { [weak self] in (try? self?.standIn()).map { .success($0) } }
        liveInk.isInking = true
        liveInk.chordShowsCursor = true
        liveInk.keyTapEnded = true
        let note = LiveNotePopover(at: place(on: pin))
        let window = KeyWindow(contentRect: CGRect(x: 200, y: 400, width: 400, height: 200), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = note.content
        self.window = window
        XCTAssertTrue(window.makeFirstResponder(note.content.field))
        list(sessions, in: note)
        note.onTyped = { [weak liveInk] in liveInk?.typedInNote() }
        note.onPicked = { [weak liveInk] in liveInk?.pickedInNote() }
        note.onReturn = { [weak liveInk] in liveInk?.pressReturn(command: $0) }
        liveInk.note = note
        liveInk.notePlace = place(on: pin)
        if let pin { liveInk.pins.place(pin) }
        return note
    }

    func list(_ sessions: [AgentDestination]?, in note: LiveNotePopover) {
        note.setSessions(.init(destinations: sessions ?? [], complete: sessions != nil, fresh: sessions != nil))
    }

    func type(_ keys: String, _ flags: NSEvent.ModifierFlags = [], in note: LiveNotePopover) throws {
        let codes: [Character: UInt16] = ["\r": 36, "\t": 48, "\u{1B}": 53, "\u{7F}": 51]
        for key in keys {
            note.content.field.currentEditor()?.inputContext?.activate()
            note.take(try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                characters: String(key), charactersIgnoringModifiers: String(key), isARepeat: false, keyCode: codes[key] ?? 0)))
        }
    }

    func compose(_ text: String, in note: LiveNotePopover) throws {
        let end = NSRange(location: (text as NSString).length, length: 0)
        try XCTUnwrap(note.messageText).setMarkedText(text, selectedRange: end, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    func deleteAll(in note: LiveNotePopover) throws {
        try type(String(repeating: "\u{7F}", count: note.content.field.stringValue.count), in: note)
        XCTAssertEqual(note.content.field.stringValue, "")
    }

    func listen() throws {
        liveInk.listen(through: try standIn())
    }

    func say(_ text: String, at time: TimeInterval = 0, heard: Bool = true) throws {
        let transcriber = try XCTUnwrap(transcriber)
        transcriber.said.append(SpokenWord(text: text, start: time, duration: 0.2))
        if heard { transcriber.onWords?(transcriber.said) }
    }

    func endListening() {
        liveInk.listening?.finish()
        standIns.forEach { $0.end() }
        let deadline = Date().addingTimeInterval(5)
        while liveInk.isListening, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        XCTAssertFalse(liveInk.isListening)
    }

    func moveField(to pin: Mark.ID, at time: TimeInterval, in note: LiveNotePopover) throws {
        liveInk.keepWords()
        if liveInk.pins.entry(pin) == nil { liveInk.pins.place(pin) } else { liveInk.pins.open(pin) }
        liveInk.turnedAt = try XCTUnwrap(liveInk.listenings.last).began.addingTimeInterval(time)
        liveInk.fieldLeavesPin()
        let byThePointer = liveInk.noteHangsAtPointer
        liveInk.notePlace = place(on: pin)
        liveInk.showWords(of: pin, in: note, keeping: byThePointer)
    }

    var isListening: Bool { liveInk.listening != nil }

    func putInSight(_ pins: [Mark.ID], onWindow id: CGWindowID = 7) {
        let window = LiveWindows.Tracked(id: id, pid: 0, app: nil, frame: CGRect(x: 0, y: 0, width: 400, height: 300), host: nil)
        window.pins = pins.map { LiveWindows.Placed(mark: Mark(id: $0, geometry: .ellipse(CGRect(x: 10, y: 10, width: 40, height: 20)))) }
        liveInk.windows.windows[window.id] = window
    }
}
