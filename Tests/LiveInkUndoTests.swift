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
        try hangWithTrash(note)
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

    private func hangWithTrash(_ note: LiveNotePopover) throws {
        liveInk.followTrash(of: note)
        liveInk.hang(note, from: try XCTUnwrap(liveInk.marks.first), at: place(on: a))
    }

    private func press(_ trash: NoteTrash, movedBy distance: CGFloat = 0, clicks: Int = 1, after seconds: TimeInterval = 0) throws {
        let window = try XCTUnwrap(trash.window), pointer = LiveInkTap.pointer
        let place = window.convertPoint(fromScreen: CGPoint(x: pointer.x + distance, y: pointer.y))
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with: type, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime + seconds,
                                             windowNumber: window.windowNumber, context: nil, eventNumber: 0, clickCount: clicks, pressure: 1))
        }
        NSApplication.shared.postEvent(try event(.leftMouseUp), atStart: false)
        trash.mouseDown(with: try event(.leftMouseDown))
        _ = NSApplication.shared.nextEvent(matching: .leftMouseUp, until: Date(timeIntervalSinceNow: 0.1), inMode: .default, dequeue: true)
    }

    func testTheTrashTakesNoPressMeantForWhatTheNoteCameUpOver() throws {
        let note = try write("make it blue", on: a), trash = note.content.trash
        var presses = 0
        try hangWithTrash(note)
        trash.onPress = {
            presses += 1
            return false
        }
        let window = try XCTUnwrap(trash.window), pointer = LiveInkTap.pointer
        let middle = window.convertPoint(toScreen: trash.convert(CGPoint(x: trash.bounds.midX, y: trash.bounds.midY), to: nil))
        window.setFrameOrigin(CGPoint(x: window.frame.minX + pointer.x - middle.x, y: window.frame.minY + pointer.y - middle.y))
        try press(trash)
        try press(trash, movedBy: 8, clicks: 2)
        try press(trash, movedBy: 8, after: -1)
        XCTAssertEqual(presses, 0)
        try press(trash, movedBy: 8)
        XCTAssertEqual(presses, 1)
        try press(trash, after: NSEvent.doubleClickInterval)
        XCTAssertEqual(presses, 2)
    }

    func testTheTrashTakesNoPressMeantForWhatTheNoteGrewOver() throws {
        let note = try write("make it blue", on: a), trash = note.content.trash
        let more = " and as round as the button that stands beside it on the page"
        var presses = 0
        try hangWithTrash(note)
        trash.onPress = {
            presses += 1
            return false
        }
        let window = try XCTUnwrap(trash.window), pointer = LiveInkTap.pointer, short = trash.frame.origin
        try type(more, in: note)
        XCTAssertNotEqual(trash.frame.origin, short)
        let middle = window.convertPoint(toScreen: trash.convert(CGPoint(x: trash.bounds.midX, y: trash.bounds.midY), to: nil))
        window.setFrameOrigin(CGPoint(x: window.frame.minX + pointer.x - middle.x, y: window.frame.minY + pointer.y - middle.y))
        try type(String(repeating: "\u{7F}", count: more.count), in: note)
        XCTAssertEqual(trash.frame.origin, short)
        RunLoop.main.run(until: Date().addingTimeInterval(NSEvent.doubleClickInterval))
        try type(more, in: note)
        try press(trash)
        XCTAssertEqual(presses, 0)
        try press(trash, after: NSEvent.doubleClickInterval)
        XCTAssertEqual(presses, 1)
    }

    func testWordsHeardAfterTheTrashTookTheirCommentComeBackWithItOnUndo() throws {
        for shownBefore in [true, false] {
            let note = openNote(on: a)
            liveInk.chord = ModifierChord([.control, .option], tag: "test", name: "the chord") { _ in }
            putInSight([a])
            try hangWithTrash(note)
            try listen()
            try say("wider", heard: shownBefore)
            liveInk.isInking = false
            liveInk.recordChanges()
            note.content.trash.performClick(nil)
            try say("please", at: 1, heard: false)
            endListening()
            XCTAssertEqual(words, [])
            XCTAssertEqual(liveInk.marks.map(\.id), [])

            liveInk.undoLastChange()
            XCTAssertEqual(words, ["wider please"])
            XCTAssertEqual(liveInk.marks.map(\.id), [a])
            liveInk.undoLastChange()
            XCTAssertEqual(words, [])
            XCTAssertFalse(liveInk.undo.history.hasStep)
        }
    }

    func testAnUndoBeforeTheLastWordsOfADeletedCommentGivesThemToIt() throws {
        let note = openNote(on: a)
        liveInk.chord = ModifierChord([.control, .option], tag: "test", name: "the chord") { _ in }
        putInSight([a])
        try hangWithTrash(note)
        try listen()
        try moveField(to: a, at: 0.05, in: note)
        try say("wider")
        RunLoop.main.run(until: Date().addingTimeInterval(0.4))
        liveInk.isInking = false
        note.content.trash.performClick(nil)
        liveInk.undoLastChange()
        XCTAssertEqual(words, ["wider"])
        XCTAssertEqual(liveInk.openFieldOnUndone()?.id, a)
        let opened = LiveNotePopover(at: place(on: a))
        liveInk.note = opened
        liveInk.notePlace = place(on: a)
        liveInk.showWords(of: a, in: opened)
        try say("please", at: 0.3, heard: false)
        endListening()
        liveInk.keepWords()
        XCTAssertEqual(words, ["wider please"])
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
