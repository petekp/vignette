import AppKit
import XCTest

@MainActor
final class LiveInkUndoTests: LiveInkListeningCase {
    override func tearDown() async throws {
        liveInk.setOn(false)
        try await super.tearDown()
    }

    private func write(_ words: String, on pin: Mark.ID) throws -> LiveNotePopover {
        let note = openNote(on: pin)
        liveInk.chord = ModifierChord([.control, .option], tag: "test", name: "the chord") { _ in }
        putInSight([pin])
        try type(words, in: note)
        liveInk.recordChanges()
        return note
    }

    private var words: [String] { liveInk.pins.unsent.map(\.words) }

    func testACommentEmptiedAndGoneComesBackWithNoFieldUntilTheChordIsLetGo() throws {
        let note = try write("make it blue", on: a)
        try deleteAll(in: note)
        liveInk.pressReturn(command: false)
        liveInk.recordChanges()
        XCTAssertEqual(words, [])
        XCTAssertEqual(liveInk.marks.map(\.id), [])

        liveInk.undoLastChange()
        XCTAssertEqual(words, ["make it blue"])
        XCTAssertEqual(liveInk.marks.map(\.id), [a])
        XCTAssertNil(liveInk.note)
        XCTAssertNil(liveInk.pins.open)
        XCTAssertEqual(liveInk.openFieldOnUndone()?.id, a)
        XCTAssertEqual(liveInk.pins.open, a)
    }

    func testTwoQuickUndosTakeBackTheDeletionAndThenThePin() throws {
        let note = try write("make it blue", on: a)
        try deleteAll(in: note)
        liveInk.pressReturn(command: false)
        liveInk.undoLastChange()
        liveInk.undoLastChange()
        XCTAssertEqual(words, [])
        XCTAssertEqual(liveInk.marks.map(\.id), [])
        XCTAssertNil(liveInk.openFieldOnUndone())
        liveInk.recordChanges()
        XCTAssertFalse(liveInk.undo.history.hasStep)
    }

    func testChangedWordsComeBackInOneStep() throws {
        let note = try write("blue", on: a)
        liveInk.closeField()
        liveInk.recordChanges()
        liveInk.pins.open(a)
        liveInk.note = note
        liveInk.notePlace = place(on: a)
        liveInk.recordChanges()
        try type(" and red", in: note)
        liveInk.recordChanges()
        liveInk.closeField()
        XCTAssertEqual(words, ["blue and red"])
        liveInk.undoLastChange()
        XCTAssertEqual(words, ["blue"])
        XCTAssertEqual(liveInk.undo.history.count, 1)
    }

    func testAFieldDoesNotOpenAfterAKeyCutTheChordShort() throws {
        _ = try write("blue", on: a)
        liveInk.closeField()
        liveInk.recordChanges()
        liveInk.undo.undone = LiveInk.Undone(id: a, caret: nil)
        liveInk.chordInterrupted = true
        XCTAssertNil(liveInk.openFieldOnUndone())
        XCTAssertNil(liveInk.undo.undone)
    }

    func testWordsThatComeAfterEscTookTheirCommentBringItBackUnsent() throws {
        for isInking in [true, false] {
            _ = openNote(on: a)
            liveInk.chord = ModifierChord([.control, .option], tag: "test", name: "the chord") { _ in }
            putInSight([a])
            try listen()
            try say("wider", heard: false)
            liveInk.isInking = isInking
            liveInk.closeField()
            XCTAssertEqual(words, [])
            XCTAssertEqual(liveInk.marks.map(\.id), [])
            endListening()
            XCTAssertEqual(words, ["wider"])
            XCTAssertEqual(liveInk.marks.map(\.id), [a])
            XCTAssertNil(liveInk.note)
            XCTAssertEqual(liveInk.pins.givenBack, [a])
            liveInk.recordChanges()
            XCTAssertEqual(liveInk.undo.history.count, 1)
        }
    }

    func testACommentEscTookStaysGoneWhenNoWordsCome() throws {
        _ = openNote(on: a)
        liveInk.chord = ModifierChord([.control, .option], tag: "test", name: "the chord") { _ in }
        putInSight([a])
        try listen()
        liveInk.closeField()
        endListening()
        XCTAssertEqual(words, [])
        XCTAssertEqual(liveInk.undo.goneOwedWords.count, 0)
    }

    func testTheFieldsOwnUndoTakesBackAFewWordsAtATime() throws {
        let note = openNote(on: a)
        for letter in "one two three four five" {
            try type(String(letter), in: note)
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
        }
        note.messageText?.undoManager?.undo()
        XCTAssertEqual(note.content.field.stringValue, "one two three ")
        note.messageText?.undoManager?.undo()
        XCTAssertEqual(note.content.field.stringValue, "")
    }
}
