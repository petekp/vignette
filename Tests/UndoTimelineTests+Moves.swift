import XCTest

extension UndoTimelineTests {
    private var undoTitle: String? { timeline.menuTitle(for: UndoTimeline.undoAction) }
    private var redoTitle: String? { timeline.menuTitle(for: UndoTimeline.redoAction) }

    private func stack(_ names: String...) {
        folder = Set(names)
        column = names
    }

    func testADeleteCanBeUndoneByNameWhileItsFilesMoveAndTheKeyWaitsForThem() {
        stack("a.png", "b.png")
        holdsMoves = true
        timeline.trash([shot("a.png")])
        XCTAssertEqual(column, ["b.png"])
        XCTAssertEqual(undoTitle, "Undo Move to Trash")

        timeline.undo()
        XCTAssertEqual(column, ["b.png"])
        finishMove()
        finishMove()
        XCTAssertEqual(column, ["a.png", "b.png"])
        XCTAssertEqual(folder, ["a.png", "b.png"])
        XCTAssertEqual(redoTitle, "Redo Move to Trash")
        XCTAssertEqual(announced, ["Undo Move to Trash"])
        XCTAssertEqual(beeps, 0)
    }

    func testKeysPressedWhileTwoDeletesMoveUndoThemNewestFirstAndRedoOne() {
        stack("a.png", "b.png", "c.png")
        holdsMoves = true
        timeline.trash([shot("a.png")])
        timeline.trash([shot("b.png")])
        timeline.undo()
        timeline.undo()
        timeline.redo()
        XCTAssertTrue(timeline.canRun(UndoTimeline.redoAction))
        XCTAssertEqual(column, ["c.png"])

        finishMove(); finishMove()
        finishMove()
        XCTAssertEqual(column, ["b.png", "c.png"])
        finishMove()
        XCTAssertEqual(column, ["b.png", "c.png"])
        finishMove()
        XCTAssertEqual(folder, ["b.png", "c.png"])
        XCTAssertEqual(announced, ["Undo Move to Trash", "Undo Move to Trash", "Redo Move to Trash"])
        XCTAssertTrue(timeline.canRun(UndoTimeline.undoAction))
        XCTAssertTrue(timeline.canRun(UndoTimeline.redoAction))
        XCTAssertEqual(beeps, 0)
        XCTAssertEqual(held.count, 0)
    }

    func testADeleteSomeOfWhoseFilesStayBringsTheirCardsBackAndUndoesTheRest() {
        stack("a.png", "b.png", "c.png")
        staysPut = ["b.png"]
        timeline.trash([shot("a.png"), shot("b.png")])
        XCTAssertEqual(column, ["b.png", "c.png"])
        timeline.undo()
        XCTAssertEqual(column, ["a.png", "b.png", "c.png"])
        XCTAssertFalse(timeline.canRun(UndoTimeline.undoAction))
    }

    func testDeletesNoneOfWhoseFilesWentLeaveBothListsAsTheyWere() {
        stack("a.png", "b.png", "c.png")
        timeline.trash([shot("a.png")])
        timeline.undo()
        staysPut = ["b.png", "c.png"]
        holdsMoves = true
        timeline.trash([shot("b.png")])
        XCTAssertFalse(timeline.canRun(UndoTimeline.redoAction))
        timeline.trash([shot("c.png")])
        finishMove(); finishMove()

        XCTAssertEqual(column, ["a.png", "b.png", "c.png"])
        XCTAssertFalse(timeline.canRun(UndoTimeline.undoAction))
        XCTAssertEqual(redoTitle, "Redo Move to Trash")
        XCTAssertTrue(timeline.canRun(UndoTimeline.redoAction))
        XCTAssertEqual(beeps, 0)
    }

    func testAnUndoOfADeleteThatFailsIsUsedUpByItsCardsComingBack() {
        stack("a.png", "b.png")
        timeline.trash([shot("a.png")])
        staysPut = ["b.png"]
        holdsMoves = true
        timeline.trash([shot("b.png")])
        timeline.undo()
        finishMove()
        XCTAssertEqual(column, ["b.png"])
        XCTAssertEqual(held.count, 0)
        XCTAssertEqual(undoTitle, "Undo Move to Trash")
    }

    func testAStepMadeWhileAnUndoWaitsIsTheNextToUndoAndEndsTheRedo() {
        stack("a.png", "b.png", "c.png")
        holdsMoves = true
        timeline.trash([shot("a.png")])
        timeline.undo()
        timeline.trash([shot("b.png")])
        XCTAssertEqual(undoTitle, "Undo Move to Trash")
        XCTAssertFalse(timeline.canRun(UndoTimeline.redoAction))
        finishMove(); finishMove(); finishMove()
        XCTAssertEqual(column, ["a.png", "c.png"])
        XCTAssertFalse(timeline.canRun(UndoTimeline.redoAction))

        timeline.undo()
        finishMove()
        XCTAssertEqual(column, ["a.png", "b.png", "c.png"])
        XCTAssertFalse(timeline.canRun(UndoTimeline.undoAction))
    }

    func testARedoneDeleteThatFailsBeepsAndIsUsedUp() {
        stack("a.png", "b.png")
        timeline.trash([shot("a.png")])
        timeline.undo()
        staysPut = ["a.png"]
        timeline.redo()
        XCTAssertEqual(column, ["a.png", "b.png"])
        XCTAssertEqual(beeps, 1)
        XCTAssertFalse(timeline.canRun(UndoTimeline.undoAction))
        XCTAssertFalse(timeline.canRun(UndoTimeline.redoAction))
    }

    func testAStitchUndoneAndRedoneWhileItsFileMovesEndsAsItWas() {
        folder = ["a.png", "b.png", "c.png", "stitch.png"]
        column = ["stitch.png", "a.png"]
        timeline.stitched(shot("stitch.png"), takenOut: [shot("b.png"), shot("c.png")], column: ["a.png", "b.png", "c.png"].map(key))
        holdsMoves = true
        timeline.undo()
        XCTAssertEqual(column, ["a.png", "b.png", "c.png"])
        XCTAssertEqual(redoTitle, "Redo Stitch")
        timeline.redo()
        finishMove(); finishMove()
        XCTAssertEqual(column, ["stitch.png", "a.png"])
        XCTAssertTrue(folder.contains("stitch.png"))
        XCTAssertEqual(undoTitle, "Undo Stitch")
        XCTAssertEqual(beeps, 0)
    }

    func testCmdZInTheEditorWhileFilesMoveTakesBackTheMarkMadeSince() {
        stack("a.png", "b.png")
        holdsMoves = true
        timeline.trash([shot("a.png")])
        timeline.undo()
        open("b.png")
        mark()
        XCTAssertEqual(undoTitle, "Undo Arrow")
        timeline.undo()
        XCTAssertEqual(steps["b.png"]?.undo, 0)
        timeline.redo()
        XCTAssertEqual(steps["b.png"]?.undo, 1)
        finishMove(); finishMove()
        XCTAssertEqual(steps["b.png"]?.undo, 1)
        XCTAssertEqual(column, ["a.png", "b.png"])
        XCTAssertEqual(beeps, 0)
    }

    func testAMarkMadeAndTakenBackWhileAnUndoWaitsStillEndsItsRedo() {
        stack("a.png", "b.png")
        open("b.png")
        holdsMoves = true
        timeline.trash([shot("a.png")])
        timeline.undo()
        mark()
        timeline.undo()
        finishMove(); finishMove()
        timeline.redo()
        XCTAssertEqual(steps["b.png"]?.undo, 1)
        XCTAssertEqual(column, ["a.png", "b.png"])
        XCTAssertFalse(timeline.canRun(UndoTimeline.redoAction))
    }

    func testAKeyThatWaitedNeverTakesBackAMarkMadeAfterIt() {
        stack("a.png", "b.png", "c.png")
        open("c.png")
        holdsMoves = true
        timeline.trash([shot("a.png")])
        timeline.undo()
        timeline.undo()
        mark()
        finishMove(); finishMove()
        XCTAssertEqual(steps["c.png"]?.undo, 1)
        XCTAssertEqual(editorOpen, "c.png")
        XCTAssertEqual(column, ["a.png", "b.png", "c.png"])
        XCTAssertEqual(beeps, 1)
    }

    func testKeysPressedTogetherGoOnInTheScreenshotTheFirstOneOpensAgain() {
        stack("a.png", "b.png")
        open("a.png")
        mark(); mark()
        holdsMoves = true
        close()
        timeline.trash([shot("b.png")])
        timeline.undo()
        timeline.undo()
        timeline.undo()
        finishMove(); finishMove()
        XCTAssertEqual(column, ["a.png", "b.png"])
        XCTAssertEqual(editorOpen, "a.png")
        XCTAssertEqual(steps["a.png"]?.undo, 1)
        XCTAssertEqual(beeps, 0)
    }

    func testADrawingIsWrittenBeforeItsFileComesBackAndSettledAfter() {
        stack("a.png")
        var drawn: [String] = []
        let saved = Drawings.Saved(drawing: Drawing(key: key("a.png").path, pixels: PixelSize(width: 4, height: 4), pointScale: 1, marks: []),
                                   message: "Here", history: EditorHistory())
        timeline.files.saved = { _ in saved }
        timeline.files.restore = { drawn.append("write \(ScreenshotKey(asGiven: $0.drawing.key).name)") }
        timeline.files.settle = { drawn.append("\(ScreenshotKey(asGiven: $0.drawing.key).name) \($1 ? "back" : "gone")") }
        timeline.trash([shot("a.png")])
        holdsMoves = true
        timeline.undo()
        XCTAssertEqual(drawn, ["write a.png"])
        finishMove()
        XCTAssertEqual(drawn, ["write a.png", "a.png back"])
    }

    func testAnImageOpenedWhileAnUndoWaitsStaysInTheEditorAndIsTheNewestStep() {
        stack("a.png", "b.png")
        open("a.png")
        holdsMoves = true
        timeline.trash([shot("a.png")])
        close()
        timeline.undo()
        open("b.png")
        finishMove(); finishMove()
        XCTAssertEqual(column, ["a.png", "b.png"])
        XCTAssertEqual(editorOpen, "b.png")
        XCTAssertEqual(undoTitle, "Undo Open Drawing")
    }

    private func waitOutPatience() { runTheMainQueueBlocksDue(within: timeline.patience * 3) }

    func testKeysPressedWhileADeleteStallsAreDroppedWithOneBeepAndUndoWorksOnceItHasGone() {
        stack("a.png", "b.png", "c.png")
        timeline.trash([shot("a.png")])
        holdsMoves = true
        timeline.patience = 0.03
        timeline.trash([shot("b.png")])
        for _ in 0..<5 { timeline.undo() }
        waitOutPatience()
        XCTAssertEqual(beeps, 1)
        finishMove()
        XCTAssertEqual(held.count, 0)
        XCTAssertEqual(column, ["c.png"])

        holdsMoves = false
        timeline.undo()
        XCTAssertEqual(column, ["b.png", "c.png"])
    }

    func testAnUndoWhoseFilesNeverComeBackLeavesWhatWasDoneSinceUndoable() {
        stack("a.png", "b.png", "c.png")
        timeline.trash([shot("a.png")])
        timeline.trash([shot("b.png")])
        holdsMoves = true
        timeline.patience = 0.03
        timeline.undo()
        waitOutPatience()
        XCTAssertFalse(timeline.canRun(UndoTimeline.undoAction))
        timeline.undo()
        XCTAssertEqual(beeps, 1)
        XCTAssertEqual(held.count, 1)

        open("c.png")
        timeline.undo()
        XCTAssertNil(editorOpen)
        XCTAssertEqual(beeps, 1)
    }

    func testAnUndoThatComesLatePutsItsCardBackAndIsNoRedoOnceAStepWasMade() {
        for makesStep in [false, true] {
            timeline.patience = 0.03
            holdsMoves = false
            stack("a.png", "b.png")
            timeline.trash([shot("a.png")])
            holdsMoves = true
            timeline.undo()
            waitOutPatience()
            if makesStep { open("b.png") }
            finishMove()
            XCTAssertEqual(column, ["a.png", "b.png"])
            XCTAssertEqual(timeline.canRun(UndoTimeline.redoAction), !makesStep)
        }
    }

    func testADeleteTheTrashRefusesGivesBackTheRedoOfALateUndo() {
        stack("a.png", "b.png")
        timeline.trash([shot("a.png")])
        holdsMoves = true
        timeline.patience = 0.03
        timeline.undo()
        waitOutPatience()
        staysPut = ["b.png"]
        timeline.trash([shot("b.png")])
        finishMove()
        XCTAssertFalse(timeline.canRun(UndoTimeline.redoAction))
        finishMove()
        XCTAssertEqual(folder, ["a.png", "b.png"])
        XCTAssertEqual(column.count, 2)
        XCTAssertTrue(timeline.canRun(UndoTimeline.redoAction))
    }

    func testUndoOfWhatWasDoneToAScreenshotAStalledUndoIsBringingBackBeepsAndStays() {
        stack("a.png", "b.png")
        open("a.png")
        close()
        timeline.trash([shot("a.png")])
        holdsMoves = true
        timeline.patience = 0.03
        timeline.undo()
        waitOutPatience()
        timeline.undo()
        XCTAssertEqual(beeps, 1)
        XCTAssertNil(editorOpen)

        finishMove()
        timeline.undo()
        XCTAssertEqual(editorOpen, "a.png")
        XCTAssertEqual(beeps, 1)
    }

    func testUndoWhileARedoneDeleteStallsBeepsAndLeavesTheOlderSteps() {
        stack("a.png", "b.png")
        open("a.png")
        close()
        timeline.trash([shot("a.png")])
        timeline.undo()
        holdsMoves = true
        timeline.patience = 0.03
        timeline.redo()
        waitOutPatience()
        timeline.undo()
        XCTAssertEqual(beeps, 1)
        finishMove()

        holdsMoves = false
        timeline.undo()
        XCTAssertEqual(folder, ["a.png", "b.png"])
        timeline.undo()
        XCTAssertEqual(editorOpen, "a.png")
        XCTAssertEqual(beeps, 1)
    }

    func testStepsUndonePastAStalledUndoAreRedoneInTheOrderTheyWereMade() {
        stack("a.png", "b.png")
        open("b.png")
        close()
        timeline.trash([shot("a.png")])
        holdsMoves = true
        timeline.patience = 0.03
        timeline.undo()
        waitOutPatience()
        timeline.undo()
        XCTAssertEqual(editorOpen, "b.png")
        finishMove()

        holdsMoves = false
        timeline.redo()
        XCTAssertNil(editorOpen)
        XCTAssertEqual(folder, ["a.png", "b.png"])
        timeline.redo()
        XCTAssertEqual(folder, ["b.png"])
        XCTAssertEqual(beeps, 0)
    }

    func testAStepMadeWhileARedoneDeleteStallsIsUndoneBeforeIt() {
        stack("a.png", "b.png")
        timeline.trash([shot("a.png")])
        timeline.undo()
        holdsMoves = true
        timeline.patience = 0.03
        timeline.redo()
        waitOutPatience()
        open("b.png")
        finishMove()

        holdsMoves = false
        timeline.undo()
        XCTAssertNil(editorOpen)
        XCTAssertEqual(folder, ["b.png"])
        timeline.undo()
        XCTAssertEqual(folder, ["a.png", "b.png"])
    }

    func testADeleteThatFailsKeepsTheRedoOfWhatWasUndoneWhileItsFilesMoved() {
        stack("a.png", "b.png")
        holdsMoves = true
        staysPut = ["a.png"]
        timeline.trash([shot("a.png")])
        open("b.png")
        timeline.undo()
        XCTAssertNil(editorOpen)
        finishMove()
        timeline.redo()
        XCTAssertEqual(editorOpen, "b.png")
    }

    func testAKeyThatWaitsForOneMoveAndThenAnotherGivesUpInTheTimeOfOne() {
        stack("a.png", "b.png", "c.png")
        timeline.trash([shot("a.png")])
        holdsMoves = true
        timeline.patience = 1
        let pressed = Date()
        timeline.undo()
        timeline.trash([shot("b.png")])
        timeline.undo()
        RunLoop.main.run(until: pressed.addingTimeInterval(0.5))
        finishMove()
        XCTAssertEqual(beeps, 0)
        runTheMainQueueBlocksDue(within: max(0, pressed.addingTimeInterval(1.25).timeIntervalSinceNow))
        XCTAssertEqual(beeps, 1)
    }
}
