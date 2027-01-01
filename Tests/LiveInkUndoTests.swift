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

    func testTheTrashTakesACommentWithItsWordsAndUndoBringsBothBack() throws {
        let note = try write("make it blue", on: a)
        liveInk.followTrash(of: note)
        liveInk.hang(note, from: try XCTUnwrap(liveInk.marks.first), at: place(on: a))
        try type(" and round", in: note)
        note.content.trash.performClick(nil)
        XCTAssertEqual(words, [])
        XCTAssertEqual(liveInk.marks.map(\.id), [])
        XCTAssertNil(liveInk.note)
        XCTAssertNil(liveInk.pins.open)

        liveInk.undoLastChange()
        XCTAssertEqual(words, ["make it blue and round"])
        XCTAssertEqual(liveInk.marks.map(\.id), [a])
        XCTAssertEqual(liveInk.openFieldOnUndone()?.id, a)
    }

    func testTheTrashTakesNoPressMeantForWhatTheNoteCameUpOver() {
        let trash = NoteTrash(), resting = CGPoint(x: 100, y: 100)
        trash.cameUp(under: resting)
        XCTAssertFalse(trash.counts(CGPoint(x: 101, y: 100), clicks: 1))
        XCTAssertFalse(trash.counts(CGPoint(x: 140, y: 100), clicks: 2))
        XCTAssertTrue(trash.counts(CGPoint(x: 140, y: 100), clicks: 1))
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

    func testWordsThatBringACommentBackSendNoneByThemselves() throws {
        for clicked in [a, b] {
            _ = openNote(on: a)
            liveInk.chord = ModifierChord([.control, .option], tag: "test", name: "the chord") { _ in }
            putInSight([a, b])
            liveInk.pins.write("blue", on: a)
            liveInk.pins.place(b)
            liveInk.notePlace = place(on: b)
            try listen()
            try say("wider", heard: false)
            liveInk.closeField()
            XCTAssertEqual(words, ["blue"])
            transcriber?.onWords?(transcriber?.said ?? [])
            XCTAssertEqual(words, ["blue", "wider"])

            liveInk.turnedAt = Date()
            liveInk.pins.open(clicked)
            let note = LiveNotePopover(at: place(on: clicked))
            liveInk.note = note
            liveInk.notePlace = place(on: clicked)
            liveInk.showWords(of: clicked, in: note)
            XCTAssertEqual(note.content.field.stringValue, clicked == a ? "blue" : "wider")
            liveInk.isInking = false
            liveInk.keepWords()
            endListening()
            XCTAssertEqual(words, ["blue", "wider"])
            XCTAssertEqual(liveInk.pins.sent.map(\.id), [])
        }
    }

    private func leaveTwoComments(_ first: String, _ second: String) throws {
        _ = try write(first, on: a)
        liveInk.closeField()
        liveInk.pins.place(b)
        liveInk.pins.type(second, on: b)
        let empty = UUID()
        liveInk.pins.place(empty)
        liveInk.pins.open(nil)
        putInSight([b, empty], onWindow: 8)
        liveInk.recordChanges()
    }

    private func showSecondWindow(_ shown: Bool) { liveInk.windows.windows[8]?.onScreen = shown }

    private var kept: [String] { words.filter { !$0.isEmpty } }

    func testAnUndoPassesOverACommentOutOfSightUntilItsWindowIsBack() throws {
        try leaveTwoComments("blue", "red")
        showSecondWindow(false)
        liveInk.undoLastChange()
        XCTAssertEqual(kept, ["red"])
        liveInk.undoLastChange()
        XCTAssertEqual(kept, ["red"])
        showSecondWindow(true)
        liveInk.undoLastChange()
        XCTAssertEqual(kept, [])
    }

    func testAnUndoBringsNoCommentBackOutOfSight() throws {
        try leaveTwoComments("blue", "red")
        liveInk.drop(liveInk.pins.unsent.filter { $0.id == b })
        liveInk.recordChanges()
        showSecondWindow(false)
        liveInk.undoLastChange()
        XCTAssertEqual(kept, [])
        showSecondWindow(true)
        liveInk.undoLastChange()
        XCTAssertEqual(kept, ["red"])
    }

    func testOneUndoOfCommentsThatWentTogetherBringsBackThoseInSight() throws {
        try leaveTwoComments("blue", "red")
        liveInk.drop(liveInk.pins.unsent.filter(\.hasWords))
        liveInk.recordChanges()
        showSecondWindow(false)
        liveInk.undoLastChange()
        XCTAssertEqual(kept, ["blue"])
        showSecondWindow(true)
        liveInk.undoLastChange()
        XCTAssertEqual(kept, ["blue", "red"])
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
