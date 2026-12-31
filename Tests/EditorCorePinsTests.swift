import XCTest

final class EditorCorePinsTests: XCTestCase {
    typealias Core = EditorCore
    private static let image = PixelSize(width: 1000, height: 600)

    func core(_ marks: [Mark] = [], pins: [Pin] = [], nextPin: Int = 1, zoom: CGFloat = 1) -> Core {
        var core = Core()
        _ = core.reduce(.open(Drawing(key: "/tmp/shot.png", pixels: Self.image, pointScale: 1, marks: marks, pins: pins, nextPin: nextPin),
                              style: .standard, metrics: .standard, markStyle: .standard))
        _ = core.reduce(.viewChanged(visible: Self.image.bounds))
        _ = core.reduce(.zoomChanged(zoom))
        _ = core.reduce(.setTool(.comment))
        return core
    }

    func pin(_ number: Int, _ x: CGFloat, _ y: CGFloat, _ text: String = "Too tight") -> Pin {
        Pin(id: UUID(), number: number, place: .point(CGPoint(x: x, y: y)), comments: [Pin.Comment(text: text)])
    }

    func write(_ core: inout Core, _ words: String) {
        _ = core.reduce(.composer(.changed(words)))
    }

    func testTheCommentToolsPointerOverThePictureIsItsOwnAndOverAPinIsTheArrow() {
        var core = core(pins: [pin(1, 500, 300)])
        core.move(200, 200)
        XCTAssertEqual(core.cursor, .comment(MarkStyle.standard.pin.personColor))
        core.move(512, 288)
        XCTAssertEqual(core.cursor, .arrow)
        _ = core.reduce(.setTool(.rectangle))
        core.move(200, 200)
        XCTAssertEqual(core.cursor, .crosshair)
    }

    func testAClickPlacesAPinWhoseFirstCommentGivesItTheNextNumber() throws {
        var core = core(nextPin: 4)
        let placed = core.click(500, 300)
        let id = try XCTUnwrap(core.drawing.pins.first?.id)
        XCTAssertTrue(placed.contains(.composer(Core.Composer(pin: id, editing: nil, draft: ""))))
        XCTAssertEqual(core.drawing.pins.first?.number, 0)
        XCTAssertEqual(core.drawingForHost.pins, [])
        write(&core, "Too tight")
        let posted = core.reduce(.composer(.post))
        XCTAssertEqual(core.drawing.pins.map(\.number), [4])
        XCTAssertEqual(core.drawing.nextPin, 5)
        XCTAssertEqual(core.drawing.pins.first?.comments.map(\.text), ["Too tight"])
        XCTAssertTrue(posted.contains(.announce("Pin 4 added")))
        XCTAssertEqual(core.composer, Core.Composer(pin: id, editing: nil, draft: ""))
        XCTAssertEqual(core.undoTitle, "Undo Comment")
    }

    func testAClickOnAPinOpensItsPopoverWithAnyToolAndAShiftClickOnlySelects() {
        let first = pin(1, 500, 300)
        var core = core(pins: [first], nextPin: 2)
        core.click(512, 288)
        XCTAssertEqual(core.composer, Core.Composer(pin: first.id, editing: nil, draft: ""))
        XCTAssertEqual(core.selection, [first.id])
        write(&core, "Draft")
        _ = core.press(512, 288, count: 2)
        _ = core.release(512, 288)
        XCTAssertEqual(core.composer?.draft, "Draft", "a double-click's second press leaves the popover open")
        core.click(512, 288)
        XCTAssertNil(core.composer, "a click on the open pin closes its popover")
        core.click(512, 288, .shift)
        XCTAssertNil(core.composer)
        _ = core.reduce(.setTool(.select))
        core.click(512, 288)
        XCTAssertEqual(core.composer, Core.Composer(pin: first.id, editing: nil, draft: ""))
        XCTAssertEqual(core.selection, [first.id])
        core.click(512, 288)
        XCTAssertNil(core.composer)
        core.click(100, 100)
        core.click(512, 288, .shift)
        XCTAssertNil(core.composer)
        XCTAssertEqual(core.selection, [first.id])
    }

    func testACommentToolPressOnOneOfSeveralSelectedPinsKeepsThemSelectedForADrag() {
        let first = pin(1, 500, 300), second = pin(2, 200, 300)
        var core = core(pins: [first, second], nextPin: 3)
        core.click(512, 288, .shift)
        core.click(212, 288, .shift)
        XCTAssertEqual(core.selection, [first.id, second.id])
        _ = core.press(512, 288)
        XCTAssertEqual(core.selection, [first.id, second.id])
    }

    func testReturnInAnEmptyComposerClosesItAndKeepsThePinSelected() throws {
        var core = core()
        core.click(500, 300)
        write(&core, "One")
        _ = core.reduce(.composer(.post))
        write(&core, "Two")
        _ = core.reduce(.composer(.post))
        let closed = core.reduce(.composer(.post))
        let pin = try XCTUnwrap(core.drawing.pins.first)
        XCTAssertEqual(pin.comments.map(\.text), ["One", "Two"])
        XCTAssertNil(core.composer)
        XCTAssertTrue(closed.contains(.composer(nil)))
        XCTAssertEqual(core.selection, [pin.id])
    }

    func testClosingPostsTheOfferedNameAndTheNextCommentStartsWithoutIt() {
        let first = pin(1, 500, 300)
        var core = core(pins: [first], nextPin: 2)
        core.click(512, 288)
        _ = core.reduce(.composer(.changed("fix @cl", offered: "fix @Claude")))
        core.click(200, 200)
        XCTAssertEqual(core.pin(first.id)?.comments.map(\.text), ["Too tight", "fix @Claude"])
        _ = core.reduce(.composer(.open(first.id)))
        _ = core.reduce(.composer(.close))
        XCTAssertEqual(core.pin(first.id)?.comments.map(\.text), ["Too tight", "fix @Claude"])
    }

    func testATagAloneIsNeverPostedAndLeavesAnEditedCommentAsItWas() throws {
        let first = pin(1, 500, 300)
        let tag = EditorCore.ComposerInput.changed("@Claude", isOnlyTag: true)
        for leaving in [EditorCore.ComposerInput.close, .finish, .resolve, .edit(0), .delete(0)] {
            var core = core(pins: [first], nextPin: 2)
            core.click(512, 288)
            _ = core.reduce(.composer(tag))
            _ = core.reduce(.composer(.post))
            XCTAssertEqual(core.composer?.draft, "@Claude", "\(leaving)")
            _ = core.reduce(.composer(leaving))
            XCTAssertEqual(core.pin(first.id)?.comments.map(\.text), leaving == .delete(0) ? nil : ["Too tight"], "\(leaving)")
        }
        var core = core(pins: [first], nextPin: 2)
        core.click(512, 288)
        _ = core.reduce(.composer(.edit(0)))
        _ = core.reduce(.composer(tag))
        _ = core.reduce(.composer(.close))
        XCTAssertEqual(core.pin(first.id)?.comments.map(\.text), ["Too tight"])
        core.click(100, 100)
        _ = core.reduce(.composer(tag))
        _ = core.reduce(.composer(.close))
        XCTAssertEqual(core.drawing.pins.map(\.id), [first.id])
    }

    func testANewPinClosedWithNothingPostedGoesAndTakesNoNumber() {
        var core = core()
        core.click(500, 300)
        write(&core, "   ")
        _ = core.reduce(.composer(.close))
        XCTAssertEqual(core.drawing.pins, [])
        XCTAssertEqual(core.drawing.nextPin, 1)
        XCTAssertEqual(core.selection, [])
        XCTAssertEqual(core.undoTitle, "Undo")
        core.click(500, 300)
        core.click(100, 100)
        XCTAssertEqual(core.drawing.pins.count, 1, "a press elsewhere closes the first new pin and places another")
    }
}
