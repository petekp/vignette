import XCTest

extension EditorCorePinsTests {
    func testEscPostsWhatWasTyped() {
        var core = core()
        core.click(500, 300)
        write(&core, "Kept")
        _ = core.reduce(.composer(.close))
        XCTAssertEqual(core.drawing.pins.map { $0.comments.map(\.text) }, [["Kept"]])
        XCTAssertNil(core.composer)
    }

    func testParkingPostsTheDraftAndClosesThePopover() throws {
        var core = core()
        core.click(500, 300)
        write(&core, "Too tight")
        let parked = core.reduce(.park)
        XCTAssertTrue(parked.contains(.composer(nil)))
        XCTAssertNil(core.composer)
        let handed = parked.compactMap { effect -> Drawing? in
            if case .handOver(let drawing) = effect { return drawing } else { return nil }
        }
        XCTAssertEqual(try XCTUnwrap(handed.first).pins.first?.comments.map(\.text), ["Too tight"])
    }

    func testCmdReturnPostsThenFinishesWithThePin() {
        var core = core()
        core.click(500, 300)
        write(&core, "Ship it")
        let finished = core.reduce(.composer(.finish))
        let done = finished.compactMap { effect -> Drawing? in
            if case .done(let drawing) = effect { return drawing }
            return nil
        }
        XCTAssertEqual(done.first?.pins.map(\.number), [1])
        XCTAssertEqual(done.first?.pins.first?.comments.map(\.text), ["Ship it"])
    }

    func testEditingACommentReplacesItAndEmptyingTheLastOneDeletesThePin() throws {
        var core = core(pins: [pin(1, 500, 300, "First")], nextPin: 2)
        let id = try XCTUnwrap(core.drawing.pins.first?.id)
        core.click(510, 290, count: 2)
        XCTAssertEqual(core.composer?.pin, id)
        _ = core.reduce(.composer(.edit(0)))
        XCTAssertEqual(core.composer, Core.Composer(pin: id, editing: 0, draft: "First"))
        write(&core, "Changed")
        _ = core.reduce(.composer(.post))
        XCTAssertEqual(core.drawing.pins.first?.comments.map(\.text), ["Changed"])
        XCTAssertEqual(core.undoTitle, "Undo Typing")
        _ = core.reduce(.composer(.edit(0)))
        write(&core, "")
        _ = core.reduce(.composer(.post))
        XCTAssertEqual(core.drawing.pins, [])
        XCTAssertNil(core.composer)
        XCTAssertEqual(core.drawing.nextPin, 2)
        core.key(.character("z"), .command)
        XCTAssertEqual(core.drawing.pins.first?.comments.map(\.text), ["Changed"])
    }

    func testDeleteTakesAnAgentsCommentAsOneStepAndTheOnlyCommentLeftTakesThePinWithIt() throws {
        let answered = Pin(id: UUID(), number: 1, place: .point(CGPoint(x: 500, y: 300)),
                           comments: [Pin.Comment(text: "Too tight"), Pin.Comment(text: "Fixed", agent: true, agentName: "claude")])
        var core = core(pins: [answered], nextPin: 2)
        _ = core.reduce(.composer(.open(answered.id)))
        _ = core.reduce(.composer(.delete(1)))
        XCTAssertEqual(core.drawing.pins.first?.comments.map(\.text), ["Too tight"])
        XCTAssertEqual(core.composer, Core.Composer(pin: answered.id, editing: nil, draft: ""))
        XCTAssertEqual(core.undoTitle, "Undo Delete")
        _ = core.reduce(.composer(.delete(0)))
        XCTAssertEqual(core.drawing.pins, [])
        XCTAssertNil(core.composer)
        XCTAssertEqual(core.drawing.nextPin, 2)
        core.key(.character("z"), .command)
        XCTAssertEqual(core.drawing.pins.first?.comments.map(\.text), ["Too tight"])
        core.key(.character("z"), .command)
        XCTAssertEqual(core.drawing.pins, [answered])
    }

    func testTheFirstPinsPopoverOpensWithoutTheKeysOrTheSelectionAndEscClosesItBeforeTheEditor() {
        let mark = Mark(geometry: .rectangle(CGRect(x: 100, y: 100, width: 200, height: 100)))
        let second = pin(2, 700, 400), first = pin(1, 500, 300)
        var core = core([mark], pins: [second, first], nextPin: 3)
        _ = core.reduce(.setTool(.select))
        core.selection = [mark.id]
        _ = core.reduce(.composer(.openFirst))
        XCTAssertEqual(core.composer, Core.Composer(pin: first.id, draft: "", takesKeys: false))
        XCTAssertEqual(core.selection, [mark.id])
        XCTAssertFalse(core.key(.escape).contains(.close))
        XCTAssertNil(core.composer)
        XCTAssertEqual(core.drawing.pins, [second, first])
        XCTAssertEqual(core.undoTitle, "Undo")
        XCTAssertTrue(core.key(.escape).contains(.close))
    }

    func testAfterEmptyingOneCommentAClickOnALaterOneEditsThatOneAndAnUnchangedOneReturnsToANewComment() throws {
        let three = Pin(id: UUID(), number: 1, place: .point(CGPoint(x: 500, y: 300)),
                        comments: ["A", "B", "C"].map { Pin.Comment(text: $0) })
        var core = core(pins: [three], nextPin: 2)
        _ = core.reduce(.composer(.open(three.id)))
        _ = core.reduce(.composer(.edit(0)))
        write(&core, "")
        _ = core.reduce(.composer(.edit(2)))
        XCTAssertEqual(core.drawing.pins.first?.comments.map(\.text), ["B", "C"])
        XCTAssertEqual(core.composer, Core.Composer(pin: three.id, editing: 1, draft: "C"))
        _ = core.reduce(.composer(.post))
        XCTAssertEqual(core.composer, Core.Composer(pin: three.id, editing: nil, draft: ""))
    }

}
