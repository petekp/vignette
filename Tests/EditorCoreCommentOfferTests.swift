import XCTest

final class EditorCoreCommentOfferTests: XCTestCase {
    typealias Core = EditorCore
    private static let image = PixelSize(width: 1000, height: 600)

    private func core(_ marks: [Mark] = [], nextPin: Int = 1) -> Core {
        var core = Core()
        _ = core.reduce(.open(Drawing(key: "/tmp/shot.png", pixels: Self.image, pointScale: 1, marks: marks, pins: [], nextPin: nextPin),
                              style: .standard, metrics: .standard, markStyle: .standard))
        _ = core.reduce(.viewChanged(visible: Self.image.bounds))
        _ = core.reduce(.setTool(.rectangle))
        return core
    }

    private func write(_ core: inout Core, _ words: String) {
        _ = core.reduce(.composer(.changed(words)))
    }

    private func middle(_ rect: CGRect?) throws -> CGPoint {
        let rect = try XCTUnwrap(rect)
        return CGPoint(x: rect.midX, y: rect.midY)
    }

    func testOnlyABoxJustDrawnOffersToBecomeACommentAndTheNextPressKeyOrToolbarPressEndsIt() throws {
        var core = self.core()
        core.drag(from: (100, 100), to: (300, 200))
        let offer = try XCTUnwrap(core.commentOffer)
        XCTAssertEqual(offer.corner, .bottomRight)
        XCTAssertGreaterThan(offer.tip.x, 300)
        core.move(600, 400)
        XCTAssertNotNil(core.commentOffer)
        _ = core.reduce(.toolbarPressed)
        XCTAssertNil(core.commentOffer)

        var pressed = self.core()
        pressed.drag(from: (300, 200), to: (100, 100))
        XCTAssertEqual(pressed.commentOffer?.corner, .topLeft)
        pressed.click(600, 400)
        XCTAssertNil(pressed.commentOffer)

        var keyed = self.core()
        keyed.drag(from: (100, 100), to: (300, 200))
        keyed.key(.character("a"))
        XCTAssertNil(keyed.commentOffer, "a held tool letter may begin the box's note, so the offer gives way")
        keyed.key(.escape)
        XCTAssertNil(keyed.commentOffer)

        var arrow = self.core()
        _ = arrow.reduce(.setTool(.arrow))
        arrow.drag(from: (100, 100), to: (300, 200))
        XCTAssertNil(arrow.commentOffer)

        let earlier = Mark(id: UUID(), geometry: .rectangle(CGRect(x: 100, y: 100, width: 200, height: 100)))
        var opened = self.core([earlier])
        opened.click(200, 100)
        XCTAssertEqual(opened.selection, [earlier.id])
        XCTAssertNil(opened.commentOffer)
    }

    func testAPressOnTheOfferMakesTheBoxAnAreaPinWithItsPopoverOpenAndItsFirstCommentIsOneUndoStep() throws {
        var core = self.core(nextPin: 3)
        core.drag(from: (300, 200), to: (100, 100))
        let box = try XCTUnwrap(core.drawing.marks.first)
        guard case .rectangle(let frame) = box.geometry else { return XCTFail("no box") }
        let at = try middle(core.commentOffer?.hitArea)
        core.move(at.x, at.y)
        XCTAssertEqual(core.commentOffer?.hovered, true)
        XCTAssertEqual(core.cursor, .arrow)
        let pressed = core.click(at.x, at.y)
        let pin = try XCTUnwrap(core.drawing.pins.first)
        XCTAssertEqual(core.drawing.marks, [])
        XCTAssertEqual(pin.place, .area(frame, tip: .topLeft))
        XCTAssertEqual(core.selection, [pin.id])
        XCTAssertEqual(core.composer?.pin, pin.id)
        XCTAssertEqual(core.composer?.takesKeys, true)
        XCTAssertTrue(pressed.contains(.composer(core.composer)))
        XCTAssertEqual(core.tool, .rectangle)
        XCTAssertEqual(core.drawingForHost.marks, [box], "until a comment is posted the host keeps the box")
        XCTAssertEqual(core.drawingForHost.pins, [])

        write(&core, "Too loose")
        let posted = core.reduce(.composer(.post))
        XCTAssertTrue(posted.contains(.announce("Pin 3 added")))
        XCTAssertEqual(core.drawing.pins.map(\.number), [3])
        XCTAssertEqual(core.drawingForHost.marks, [])
        XCTAssertEqual(core.undoTitle, "Undo Convert to Comment")
        core.key(.character("z"), .command)
        XCTAssertEqual(core.drawing.marks, [box])
        XCTAssertEqual(core.drawing.pins, [])
        XCTAssertEqual(core.selection, [box.id])
        XCTAssertEqual(core.undoTitle, "Undo Rectangle")
    }

    func testAMadeCommentClosedOrUndoneWithNothingPostedGivesTheBoxBack() throws {
        var core = self.core()
        core.drag(from: (100, 100), to: (300, 200))
        let box = core.drawing.marks
        core.key(.returnKey, .shift)
        XCTAssertEqual(core.drawing.marks, [])
        XCTAssertEqual(core.drawing.pins.count, 1)
        _ = core.reduce(.composer(.close))
        XCTAssertEqual(core.drawing.marks, box)
        XCTAssertEqual(core.drawing.pins, [])
        XCTAssertEqual(core.selection, Set(box.map(\.id)))
        XCTAssertNil(core.commentOffer)
        XCTAssertEqual(core.undoTitle, "Undo Rectangle")

        var undone = self.core()
        undone.drag(from: (100, 100), to: (300, 200))
        let drawn = undone.drawing.marks
        _ = undone.reduce(.makeComment)
        XCTAssertEqual(undone.drawing.pins.count, 1)
        XCTAssertEqual(undone.undoTitle, "Undo Convert to Comment")
        let effects = undone.key(.character("z"), .command)
        XCTAssertTrue(effects.contains(.announce("Undo Convert to Comment")))
        XCTAssertEqual(undone.drawing.marks, drawn)
        XCTAssertEqual(undone.drawing.pins, [])
        XCTAssertEqual(undone.undoTitle, "Undo Rectangle")
    }

    func testTheBoxsCornerHandleWinsAPressWhereItMeetsTheOffer() throws {
        var core = self.core()
        core.drag(from: (100, 100), to: (300, 200))
        let offer = try XCTUnwrap(core.commentOffer)
        let handle = try XCTUnwrap(core.overlay.handles.first { $0.position == .bottomRight })
        let overlap = handle.hitArea.intersection(offer.hitArea)
        XCTAssertFalse(overlap.isNull, "the offer sits beside the corner square, so their hit areas meet")
        core.press(overlap.midX, overlap.midY)
        XCTAssertEqual(core.drawing.pins, [])
        XCTAssertEqual(core.gesture?.press.target, .handle(offer.box, .bottomRight, click: .nothing))
    }
}
