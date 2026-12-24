import XCTest

extension UndoTimelineTests {
    private func stack(_ names: String...) {
        folder = Set(names)
        column = names
    }

    private func arrive(_ name: String) {
        folder.insert(name)
        changed.insert(name)
        column.insert(name, at: 0)
    }

    private func putBackInFinder(_ name: String) {
        trash[name] = nil
        folder.insert(name)
        column.insert(name, at: 0)
    }

    private func rename(_ pairs: (from: String, to: String)...) {
        for (old, new) in pairs {
            if folder.remove(old) != nil { folder.insert(new) }
            if changed.remove(old) != nil { changed.insert(new) } else { changed.remove(new) }
            column = column.map { $0 == old ? new : $0 }
            steps[new] = steps.removeValue(forKey: old)
            if editorOpen == old { editorOpen = new }
        }
        timeline.rename(pairs.map { (from: key($0.from), to: key($0.to)) })
    }

    func testRedoOfADeleteTrashesTheFileThatWasDeletedAndNotTheOneThatHadItsNameBefore() {
        stack("a.png", "c.png")
        timeline.trash([shot("c.png")])
        rename((from: "a.png", to: "b.png"))
        arrive("a.png")
        timeline.trash([shot("a.png")])
        timeline.undo()
        XCTAssertEqual(folder, ["a.png", "b.png"])
        timeline.redo()
        XCTAssertEqual(folder, ["b.png"])
        XCTAssertEqual(column, ["b.png"])
        timeline.undo()
        XCTAssertEqual(column, ["a.png", "b.png"])
        XCTAssertEqual(beeps, 0)
    }

    func testDrawingsOfTwoFilesThatHadOneNameOpenAndCloseEachInItsOwn() {
        stack("a.png")
        open("a.png")
        mark()
        close()
        rename((from: "a.png", to: "b.png"))
        arrive("a.png")
        open("a.png")
        close()

        var seen: [String] = []
        for _ in 0..<5 { timeline.undo(); seen.append(editorOpen ?? "-") }
        XCTAssertEqual(seen, ["a.png", "-", "b.png", "b.png", "-"])
        XCTAssertFalse(timeline.canRun(UndoTimeline.undoAction))
        seen = []
        for _ in 0..<5 { timeline.redo(); seen.append(editorOpen ?? "-") }
        XCTAssertEqual(seen, ["b.png", "b.png", "-", "a.png", "-"])
        XCTAssertEqual(beeps, 0)
    }

    func testStepsOfADeletedFileStayItsOwnWhenANewFileOfItsNameIsRenamed() {
        stack("a.png")
        open("a.png")
        close()
        timeline.trash([shot("a.png")])
        arrive("a.png")
        open("a.png")
        close()
        rename((from: "a.png", to: "b.png"))

        timeline.undo()
        XCTAssertEqual(editorOpen, "b.png")
        timeline.undo()
        timeline.undo()
        XCTAssertEqual(folder, ["a.png", "b.png"])
        timeline.undo()
        XCTAssertEqual(editorOpen, "a.png")
        XCTAssertEqual(beeps, 0)
    }

    func testAFileRenamedWhileItsDeleteFailsComesBackUnderItsNewNameWithItsSteps() {
        stack("a.png", "c.png")
        open("a.png")
        close()
        holdsMoves = true
        timeline.trash([shot("a.png")])
        rename((from: "a.png", to: "b.png"))
        finishMove()
        XCTAssertEqual(column, ["b.png", "c.png"])
        timeline.undo()
        XCTAssertEqual(editorOpen, "b.png")
        XCTAssertEqual(beeps, 0)
    }

    func testADeletedFileComesBackBeforeACardRenamedWhileItMoved() {
        stack("a.png", "c.png")
        holdsMoves = true
        timeline.trash([shot("a.png")])
        rename((from: "c.png", to: "d.png"))
        arrive("e.png")
        finishMove()
        holdsMoves = false
        timeline.undo()
        XCTAssertEqual(column, ["e.png", "a.png", "d.png"])
    }

    func testAFileThatGivesUpItsNameToOneComingBackIsLeftAloneByTheRedo() {
        stack("a.png")
        timeline.trash([shot("a.png")])
        arrive("a.png")
        holdsMoves = true
        timeline.undo()
        rename((from: "a.png", to: "b.png"))
        finishMove()
        XCTAssertEqual(folder, ["a.png", "b.png"])
        holdsMoves = false
        timeline.redo()
        XCTAssertEqual(folder, ["b.png"])
        XCTAssertEqual(beeps, 0)
    }

    func testAFilePutBackInFinderKeepsItsOlderSteps() {
        stack("stitch.png")
        folder.insert("a.png")
        timeline.stitched(shot("stitch.png"), takenOut: [shot("a.png")], column: [key("a.png")])
        open("stitch.png")
        close()
        timeline.trash([shot("stitch.png")])
        putBackInFinder("stitch.png")

        timeline.undo()
        XCTAssertEqual(beeps, 1)
        rename((from: "stitch.png", to: "s.png"))
        timeline.undo()
        XCTAssertEqual(editorOpen, "s.png")
        timeline.undo()
        timeline.undo()
        XCTAssertEqual(folder, ["a.png"])
        XCTAssertEqual(beeps, 1)
    }

    func testAFileRenamedInFinderAfterItsPutBackThereKeepsItsOlderSteps() {
        stack("a.png")
        open("a.png")
        close()
        timeline.trash([shot("a.png")])
        putBackInFinder("a.png")
        rename((from: "a.png", to: "b.png"))

        timeline.undo()
        timeline.undo()
        XCTAssertEqual(editorOpen, "b.png")
    }

    func testAFileRenamedToTheNameOfOneThatIsGoneIsLeftAloneByTheRedo() {
        stack("a.png")
        timeline.trash([shot("a.png")])
        timeline.undo()
        arrive("b.png")
        folder.remove("a.png")
        column.removeAll { $0 == "a.png" }
        rename((from: "b.png", to: "a.png"))
        timeline.redo()
        XCTAssertEqual(folder, ["a.png"])
        XCTAssertEqual(beeps, 1)
    }

    func testANewFileThatAnotherAppSavedOverADeletedOnesNameIsLeftAloneByTheRedo() {
        stack("a.png", "b.png")
        timeline.trash([shot("a.png"), shot("b.png")])
        timeline.undo()
        changed.insert("a.png")
        timeline.redo()
        XCTAssertEqual(folder, ["a.png"])
        XCTAssertEqual(column, ["a.png"])
        XCTAssertEqual(beeps, 0)
        timeline.undo()
        XCTAssertEqual(column, ["a.png", "b.png"])
        changed.insert("b.png")
        timeline.redo()
        XCTAssertEqual(folder, ["a.png", "b.png"])
        XCTAssertEqual(beeps, 1)
    }

    func testANewFileThatAnotherAppSavedOverAStitchsNameIsLeftAloneByTheUndo() {
        for takesOutItsPiece in [true, false] {
            (folder, column, changed) = (["stitch.png", "a.png"], takesOutItsPiece ? ["stitch.png"] : ["stitch.png", "a.png"], [])
            timeline.stitched(shot("stitch.png"), takenOut: takesOutItsPiece ? [shot("a.png")] : [], column: [key("a.png")])
            changed.insert("stitch.png")
            timeline.undo()
            XCTAssertEqual(folder, ["stitch.png", "a.png"])
            XCTAssertTrue(column.contains("a.png"))
            XCTAssertEqual(beeps, takesOutItsPiece ? 0 : 1)
        }
    }

    func testAFileRenamedWhileOthersComeBackWithItIsStillTheOneTheRedoTrashes() {
        stack("a.png", "z.png")
        timeline.trash([shot("a.png"), shot("z.png")])
        holdsMoves = true
        timeline.undo()
        rename((from: "a.png", to: "b.png"))
        folder.insert("b.png")
        changed.insert("a.png")
        finishMove()
        holdsMoves = false
        XCTAssertEqual(folder, ["a.png", "b.png", "z.png"])
        timeline.redo()
        XCTAssertEqual(folder, ["a.png"])
    }

    func testARenameOfAnotherFileHeardAfterOneCameBackToItsNameIsNotItsOwn() {
        stack("a.png")
        timeline.trash([shot("a.png")])
        folder.insert("b.png")
        changed.insert("b.png")
        timeline.undo()
        timeline.rename([(from: key("a.png"), to: key("b.png"))])
        timeline.redo()
        XCTAssertEqual(folder, ["b.png"])
        XCTAssertEqual(beeps, 0)
    }

    func testAFileRenamedAndBackBeforeEitherIsHeardKeepsItsSteps() {
        stack("a.png")
        timeline.trash([shot("a.png")])
        timeline.undo()
        timeline.rename([(from: key("a.png"), to: key("b.png")), (from: key("b.png"), to: key("a.png"))])
        timeline.redo()
        XCTAssertEqual(folder, [])
        XCTAssertEqual(beeps, 0)
    }

    func testStepsFollowTwoFilesThatSwapNames() {
        stack("a.png", "b.png")
        open("a.png")
        mark()
        close()
        open("b.png")
        close()
        rename((from: "a.png", to: "t.png"), (from: "b.png", to: "a.png"), (from: "t.png", to: "b.png"))

        timeline.undo()
        XCTAssertEqual(editorOpen, "a.png")
        timeline.undo()
        timeline.undo()
        XCTAssertEqual(editorOpen, "b.png")
        XCTAssertEqual(steps["b.png"]?.undo, 1)
        XCTAssertEqual(beeps, 0)
    }

    func testUndoingAStitchBringsBackItsPieceAndNotTheFileThatHadThePiecesNameBefore() {
        stack("a.png", "c.png")
        open("a.png")
        close()
        rename((from: "a.png", to: "b.png"))
        arrive("a.png")
        column = ["stitch.png", "c.png"]
        folder.insert("stitch.png")
        timeline.stitched(shot("stitch.png"), takenOut: [shot("a.png")], column: ["a.png", "b.png", "c.png"].map(key))
        timeline.undo()
        XCTAssertEqual(column, ["a.png", "c.png"])
        timeline.redo()
        XCTAssertEqual(column, ["stitch.png", "c.png"])
    }

    func testUndoingARenamedStitchLeavesANewFileOfItsNameAndRedoTakesOutItsOwnPieces() {
        stack("stitch.png")
        folder.insert("a.png")
        timeline.stitched(shot("stitch.png"), takenOut: [shot("a.png")], column: [key("a.png")])
        rename((from: "stitch.png", to: "s.png"), (from: "a.png", to: "b.png"))
        arrive("stitch.png")
        arrive("a.png")

        timeline.undo()
        XCTAssertEqual(folder, ["a.png", "b.png", "stitch.png"])
        XCTAssertTrue(column.contains("b.png"))
        timeline.redo()
        XCTAssertEqual(folder, ["a.png", "b.png", "s.png", "stitch.png"])
        XCTAssertEqual(Set(column), ["a.png", "s.png", "stitch.png"])
        XCTAssertEqual(beeps, 0)
    }
}
