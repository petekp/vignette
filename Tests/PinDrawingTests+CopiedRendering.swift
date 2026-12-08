import AppKit
import XCTest

extension PinDrawingTests {
    func testACopiedRenderingListsTheCommentsBelowAWideScreenshotAndBesideATallOne() throws {
        let (shot, drawing) = try pinned()
        let image = try XCTUnwrap(NSBitmapImageRep(data: Rendering.png(of: drawing, imageAt: shot, style: .standard, markStyle: .standard,
                                                                       layout: .withComments(textSize: 17))))
        XCTAssertEqual(image.pixelsWide, 300)
        XCTAssertGreaterThan(image.pixelsHigh, 200)
        XCTAssertTrue(isBlue(image, at: CGPoint(x: 250, y: 50)))
        XCTAssertTrue(isPinBlue(image, at: try bodyPoint(of: drawing)))
        XCTAssertTrue(isPinBlue(image, at: CGPoint(x: 17 + 24 * 0.2, y: 200 + 17 + 17 * 0.6 + 12)), "the row starts with the pin's teardrop")
        XCTAssertTrue(hasInk(image, in: CGRect(x: 60, y: 200, width: 240, height: image.pixelsHigh - 200)), "the comment is written")
        XCTAssertTrue(isWhite(image, at: CGPoint(x: 290, y: image.pixelsHigh - 3)))

        let (tallShot, tall) = try pinned("Tall", width: 200, height: 300)
        let beside = try XCTUnwrap(NSBitmapImageRep(data: Rendering.png(of: tall, imageAt: tallShot, style: .standard, markStyle: .standard,
                                                                        layout: .withComments(textSize: 17))))
        XCTAssertEqual(beside.pixelsHigh, 300)
        XCTAssertGreaterThan(beside.pixelsWide, 200)
        XCTAssertTrue(isBlue(beside, at: CGPoint(x: 150, y: 250)))
        XCTAssertTrue(hasInk(beside, in: CGRect(x: 240, y: 0, width: beside.pixelsWide - 240, height: 80)))
    }

    func testADrawingWithoutPinsCopiesAtTheScreenshotsSize() throws {
        let (shot, pinnedDrawing) = try pinned()
        var drawing = pinnedDrawing
        drawing.pins = []
        drawing.marks = [Mark(geometry: .rectangle(CGRect(x: 30, y: 20, width: 40, height: 30)))]
        let copied = try XCTUnwrap(NSBitmapImageRep(data: Rendering.png(of: drawing, imageAt: shot, style: .standard, markStyle: .standard,
                                                                        layout: .withComments(textSize: 17))))
        XCTAssertEqual([copied.pixelsWide, copied.pixelsHigh], [300, 200])
        XCTAssertTrue(isRed(copied, at: CGPoint(x: 30, y: 35)))
    }

    func testAMarkOnTheEdgeStaysOutOfTheCommentList() throws {
        let (shot, pinnedDrawing) = try pinned()
        var drawing = pinnedDrawing
        drawing.marks = [Mark(geometry: .rectangle(CGRect(x: 0, y: 150, width: 300, height: 50)))]
        let image = try XCTUnwrap(NSBitmapImageRep(data: Rendering.png(of: drawing, imageAt: shot, style: .standard, markStyle: .standard,
                                                                       layout: .withComments(textSize: 17))))
        XCTAssertTrue(isWhite(image, at: CGPoint(x: 250, y: 201)))
        XCTAssertTrue(isWhite(image, at: CGPoint(x: 250, y: 204)))
    }

    func testTheCommentListStopsAtItsCapAndSaysHowManyAreLeft() throws {
        let long = String(repeating: "A comment that goes on. ", count: 80)
        let (shot, drawing) = try pinned(pins: (1...99).map { pin($0, .point(CGPoint(x: 100, y: 100)), long) })
        let image = try XCTUnwrap(NSBitmapImageRep(data: Rendering.png(of: drawing, imageAt: shot, style: .standard, markStyle: .standard,
                                                                       layout: .withComments(textSize: 17))))
        XCTAssertLessThanOrEqual(image.pixelsHigh, 200 + Int(CommentList.smallestCap / 300) + 1)
        XCTAssertTrue(hasInk(image, in: CGRect(x: 17, y: image.pixelsHigh - 60, width: 100, height: 50)), "the last line says how many did not fit")

        let (tallShot, tall) = try pinned("Tall", width: 900, height: 5000, pins: (1...99).map { pin($0, .point(CGPoint(x: 100, y: 100)), long) })
        let beside = try XCTUnwrap(NSBitmapImageRep(data: Rendering.png(of: tall, imageAt: tallShot, style: .standard, markStyle: .standard,
                                                                        layout: .withComments(textSize: 17))))
        XCTAssertGreaterThan(beside.pixelsWide, 900)
        XCTAssertLessThanOrEqual(beside.pixelsHigh, Int(CommentList.smallestCap / (17 + 24 + 17 * 0.75 + 24 * 17 + 17)) + 1)
    }

    func testAMovedTeardropsLineRunsToItsPlaceButNotOverAPiecesNumber() throws {
        let (shot, pinnedDrawing) = try pinned(pins: [pin(1, .point(CGPoint(x: 150, y: 100)))])
        var drawing = pinnedDrawing
        drawing.pieceNumbers = [CGRect(x: 130, y: 80, width: 40, height: 40)]
        let drop = try XCTUnwrap(drawing.renderedTeardrops(markStyle: .standard).first)
        XCTAssertEqual(drop.drop.tip, CGPoint(x: 150, y: 66))
        let image = try XCTUnwrap(NSBitmapImageRep(data: Rendering.png(of: drawing, imageAt: shot, style: .standard, markStyle: .standard)))
        XCTAssertTrue(isPinBlue(image, at: CGPoint(x: 150, y: 78)))
        XCTAssertTrue(isBlue(image, at: CGPoint(x: 150, y: 95)))
    }

}
