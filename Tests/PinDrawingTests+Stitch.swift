import AppKit
import XCTest

extension PinDrawingTests {
    func testAStitchMakesItsPiecesPinsItsOwnInPieceOrderWithoutDrawingThem() throws {
        let area = CGRect(x: 20, y: 20, width: 60, height: 40)
        let (shot, drawing) = try pinned(pins: [pin(5, .area(area, tip: .topLeft), "Second"), pin(2, .point(CGPoint(x: 100, y: 150)), "First")])
        let (other, otherDrawing) = try pinned("Other", pins: [pin(1, .point(CGPoint(x: 200, y: 50)), "Third")])
        let composed = try XCTUnwrap(Stitch.compose([Stitch.Piece(url: shot, drawing: drawing), Stitch.Piece(url: other, drawing: otherDrawing)],
                                                    style: .standard, markStyle: .standard, longSideLimit: 10_000))
        XCTAssertEqual(composed.pins.map(\.number), [1, 2, 3])
        XCTAssertEqual(composed.pins.map { $0.comments.map(\.text) }, [["First"], ["Second"], ["Third"]])
        XCTAssertTrue(Set(composed.pins.map(\.id)).isDisjoint(with: (drawing.pins + otherDrawing.pins).map(\.id)))
        let plan = Stitch.layout([CGSize(width: 300, height: 200), CGSize(width: 300, height: 200)])
        let scale = composed.size.width / plan.size.width
        XCTAssertEqual(composed.pins[0].tip.x, (plan.frames[0].minX + 100) * scale, accuracy: 0.01)
        XCTAssertEqual(composed.pins[2].tip.y, (plan.frames[1].minY + 50) * scale, accuracy: 0.01)
        guard case .area(let moved, _) = composed.pins[1].place else { return XCTFail("the area pin lost its area") }
        XCTAssertEqual(moved.width, 60 * scale, accuracy: 0.01)
        XCTAssertEqual(composed.badges.count, 2)
        XCTAssertEqual(composed.badges[1].minY, plan.frames[1].minY * scale + composed.badges[1].height / 4, accuracy: 0.01)
        let image = try XCTUnwrap(NSBitmapImageRep(data: composed.png))
        let body = try bodyPoint(of: Drawing(key: "", pixels: drawing.pixels, pointScale: 1, marks: [], pins: [drawing.pins[1]]))
        XCTAssertFalse(isPinBlue(image, at: CGPoint(x: (plan.frames[0].minX + body.x) * scale, y: (plan.frames[0].minY + body.y) * scale)))
    }

    func testAStitchIsRefusedWhenAPieceHoldingPinsCannotBeRead() throws {
        let (shot, drawing) = try pinned()
        let (other, _) = try pinned("Other", pins: [])
        let unreadable = dir.appendingPathComponent("Gone.png")
        try Data("not an image".utf8).write(to: unreadable)
        let pieces = [Stitch.Piece(url: shot, drawing: drawing), Stitch.Piece(url: unreadable, drawing: nil), Stitch.Piece(url: other, drawing: nil)]
        let composed = try XCTUnwrap(Stitch.compose(pieces, style: .standard, markStyle: .standard, longSideLimit: 10_000))
        XCTAssertEqual(composed.unread, [unreadable])
        XCTAssertEqual(Stitch.refusal(pieces, composed)?.piece, unreadable)
        let unpinned = [Stitch.Piece(url: shot, drawing: nil)] + pieces.dropFirst()
        XCTAssertNil(Stitch.refusal(unpinned, try XCTUnwrap(Stitch.compose(unpinned, style: .standard, markStyle: .standard, longSideLimit: 10_000))))

        let crowded = try [pinned("Fifty", pins: (1...50).map { pin($0, .point(CGPoint(x: 100, y: 100))) }),
                           pinned("Fifty more", pins: (1...50).map { pin($0, .point(CGPoint(x: 100, y: 100))) })]
            .map { Stitch.Piece(url: $0.shot, drawing: $0.drawing) }
        let tooMany = try XCTUnwrap(Stitch.compose(crowded, style: .standard, markStyle: .standard, longSideLimit: 10_000))
        XCTAssertEqual(Stitch.refusal(crowded, tooMany)?.reason, "A stitch holds up to 99 pins. These hold 100.")
    }

}
