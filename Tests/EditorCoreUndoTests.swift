import XCTest

final class EditorCoreUndoTests: XCTestCase {
    private func core() -> EditorCore {
        var core = EditorCore()
        _ = core.reduce(.open(Drawing(key: "/tmp/shot.png", pixels: PixelSize(width: 1000, height: 600), pointScale: 1, marks: []),
                              style: .standard, metrics: .standard, markStyle: .standard))
        return core
    }

    private func rectangle(_ mark: Mark?) -> CGRect? {
        if case .rectangle(let frame)? = mark?.geometry { return frame }
        return nil
    }

    func testADragWhoseReleaseNeverArrivesKeepsItsShapeWhereTheLastDragLeftIt() {
        var core = core()
        core.press(100, 100)
        core.dragTo(200, 180)
        core.dragTo(300, 250)
        core.move(600, 500)
        XCTAssertNil(core.gesture)
        XCTAssertEqual(rectangle(core.drawing.marks.first), CGRect(x: 100, y: 100, width: 200, height: 150))
        XCTAssertEqual(core.selection, [core.drawing.marks[0].id])
        XCTAssertEqual(core.undoSteps.map(\.name), [.rectangle])

        let moved = core.drawing.marks[0].id
        _ = core.reduce(.setTool(.select))
        core.press(200, 100)
        core.dragTo(260, 140)
        core.press(700, 700)
        XCTAssertEqual(rectangle(core.mark(moved)), CGRect(x: 160, y: 140, width: 200, height: 150))
        XCTAssertEqual(core.undoSteps.map(\.name), [.rectangle, .move])
    }

    func testEachUndoStepIsNamedAsTheEditMenuNamesItAndUndoSaysWhatItUndid() throws {
        var core = core()
        XCTAssertEqual(core.undoTitle, "Undo")
        XCTAssertEqual(core.redoTitle, "Redo")
        core.drag(from: (100, 100), to: (300, 250))
        XCTAssertEqual(core.undoTitle, "Undo Rectangle")
        _ = core.reduce(.setTool(.select))
        core.drag(from: (200, 175), to: (250, 200))
        XCTAssertEqual(core.undoTitle, "Undo Move")
        core.key(.right)
        _ = core.reduce(.keyUp(.right))
        XCTAssertEqual(core.undoSteps.map(\.name), [.rectangle, .move, .move])
        core.key(.character("d"), .command)
        XCTAssertEqual(core.undoTitle, "Undo Duplicate")
        core.key(.delete)
        XCTAssertEqual(core.undoTitle, "Undo Delete")
        core.key(.character("a"), .command)
        core.key(.character("x"), .command)
        XCTAssertEqual(core.undoTitle, "Undo Cut")
        _ = core.reduce(.setTool(.arrow))
        core.drag(from: (400, 100), to: (600, 300))
        XCTAssertEqual(core.undoTitle, "Undo Arrow")
        _ = core.reduce(.setTool(.text))
        core.click(700, 400)
        _ = core.reduce(.typingChanged("a note"))
        core.key(.escape)
        XCTAssertEqual(core.undoTitle, "Undo Typing")
        _ = core.reduce(.paste(.text("pasted")))
        XCTAssertEqual(core.undoTitle, "Undo Paste")
        _ = core.reduce(.agentMarks([Mark(geometry: .rectangle(CGRect(x: 600, y: 100, width: 100, height: 100)), agent: true, agentName: "claude")]))
        XCTAssertEqual(core.undoTitle, "Undo Claude's Marks")

        let undone = core.key(.character("z"), .command)
        XCTAssertTrue(undone.contains(.announce("Undo Claude's Marks")))
        XCTAssertEqual(core.undoTitle, "Undo Paste")
        XCTAssertEqual(core.redoTitle, "Redo Claude's Marks")
        XCTAssertTrue(core.key(.character("z"), [.command, .shift]).contains(.announce("Redo Claude's Marks")))
        XCTAssertEqual(core.inspection["undoTitle"] as? String, "Undo Claude's Marks")

        let session = AgentAddress.claudeSession(UUID().uuidString.lowercased())
        let additions = try AgentPin.parse(#"[{"x":0.3,"y":0.5,"text":"Here"}]"#)
        let author = AgentAuthor(agent: "Claude", session: session)
        _ = core.reduce(.agentMarks([], pins: AgentPin.join(additions, by: author, onto: core.drawingForHost)))
        core.key(.character("z"), .command)
        XCTAssertEqual(core.drawing.pins, [])
        _ = core.reduce(.sessionNamed("vignette", of: session))
        core.key(.character("z"), [.command, .shift])
        let pin = try XCTUnwrap(core.drawing.pins.first)
        XCTAssertEqual(pin.place, .point(CGPoint(x: 300, y: 300)))
        XCTAssertEqual(pin.comments.first?.sessionName, "vignette", "a name that comes while the comment is only in the history reaches it")
    }

    func testTheMessageFieldsTypingIsOneStepInOrderWithTheMarksAndUndoPutsItsWordsBack() {
        var core = core()
        core.drag(from: (100, 100), to: (300, 250))
        for words in ["t", "th", "the"] { _ = core.reduce(.messageChanged(words, .typing)) }
        XCTAssertEqual(core.undoSteps.map(\.name), [.rectangle, .typing])
        XCTAssertEqual(core.undoTitle, "Undo Typing")
        _ = core.reduce(.messageTypingEnded)
        _ = core.reduce(.messageChanged("the box", .typing))
        _ = core.reduce(.messageChanged("the box scrolls", .paste))
        _ = core.reduce(.messageChanged("the box scrolls!", .typing))
        _ = core.reduce(.messageChanged("the box scrolls!", .typing))
        XCTAssertEqual(core.undoSteps.map(\.name), [.rectangle, .typing, .typing, .paste, .typing])
        core.drag(from: (500, 100), to: (700, 250))
        _ = core.reduce(.messageChanged("the box scrolls!?", .typing))
        XCTAssertEqual(core.undoSteps.map(\.name), [.rectangle, .typing, .typing, .paste, .typing, .rectangle, .typing],
                       "a mark drawn between ends the typing's step")

        core.key(.character("z"), .command)
        core.key(.character("z"), .command)
        let undone = core.key(.character("z"), .command)
        XCTAssertTrue(undone.contains(.message("the box scrolls")))
        XCTAssertTrue(undone.contains(.announce("Undo Typing")))
        XCTAssertEqual(core.message, "the box scrolls")
        XCTAssertEqual(core.drawing.marks.count, 1)
        for _ in 0..<3 { core.key(.character("z"), .command) }
        XCTAssertEqual(core.message, "")
        XCTAssertEqual(core.drawing.marks.count, 1)
        core.key(.character("z"), .command)
        XCTAssertTrue(core.drawing.marks.isEmpty)

        core.key(.character("z"), [.command, .shift])
        XCTAssertEqual(core.drawing.marks.count, 1)
        XCTAssertTrue(core.key(.character("z"), [.command, .shift]).contains(.message("the")))
        _ = core.reduce(.messageChanged("then", .typing))
        XCTAssertTrue(core.redoSteps.isEmpty, "a new change ends what could be redone")
        XCTAssertEqual(core.undoSteps.map(\.name), [.rectangle, .typing, .typing])

        _ = core.reduce(.messageTypingEnded)
        for words in ["then @", "then"] { _ = core.reduce(.messageChanged(words, .typing)) }
        XCTAssertEqual(core.undoSteps.map(\.name), [.rectangle, .typing, .typing], "typing that is taken back leaves no step")
    }

    func testAMessageThatWasSentLeavesTheFieldAndItsHistoryAndTheMarksStayUndoable() {
        var core = core()
        _ = core.reduce(.messageChanged("the box", .typing))
        core.drag(from: (100, 100), to: (300, 250))
        _ = core.reduce(.messageChanged("the box scrolls", .paste))
        core.drag(from: (500, 100), to: (700, 250))
        core.key(.character("z"), .command)

        XCTAssertTrue(core.reduce(.messageSent).contains(.message("")))
        XCTAssertEqual(core.undoSteps.map(\.name), [.rectangle])
        XCTAssertEqual(core.redoSteps.map(\.name), [.rectangle])
        core.key(.character("z"), [.command, .shift])
        XCTAssertEqual(core.drawing.marks.count, 2)
        for _ in 0..<3 { core.key(.character("z"), .command) }
        XCTAssertEqual(core.drawing.marks.count, 0)
        XCTAssertEqual(core.message, "")
    }
}
