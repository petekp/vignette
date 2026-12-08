import AppKit
import XCTest

final class DrawingTests: XCTestCase {
    let image = PixelSize(width: 400, height: 100)

    // MARK: The validator

    /// Every refusal a mark from a drawing file or a paste can meet, one case each, named by the field.
    func testAFileMarkThatFailsNamesTheOneThingWrong() {
        let long = String(repeating: "x", count: MarkFields.maxTextLength + 1)
        let cases: [(String, String)] = [
            (#"["rectangle"]"#, "not an object"),
            (#"{"x": 1, "y": 1, "w": 5, "h": 5, "color": "red"}"#, "no type"),
            (#"{"type": "circle", "x": 1, "y": 1, "color": "red"}"#, "unknown type"),
            (#"{"type": "rectangle", "x": "1", "y": 1, "w": 5, "h": 5, "color": "red"}"#, "x must be a finite number"),
            (#"{"type": "rectangle", "x": true, "y": 1, "w": 5, "h": 5, "color": "red"}"#, "x must be a finite number"),
            (#"{"type": "rectangle", "x": 1, "w": 5, "h": 5, "color": "red"}"#, "y must be a finite number"),
            (#"{"type": "rectangle", "x": 1, "y": 1, "w": 0, "h": 5, "color": "red"}"#, "w must be more than 0"),
            (#"{"type": "ellipse", "x": 1, "y": 1, "w": 5, "h": -5, "color": "red"}"#, "h must be more than 0"),
            (#"{"type": "rectangle", "x": 1, "y": 1, "w": 5, "h": 5, "color": "red", "agent": 1}"#, "agent must be true or false"),
            (#"{"type": "arrow", "x": 1, "y": 1, "x2": 1, "y2": 1, "color": "red"}"#, "the arrow ends where it starts"),
            (#"{"type": "arrow", "x": 1, "y": 1, "x2": 5, "y2": 1, "bend": null, "color": "red"}"#, "bend must be a finite number"),
            (#"{"type": "arrow", "x": 1, "y": 1, "x2": 5, "y2": 1, "via": [1, 2], "color": "red"}"#, "via must be a list of [x, y] points"),
            (#"{"type": "arrow", "x": 1, "y": 1, "x2": 5, "y2": 1, "via": [[1, "2"]], "color": "red"}"#, "via must be a list of [x, y] points"),
            (#"{"type": "arrow", "x": 1, "y": 1, "x2": 5, "y2": 1, "via": [[1, 2, 3]], "color": "red"}"#, "via must be a list of [x, y] points"),
            (#"{"type": "arrow", "x": 1, "y": 1, "x2": 5, "y2": 1, "via": \#(Array(repeating: [2, 2], count: Mark.Arrow.maxVia + 1)), "color": "red"}"#,
             "via has more than 500 points"),
            (#"{"type": "text", "x": 1, "y": 1, "size": 24, "color": "red"}"#, "text is missing"),
            (#"{"type": "text", "x": 1, "y": 1, "text": " \n ", "size": 24, "color": "red"}"#, "text is missing"),
            (#"{"type": "text", "x": 1, "y": 1, "text": "\#(long)", "size": 24, "color": "red"}"#, "text is longer than 2000 characters"),
            (#"{"type": "text", "x": 1, "y": 1, "text": "a", "color": "red"}"#, "size must be a finite number"),
            (#"{"type": "text", "x": 1, "y": 1, "text": "a", "size": 0, "color": "red"}"#, "size must be more than 0"),
            (#"{"type": "text", "x": 1, "y": 1, "text": "a", "size": 1000.5, "color": "red"}"#, "size must be at most 1000"),
            (#"{"type": "text", "x": 1, "y": 1, "text": "a", "size": 1e300, "color": "red"}"#, "size must be at most 1000"),
            (#"{"type": "text", "x": 1, "y": 1, "text": "a", "size": 24, "wrap": 0, "color": "red"}"#, "wrap must be more than 0"),
        ]
        for (json, expected) in cases {
            let item = try! JSONSerialization.jsonObject(with: Data(json.utf8), options: .fragmentsAllowed)
            XCTAssertThrowsError(try Mark(validating: item), json) { error in
                XCTAssertTrue("\(error)".contains(expected), "\(json) gave \"\(error)\", wanted \"\(expected)\"")
            }
        }
        let longest = String(repeating: "字", count: MarkFields.maxTextLength)
        XCTAssertNoThrow(try Mark(validating: ["type": "text", "x": 1, "y": 1, "text": longest, "size": 1000, "color": "red"]))
    }

    /// One character can carry any number of combining marks, so the character count alone would
    /// let a single "a" hold megabytes.
    func testATextOverTheByteLimitIsRefusedWhateverItsCharacterCount() {
        let heavy = "a" + String(repeating: "\u{0301}", count: 2_000_000)
        XCTAssertEqual(heavy.count, 1)
        XCTAssertThrowsError(try Mark(validating: ["type": "text", "x": 1, "y": 1, "text": heavy, "size": 24, "color": "red"])) { error in
            XCTAssertTrue("\(error)".contains("text is longer than 100000 bytes"), "\(error)")
        }
    }

    func testAnOverflowingNumberBecomesNullOutsideStringsOnly() throws {
        let json = #"{"a": 1e999, "b": [-1E+400, 2.5e3, 0], "c": "1e999 \" 1e999", "d": -0.5}"#
        let object = try XCTUnwrap(DrawingJSON.object(from: Data(json.utf8)) as? [String: Any])
        XCTAssertTrue(object["a"] is NSNull)
        XCTAssertTrue((object["b"] as? [Any])?.first is NSNull)
        XCTAssertEqual((object["b"] as? [Any])?.dropFirst().compactMap { DrawingJSON.number($0) }, [2500, 0])
        XCTAssertEqual(object["c"] as? String, #"1e999 " 1e999"#)
        XCTAssertEqual(DrawingJSON.number(object["d"]), -0.5)
    }

    // MARK: Placing inside the image

    func placed(_ geometry: Mark.Geometry, in image: PixelSize? = nil) -> Mark.Geometry? {
        Mark(geometry: geometry).placed(in: image ?? self.image, pointScale: 1, style: .standard)?.geometry
    }

    func testAFrameIsMovedInsideAndCutWhenItIsLargerThanTheImage() {
        XCTAssertEqual(placed(.rectangle(CGRect(x: 10, y: 10, width: 30, height: 20))), .rectangle(CGRect(x: 10, y: 10, width: 30, height: 20)))
        XCTAssertEqual(placed(.rectangle(CGRect(x: -10, y: 90, width: 30, height: 20))), .rectangle(CGRect(x: 0, y: 80, width: 30, height: 20)))
        XCTAssertEqual(placed(.ellipse(CGRect(x: -20, y: 10, width: 450, height: 20))), .ellipse(CGRect(x: 0, y: 10, width: 400, height: 20)))
    }

    func testAnArrowIsMovedWhenItsEndsFitAndStoppedAtTheEdgeWhenNot() {
        XCTAssertEqual(placed(.arrow(.init(start: CGPoint(x: -10, y: 10), end: CGPoint(x: 40, y: 20)))),
                       .arrow(.init(start: CGPoint(x: 0, y: 10), end: CGPoint(x: 50, y: 20))), "moved: it still points the same way")
        XCTAssertEqual(placed(.arrow(.init(start: CGPoint(x: -50, y: 10), end: CGPoint(x: 450, y: 20)))),
                       .arrow(.init(start: CGPoint(x: 0, y: 10), end: CGPoint(x: 400, y: 20))))
        XCTAssertNil(placed(.arrow(.init(start: CGPoint(x: -900, y: 10), end: CGPoint(x: -420, y: 10)))),
                     "both ends stop at the same point on the edge, so nothing is left of it")
    }

    func testAFreehandArrowMovesInWholeWhenItsCurveFitsAndIsCutToTheImageWhenNot() throws {
        let arrow = Mark.Arrow(start: CGPoint(x: -30, y: 50), end: CGPoint(x: 100, y: 50), via: [CGPoint(x: 30, y: 20)])
        guard case .arrow(let moved)? = placed(.arrow(arrow)) else { return XCTFail() }
        XCTAssertEqual(moved.end.x - moved.start.x, 130, "moved, not squeezed")
        XCTAssertEqual(moved.via.count, 1)
        XCTAssertTrue(image.bounds.contains(moved.exactBody.bounds))

        let wide = Mark.Arrow(start: CGPoint(x: -30, y: 50), end: CGPoint(x: 500, y: 50), via: [CGPoint(x: 200, y: -200)])
        guard case .arrow(let cut)? = placed(.arrow(wide)) else { return XCTFail() }
        XCTAssertEqual(cut.start, CGPoint(x: 0, y: 50))
        XCTAssertEqual(cut.end, CGPoint(x: 400, y: 50))
        XCTAssertEqual(cut.via, [CGPoint(x: 200, y: 0)])
    }

    func testAFreehandArrowRoundTripsThroughAFileAndAnOlderReaderSeesItsEnds() throws {
        let arrow = Mark(geometry: .arrow(.init(start: CGPoint(x: 10, y: 20), end: CGPoint(x: 300, y: 80),
                                                via: [CGPoint(x: 100, y: 5.5), CGPoint(x: 200, y: 90)])))
        let data = try CopiedItems(pointScale: 2, marks: [arrow]).encoded()
        let object = try XCTUnwrap(DrawingJSON.object(from: data) as? [String: Any])
        let item = try XCTUnwrap((object["marks"] as? [Any])?.first as? [String: Any])
        XCTAssertEqual(item["via"] as? [[Double]], [[100, 5.5], [200, 90]])
        XCTAssertNil(item["bend"])
        XCTAssertEqual(try Mark(validating: item).geometry, arrow.geometry)
        // x, y, x2 and y2 are its ends, which is all a build from before `via` reads.
        XCTAssertEqual([item["x"], item["y"], item["x2"], item["y2"]].map { $0 as? Double }, [10, 20, 300, 80])
    }

    func testACurvedArrowsBendStopsWhereItsArcWouldLeaveTheImage() throws {
        let arrow = Mark.Arrow(start: CGPoint(x: 100, y: 50), end: CGPoint(x: 300, y: 50), bend: 500)
        guard case .arrow(let inside)? = placed(.arrow(arrow)) else { return XCTFail() }
        XCTAssertGreaterThan(inside.bend, 0, "the arrow still bows the way it did")
        XCTAssertLessThan(inside.bend, 50)
        XCTAssertTrue(image.bounds.contains(ArrowBody(start: inside.start, end: inside.end, bend: inside.bend).bounds))
    }
}
