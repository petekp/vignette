import AVFoundation
import XCTest

@MainActor
final class LiveInkListeningTests: XCTestCase {
    private final class KeyWindow: NSWindow {
        override var canBecomeKey: Bool { true }
        override var isKeyWindow: Bool { true }
    }

    private final class StandInTranscriber: Transcriber, @unchecked Sendable {
        let name = "stand-in"
        let format: AVAudioFormat
        var onWords: (@MainActor ([SpokenWord]) -> Void)?
        var said: [SpokenWord] = []
        private let microphoneHeldOff = DispatchSemaphore(value: 0)

        init(format: AVAudioFormat) { self.format = format }

        func begin() throws {
            microphoneHeldOff.wait()
            throw TranscriberFailure(reason: "", detail: "a stand-in takes no microphone")
        }

        func end() { microphoneHeldOff.signal() }
        func append(_ buffer: AVAudioPCMBuffer) {}
        func finish(timeout: TimeInterval) async -> [SpokenWord] { said }
        func cancel() {}
    }

    private let a = UUID(), b = UUID()
    private let inbox = AgentDestination(id: "i", name: "Inbox", detail: "/Users/p/Code/vignette", address: .claudeSession("i"),
                                         lastUsed: Date(timeIntervalSince1970: 0))
    private var liveInk = LiveInk(mayInk: { true })
    private var window: NSWindow?
    private var transcriber: StandInTranscriber?

    override func tearDown() async throws {
        liveInk.stopListening()
        transcriber?.end()
        transcriber = nil
        window = nil
    }

    private func place(on pin: Mark.ID?) -> PopoverPlace {
        var place = PopoverPlace(at: .zero, edge: .below, body: .zero, foot: .zero)
        place.anchor = pin
        return place
    }

    private func openNote(on pin: Mark.ID?, sessions: [AgentDestination]? = []) -> LiveNotePopover {
        liveInk = LiveInk(mayInk: { true })
        liveInk.isInking = true
        liveInk.keyTapEnded = true
        let note = LiveNotePopover(at: place(on: pin))
        let window = KeyWindow(contentRect: CGRect(x: 200, y: 400, width: 400, height: 200), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = note.content
        self.window = window
        XCTAssertTrue(window.makeFirstResponder(note.content.field))
        list(sessions, in: note)
        note.onTyped = { [weak liveInk] in liveInk?.typedInNote() }
        liveInk.note = note
        liveInk.notePlace = place(on: pin)
        if let pin { liveInk.pins.place(pin) }
        return note
    }

    private func list(_ sessions: [AgentDestination]?, in note: LiveNotePopover) {
        note.setSessions(.init(destinations: sessions ?? [], complete: sessions != nil, fresh: sessions != nil))
    }

    private func type(_ keys: String, in note: LiveNotePopover) throws {
        let codes: [Character: UInt16] = ["\r": 36, "\u{7F}": 51]
        for key in keys {
            note.content.field.currentEditor()?.inputContext?.activate()
            note.take(try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                characters: String(key), charactersIgnoringModifiers: String(key), isARepeat: false, keyCode: codes[key] ?? 0)))
        }
    }

    private func deleteAll(in note: LiveNotePopover) throws {
        try type(String(repeating: "\u{7F}", count: note.content.field.stringValue.count), in: note)
        XCTAssertEqual(note.content.field.stringValue, "")
    }

    private func listen() throws {
        let transcriber = StandInTranscriber(format: try XCTUnwrap(AVAudioFormat(standardFormatWithSampleRate: 16_000, channels: 1)))
        self.transcriber = transcriber
        liveInk.listen(through: transcriber)
    }

    private func say(_ text: String, at time: TimeInterval = 0) throws {
        let transcriber = try XCTUnwrap(transcriber)
        transcriber.said.append(SpokenWord(text: text, start: time, duration: 0.2))
        transcriber.onWords?(transcriber.said)
    }

    private func endListening() {
        liveInk.listening?.finish()
        transcriber?.end()
        let deadline = Date().addingTimeInterval(5)
        while liveInk.listening != nil, Date() < deadline { RunLoop.main.run(until: Date().addingTimeInterval(0.01)) }
        XCTAssertNil(liveInk.listening)
    }

    private func moveField(to pin: Mark.ID, at time: TimeInterval, in note: LiveNotePopover) throws {
        liveInk.keepWords()
        if liveInk.pins.entry(pin) == nil { liveInk.pins.place(pin) } else { liveInk.pins.open(pin) }
        liveInk.turnedAt = try XCTUnwrap(liveInk.listening).began.addingTimeInterval(time)
        let byThePointer = liveInk.noteHangsAtPointer
        liveInk.notePlace = place(on: pin)
        liveInk.showWords(of: pin, in: note, keeping: byThePointer)
    }

    func testSpeechFillsACommentAfterAPickLeavesItEmpty() throws {
        let note = openNote(on: a, sessions: [inbox])
        try listen()
        try type("@inb\r", in: note)
        endListening()
        XCTAssertEqual(note.target.session?.id, "i")
        XCTAssertEqual(note.content.field.stringValue, "")

        try listen()
        try say("wider")
        XCTAssertEqual(note.content.field.stringValue, "wider")
        endListening()
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "wider")
        XCTAssertTrue(liveInk.pins.isAllSaid())
        XCTAssertEqual(note.target.session?.id, "i")
    }

    func testSpeechFillsACommentWhoseTypedWordsWereDeleted() throws {
        for left in ["", " "] {
            let note = openNote(on: a)
            try type("wrong", in: note)
            try deleteAll(in: note)
            try type(left, in: note)
            try listen()
            XCTAssertNotNil(note.voice)
            try say("wider")
            endListening()
            XCTAssertEqual(note.content.field.stringValue, "wider")
            XCTAssertEqual(liveInk.pins.entry(a)?.words, "wider")
        }
    }

    func testSpeechLeavesTypedWordsAndASearchAlone() throws {
        for typed in ["fix this", "@", "@inb"] {
            let note = openNote(on: a, sessions: [inbox])
            try type(typed, in: note)
            try listen()
            try say("wider")
            XCTAssertNil(note.voice)
            endListening()
            XCTAssertEqual(note.content.field.stringValue, typed)
            XCTAssertEqual(liveInk.pins.entry(a)?.words, typed)
        }
    }

    func testALetterTypedWhileSpeechFillsAnEmptiedCommentTakesOver() throws {
        let note = openNote(on: a)
        try type("x", in: note)
        try deleteAll(in: note)
        try listen()
        try say("wider")
        try type("!", in: note)
        try say("still")
        endListening()
        XCTAssertEqual(note.content.field.stringValue, "wider!")
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "wider!")
        XCTAssertFalse(liveInk.pins.isAllSaid())
    }

    func testAPickThatComesWhileTheKeysAreHeldIsFilledFromTheNextHold() throws {
        let note = openNote(on: a, sessions: nil)
        try type("@inbox\r", in: note)
        XCTAssertNotNil(note.waitingReturn)
        try listen()
        try say("lost")
        list([inbox], in: note)
        XCTAssertEqual(note.target.session?.id, "i")
        XCTAssertEqual(liveInk.listening?.finishing, true)
        endListening()
        XCTAssertEqual(note.content.field.stringValue, "")

        try listen()
        try say("wider")
        endListening()
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "wider")
    }

    func testSpeechGoesToTheEmptyPinOfTwoTypedOn() throws {
        let note = openNote(on: a)
        try type("typed", in: note)
        try listen()
        try say("lost")
        try moveField(to: b, at: 1, in: note)
        try type("x", in: note)
        try deleteAll(in: note)
        endListening()

        try listen()
        try say("blue")
        try moveField(to: a, at: 1, in: note)
        try say("lost", at: 1.5)
        endListening()
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "typed")
        XCTAssertEqual(liveInk.pins.entry(b)?.words, "blue")
    }

    func testSaidWordsThePersonDeletedStayGoneOnceThePinIsFilledAgain() throws {
        let note = openNote(on: a)
        try listen()
        try say("wrong")
        try moveField(to: b, at: 1, in: note)
        try say("blue", at: 1.2)
        try moveField(to: a, at: 2, in: note)
        try deleteAll(in: note)
        try moveField(to: b, at: 3, in: note)
        try moveField(to: a, at: 4, in: note)
        endListening()
        XCTAssertEqual(note.content.field.stringValue, "")
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "")

        try listen()
        try say("wider")
        endListening()
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "wider")
        XCTAssertEqual(liveInk.pins.entry(b)?.words, "blue")
    }

    func testWordsSaidByThePointerFillAnEmptiedPinAndLeaveATypedOneAlone() throws {
        for typed in ["", "typed"] {
            let note = openNote(on: nil)
            liveInk.pins.place(a)
            liveInk.pins.type(typed, on: a)
            liveInk.pins.open(nil)
            try listen()
            try say("make")
            XCTAssertEqual(note.content.field.stringValue, "make")
            try moveField(to: a, at: 1, in: note)
            try say("this", at: 1.2)
            endListening()
            XCTAssertEqual(liveInk.pins.entry(a)?.words, typed.isEmpty ? "make this" : "typed")
            XCTAssertEqual(note.content.field.stringValue, typed.isEmpty ? "make this" : "typed")
        }
    }

    func testWordsSaidByThePointerInTheHoldBeforeLeaveATypedPinAlone() throws {
        let note = openNote(on: nil)
        liveInk.pins.place(a)
        liveInk.pins.type("typed", on: a)
        liveInk.pins.open(nil)
        try listen()
        try say("make")
        endListening()
        try listen()
        try moveField(to: a, at: 1, in: note)
        endListening()
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "typed")
    }

    func testAPinSaidBeforeKeepsItsWordsWhenOthersAreSaidByThePointer() throws {
        let note = openNote(on: nil)
        liveInk.pins.place(a)
        liveInk.pins.write("old", on: a)
        liveInk.pins.open(nil)
        try listen()
        try say("new")
        try moveField(to: a, at: 1, in: note)
        endListening()
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "old")
    }
}
