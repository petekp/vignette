import AppKit
import XCTest

extension DrawingTests {
    func testATextIsMovedInsideAndOneTallerThanTheImageKeepsItsStart() throws {
        guard case .text(let moved)? = placed(.text(.init(origin: CGPoint(x: -20, y: 90), text: "Hello", size: 24))) else { return XCTFail() }
        let box = TextLayout(moved, imageWidth: 400, pointScale: 1, style: .standard).box
        XCTAssertEqual(moved.origin.x, 0)
        XCTAssertEqual(box.maxY, 100, accuracy: 0.001, "its bottom rests on the image's bottom edge")

        let tall = Mark.Text(origin: CGPoint(x: 50, y: 40), text: "one\ntwo\nthree\nfour", size: 24)
        guard case .text(let start)? = placed(.text(tall)) else { return XCTFail() }
        XCTAssertEqual(start.origin, CGPoint(x: 50, y: 0), "taller than the image: its first line shows")

        let atTheEdge = Mark.Text(origin: CGPoint(x: 395, y: 0), text: "Hello there", wrap: 800, size: 24)
        guard case .text(let cut)? = placed(.text(atTheEdge)) else { return XCTFail() }
        XCTAssertEqual(cut.wrap, 400, "a wrap width wider than the image is cut to it")
        XCTAssertEqual(TextLayout(cut, imageWidth: 400, pointScale: 1, style: .standard).box.maxX, 400, accuracy: 0.001, "and its tag moves in")
    }

    /// A text with less than 15% of the image's width to its right moves left instead of wrapping
    /// into a column of single characters.
    func testATextNearTheRightEdgeMovesLeftInsteadOfWrappingIntoAColumn() throws {
        let wide = PixelSize(width: 1600, height: 1000)
        func place(_ text: Mark.Text, in image: PixelSize, pointScale: CGFloat) throws -> (text: Mark.Text, layout: TextLayout) {
            let mark = try XCTUnwrap(Mark(geometry: .text(text)).placed(in: image, pointScale: pointScale, style: .standard))
            guard case .text(let placed) = mark.geometry else { throw MarkProblem("placing a text gave another kind of mark") }
            return (placed, TextLayout(placed, imageWidth: CGFloat(image.width), pointScale: pointScale, style: .standard))
        }

        let header = try place(Mark.Text(origin: CGPoint(x: 1560, y: 100), text: "The header should not scroll", size: 24), in: wide, pointScale: 2)
        XCTAssertEqual(header.layout.lines.count, 1)
        XCTAssertLessThan(header.text.origin.x, 1560)
        XCTAssertGreaterThanOrEqual(header.layout.box.minX, 0)
        XCTAssertLessThanOrEqual(header.layout.box.maxX, 1600 * 0.98 + 0.001, "its right edge is on the margin")
        XCTAssertEqual(header.text.origin.y, 100)

        let hello = try place(Mark.Text(origin: CGPoint(x: 380, y: 10), text: "Hello there", size: 24), in: image, pointScale: 1)
        XCTAssertEqual(hello.layout.lines.count, 1)
        XCTAssertLessThan(hello.text.origin.x, 380)

        // With 20% of the width to its right a text keeps its place and wraps there.
        let roomy = try place(Mark.Text(origin: CGPoint(x: 1248, y: 100), text: "The header should not scroll", size: 24), in: wide, pointScale: 2)
        XCTAssertEqual(roomy.text.origin.x, 1248)
        XCTAssertGreaterThan(roomy.layout.lines.count, 1)

        // A text with a wrap width keeps its x; one wider than the image starts at its left edge.
        let wrapped = Mark.Text(origin: CGPoint(x: 1560, y: 100), text: "The header", wrap: 30, size: 24)
        XCTAssertEqual(TextLayout.leftEdge(of: wrapped, imageWidth: 1600, pointScale: 2, style: .standard), 1560)
        // A long one moves left until its widest tag fits before the margin.
        let long = Mark.Text(origin: CGPoint(x: 1560, y: 100), text: String(repeating: "the header should not scroll ", count: 6), size: 24)
        let left = TextLayout.leftEdge(of: long, imageWidth: 1600, pointScale: 2, style: .standard)
        var moved = long
        moved.origin.x = left
        XCTAssertEqual(TextLayout(moved, imageWidth: 1600, pointScale: 2, style: .standard).box.maxX, 1600 * 0.98, accuracy: 0.001)
    }

    func testMarksShrinkWithAScreenshotSmallerThanTheScreenNoFurtherThanTheSmallestNoteText() {
        let rule = UITweaks().markScaleRule
        let laptop = DrawingScreen(scale: 2, size: CGSize(width: 1512, height: 982))
        func scale(_ width: Int, _ height: Int, on screen: DrawingScreen = laptop, rule: MarkScaleRule = rule) -> (mark: CGFloat, point: CGFloat) {
            rule.scale(for: PixelSize(width: width, height: height), on: screen)
        }
        XCTAssertEqual(scale(3024, 1964).mark, 1, "a full-screen capture")
        XCTAssertEqual(scale(6048, 3928).mark, 1, "a capture larger than the screen")
        XCTAssertEqual(scale(1280, 800).mark, 0.644, accuracy: 0.001, "640 by 400 pt: the fourth root of its share of the screen's area")
        XCTAssertEqual(scale(600, 400).mark, 16.0 / 34, accuracy: 1e-9, "300 by 200 pt: a 17 pt note at 2x reaches 16 px")
        XCTAssertEqual(scale(3000, 200).mark, 0.900, accuracy: 0.001, "a strip the reader shrinks by its long side keeps a note readable")
        XCTAssertEqual(scale(300, 200, on: DrawingScreen(scale: 1, size: CGSize(width: 1920, height: 1080))).mark, 16.0 / 17, accuracy: 1e-9,
                       "on a 1x screen 16 px is nearly a full-size note")
        XCTAssertEqual(scale(1280, 800).point, 2 * scale(1280, 800).mark, accuracy: 1e-9)
        var never = rule
        never.power = 0
        never.smallestNoteText = 0
        XCTAssertEqual(scale(600, 400, rule: never).mark, 1)
        var tiny = rule
        tiny.power = 4
        tiny.smallestNoteText = 0
        XCTAssertEqual(scale(100, 100, rule: tiny).point, Drawing.pointScales.lowerBound, accuracy: 1e-9, "never under the files' least point scale")
    }

    func testATweakRescalesTheOpenDrawingAtItsOwnBackingScaleAndANewTextSizeAloneLeavesIt() {
        let rule = UITweaks().markScaleRule
        let laptop = DrawingScreen(scale: 2, size: CGSize(width: 1512, height: 982))
        let external = CGSize(width: 1920, height: 1080)
        let drawing = Drawing(key: "Shot.png", pixels: PixelSize(width: 1280, height: 800), sizedFor: laptop, rule: rule)
        var steeper = rule
        steeper.power = 0.55
        let rescaled = AnnotationController.rescale(drawing, from: rule, to: steeper, screenSize: external)
        XCTAssertEqual(rescaled.map { $0.point / $0.mark } ?? 0, 2, accuracy: 1e-9, "the drawing was made at 2x")
        XCTAssertEqual(rescaled?.mark ?? 0, steeper.scale(for: drawing.pixels, on: DrawingScreen(scale: 2, size: external)).mark, accuracy: 1e-9)
        var floor = rule
        floor.smallestNoteText = 20
        XCTAssertNotNil(AnnotationController.rescale(drawing, from: rule, to: floor, screenSize: external))

        let floorBound = Drawing(key: "Small.png", pixels: PixelSize(width: 600, height: 400), sizedFor: laptop, rule: rule)
        var biggerText = rule
        biggerText.newTextSize = 24
        XCTAssertNil(AnnotationController.rescale(floorBound, from: rule, to: biggerText, screenSize: laptop.size))
        XCTAssertNil(AnnotationController.rescale(floorBound, from: rule, to: rule, screenSize: laptop.size))
    }

}
