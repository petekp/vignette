import XCTest

extension EditorCorePinsTests {
    func testAPressOnATeardropBesideAMarkSelectsThePinAndOneOnTheMarkSelectsTheMark() throws {
        let box = Mark(geometry: .rectangle(CGRect(x: 520, y: 260, width: 200, height: 200)))
        var core = core([box], pins: [pin(1, 500, 300)], nextPin: 2)
        let id = try XCTUnwrap(core.drawing.pins.first?.id)
        core.click(510, 286)
        XCTAssertEqual(core.selection, [id])
        XCTAssertEqual(core.composer?.pin, id)
        core.click(620, 260)
        XCTAssertEqual(core.selection, [box.id])
        XCTAssertNil(core.composer)
        XCTAssertEqual(core.drawing.pins.count, 1)
        core.click(800, 500)
        XCTAssertEqual(core.drawing.pins.count, 2, "the Comment tool places a pin away from marks and pins")
    }

    func testAPressWhereTwoPinsOverlapTakesTheNewerOneUntilTheOtherIsSelected() {
        let side = core().pinSide
        let first = pin(1, 500, 300), newer = pin(2, 500 + side * 0.9, 300)
        var core = core(pins: [first, newer], nextPin: 3)
        let shared = CGPoint(x: 500 + side * 0.95, y: 300 - side / 2)
        XCTAssertEqual(core.pinTarget(at: shared), .pin(newer.id))
        core.click(500 + side * 0.3, 300 - side / 2)
        XCTAssertEqual(core.selection, [first.id])
        XCTAssertEqual(core.pinTarget(at: shared), .pin(first.id))
    }

    func testPinsClusterWhenTheirBodiesOverlapAndZoomingInPullsThemApart() {
        let near = [pin(1, 500, 300), pin(2, 506, 300), pin(3, 300, 300), pin(4, 300, 300)]
        var core = core(pins: near, nextPin: 5)
        XCTAssertEqual(core.pinPlacement.clusters.map(\.label).sorted(), ["1 · 2", "3 · 4"])
        _ = core.reduce(.zoomChanged(2))
        XCTAssertEqual(core.pinPlacement.clusters.map(\.label).sorted(), ["1 · 2", "3 · 4"])
        _ = core.reduce(.zoomChanged(4))
        XCTAssertEqual(core.pinPlacement.clusters.map(\.label), ["3 · 4"])
        _ = core.reduce(.zoomChanged(50))
        XCTAssertEqual(core.pinPlacement.clusters.map(\.label), ["3 · 4"], "pins on one point stay a cluster")
        XCTAssertEqual(core.pinPlacement.drops.map(\.number), [1, 2])
    }

    func testResolvingOneClusteredPinChangesTheDrawnAndClickableTeardropsTogether() throws {
        let left = pin(1, 300, 300), right = pin(2, 308, 300)
        var core = core(pins: [left, right], nextPin: 3)
        XCTAssertEqual(core.pinPlacement.clusters.first?.pins, [left.id, right.id])
        let answer = try AgentPin.parse(#"[{"pin":1,"text":"Fixed","resolve":true}]"#)
        let change = AgentPin.join(answer, by: AgentAuthor(agent: "claude"), onto: core.drawingForHost)
        _ = core.reduce(.agentMarks([], pins: change))
        XCTAssertTrue(core.pinPlacement.clusters.isEmpty)
        let drops = core.pinPlacement.drops
        XCTAssertEqual(drops.map(\.resolved), [true, false])
        let second = try XCTUnwrap(drops.last)
        XCTAssertEqual(core.pinTarget(at: CGPoint(x: second.square.midX, y: second.square.midY)), .pin(right.id))
        core.key(.character("z"), .command)
        XCTAssertEqual(core.pinPlacement.clusters.first?.pins, [left.id, right.id])
    }

    func testAClusterPastThreeCountsTheRestAndAClickListsItsPins() throws {
        var core = core(pins: (1...5).map { pin($0, 400, 300) }, nextPin: 6)
        let cluster = try XCTUnwrap(core.pinPlacement.clusters.first)
        XCTAssertEqual(cluster.label, "1 · 2 · 3 +2")
        let shown = core.click(cluster.frame.midX, cluster.frame.midY)
        XCTAssertTrue(shown.contains(.showCluster(cluster.pins, at: cluster.frame)))
        XCTAssertEqual(core.drawing.pins.count, 5)
        _ = core.reduce(.composer(.open(cluster.pins[3])))
        XCTAssertEqual(core.composer?.pin, cluster.pins[3])
        XCTAssertEqual(core.pinPlacement.clusters.map(\.label), ["1 · 2 · 3 +1"], "the open pin leaves its cluster")
    }

    func testShiftReturnPlacesAPinInTheMiddleOfTheViewAndOpensASelectedOne() throws {
        var core = core()
        _ = core.reduce(.viewChanged(visible: CGRect(x: 200, y: 100, width: 400, height: 200)))
        core.key(.returnKey, .shift)
        XCTAssertEqual(core.drawing.pins.first?.tip, CGPoint(x: 400, y: 200))
        write(&core, "Middle")
        _ = core.reduce(.composer(.close))
        core.key(.returnKey, .option)
        XCTAssertEqual(core.composer?.pin, try XCTUnwrap(core.drawing.pins.first?.id))
    }

    func testAHandleResizesTheOpenPinsAreaWithItsPopoverOpenAndANewPinStillGoesWhenClosedEmpty() throws {
        var core = core()
        core.drag(from: (300, 200), to: (100, 100))
        let id = try XCTUnwrap(core.composer?.pin)
        XCTAssertEqual(core.drawing.pins.first?.place, .area(CGRect(x: 100, y: 100, width: 200, height: 100), tip: .topLeft))
        XCTAssertEqual(core.activePins, [id])
        core.drag(from: (300, 200), to: (340, 230))
        XCTAssertEqual(core.composer?.pin, id)
        XCTAssertEqual(core.drawing.pins.first?.place, .area(CGRect(x: 100, y: 100, width: 240, height: 130), tip: .topLeft))
        _ = core.reduce(.composer(.close))
        XCTAssertEqual(core.drawing.pins, [])
        XCTAssertEqual(core.undoTitle, "Undo")

        core.drag(from: (300, 200), to: (100, 100))
        core.drag(from: (300, 200), to: (340, 230))
        write(&core, "Wider")
        _ = core.reduce(.composer(.close))
        XCTAssertEqual(core.drawing.pins.first?.place, .area(CGRect(x: 100, y: 100, width: 240, height: 130), tip: .topLeft))
        XCTAssertEqual(core.undoTitle, "Undo Comment")

        core.drag(from: (340, 230), to: (60, 60))
        XCTAssertEqual(core.drawing.pins.first?.place, .area(CGRect(x: 60, y: 60, width: 40, height: 40), tip: .bottomRight))
    }

    func testAnAnswerResolvesOrReopensTheSamePinInTheEditorAndOnRedo() throws {
        let initial = pin(1, 100, 200)
        var core = core(pins: [initial], nextPin: 2)
        let author = AgentAuthor(agent: "claude")
        for resolve in [true, false] {
            let before = core.drawing.pins
            let text = resolve ? "Fixed" : "Still needed?"
            let answer = try AgentPin.parse(#"[{"pin":"\#(initial.id)","text":"\#(text)","resolve":\#(resolve)}]"#)
            let joined = AgentPin.join(answer, by: author, onto: core.drawingForHost)
            _ = core.reduce(.agentMarks([], pins: joined))
            let after = core.drawingForHost
            XCTAssertEqual(after.pins.first?.resolved, resolve ? author.resolution : nil)
            XCTAssertEqual(after.pins.first?.comments.last?.text, text)
            XCTAssertEqual(after.handedOver.pins.map(\.id), resolve ? [] : [initial.id])
            core.key(.character("z"), .command)
            XCTAssertEqual(core.drawing.pins, before)
            core.key(.character("z"), [.command, .shift])
            XCTAssertEqual(core.drawingForHost.pins, after.pins)
        }
    }

    func testAnAgentsPinsJoiningWhileThePersonPlacesOrMovesAPinStayAndUndoApart() throws {
        let area = Pin.Place.area(CGRect(x: 100, y: 100, width: 200, height: 100), tip: .bottomRight)
        let mine = Pin(id: UUID(), number: 1, place: area, comments: [Pin.Comment(text: "This box")])
        var core = core(pins: [mine], nextPin: 2)
        core.click(700, 400)
        let author = AgentAuthor(agent: "claude")
        let first = try AgentPin.parse(#"[{"x":0.8,"y":0.2,"text":"Here"},{"pin":1,"text":"Fixed"}]"#)
        _ = core.reduce(.agentMarks([], pins: AgentPin.join(first, by: author, onto: core.drawingForHost)))
        _ = core.reduce(.composer(.close))
        XCTAssertEqual(core.drawing.pins.map(\.number), [1, 2], "closing the person's empty new pin leaves the agent's")
        XCTAssertEqual(core.drawing.pins.first?.comments.map(\.text), ["This box", "Fixed"])

        core.press(310, 190)
        core.dragTo(360, 240)
        let moved = core.drawing.pins.first?.place
        let second = try AgentPin.parse(#"[{"pin":1,"text":"And here","resolve":true}]"#)
        _ = core.reduce(.agentMarks([], pins: AgentPin.join(second, by: author, onto: core.drawingForHost)))
        XCTAssertEqual(core.drawing.pins.first?.place, moved)
        XCTAssertEqual(core.drawing.pins.first?.isResolved, true)
        XCTAssertEqual(core.drawingForHost.pins.first?.place, area, "the host gets the answer on the pin as it was before the drag")
        XCTAssertEqual(core.drawingForHost.pins.first?.comments.count, 3)
        core.release(360, 240)
        XCTAssertEqual(core.drawing.pins.first?.place, .area(CGRect(x: 150, y: 150, width: 200, height: 100), tip: .bottomRight))
        XCTAssertEqual(core.undoTitle, "Undo Move")
        core.key(.character("z"), .command)
        XCTAssertEqual(core.drawing.pins.first?.place, area)
        XCTAssertEqual(core.drawing.pins.first?.comments.count, 3, "undoing the move leaves the answer")
        XCTAssertEqual(core.drawing.pins.first?.isResolved, true)
        XCTAssertEqual(core.undoTitle, "Undo Claude's Marks")
        core.key(.character("z"), .command)
        XCTAssertEqual(core.drawing.pins.first?.isResolved, false)
        XCTAssertEqual(core.drawing.pins.first?.comments.map(\.text), ["This box", "Fixed"])
        XCTAssertEqual(core.drawing.pins.first?.place, area)
    }

    func testADragWithTheCommentToolPlacesAnAreaPinThatMovesAndResizes() throws {
        var core = core()
        core.drag(from: (100, 100), to: (300, 200))
        let id = try XCTUnwrap(core.drawing.pins.first?.id)
        XCTAssertEqual(core.drawing.pins.first?.place, .area(CGRect(x: 100, y: 100, width: 200, height: 100), tip: .bottomRight))
        write(&core, "This box")
        _ = core.reduce(.composer(.close))
        core.drag(from: (310, 190), to: (360, 240))
        XCTAssertEqual(core.drawing.pins.first?.place, .area(CGRect(x: 150, y: 150, width: 200, height: 100), tip: .bottomRight))
        XCTAssertEqual(core.selection, [id])
        core.key(.right)
        XCTAssertEqual(core.drawing.pins.first?.tip, CGPoint(x: 351, y: 250))
        core.key(.delete)
        XCTAssertEqual(core.drawing.pins, [])
    }
}
