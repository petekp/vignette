import AppKit
import XCTest

final class PinTests: XCTestCase {
    var dir: URL!
    var lines: LogLines!
    var store: DrawingStore!
    let key = "/Users/pete/Dropbox/Screenshots/Pinned.png"
    let pixels = PixelSize(width: 800, height: 600)

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("vignette-pins-\(UUID().uuidString)")
        lines = LogLines()
        store = DrawingStore(directory: dir, log: { [lines] in lines?.append($0) })
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func pin(_ number: Int, _ place: Pin.Place = .point(CGPoint(x: 100, y: 100)), _ text: String = "Too tight") -> Pin {
        Pin(id: UUID(), number: number, place: place, comments: [Pin.Comment(text: text)])
    }

    func put(_ object: [String: Any]) throws {
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try JSONSerialization.data(withJSONObject: object).write(to: store.url(for: key))
    }

    func file() throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: store.url(for: key))) as? [String: Any])
    }

    private func written(_ pins: [[String: Any]], nextPin: Any? = nil) throws -> Drawing? {
        var object: [String: Any] = ["version": 2, "key": key, "pixels": [800, 600], "pointScale": 2, "marks": [], "pins": pins]
        object["nextPin"] = nextPin
        try put(object)
        return store.read(key: key, pixels: pixels, style: .standard)
    }

    private func item(_ number: Int, id: UUID = UUID(), x: Double = 100, y: Double = 100, comments: [[String: Any]] = [["text": "Too tight"]]) -> [String: Any] {
        ["id": id.uuidString, "number": number, "x": x, "y": y, "comments": comments]
    }

    func testAPinnedFileRoundTripsAsVersion2() throws {
        let session = AgentAddress.claudeSession(UUID().uuidString.lowercased())
        let point = Pin(id: UUID(), number: 1, place: .point(CGPoint(x: 120.5, y: 80)),
                        comments: [Pin.Comment(text: "Too tight"), Pin.Comment(text: "Agreed", agent: true, agentName: "Claude", session: session,
                                                                                sessionName: "vignette", at: Date(timeIntervalSince1970: 1_795_000_000.6))])
        let area = Pin(id: UUID(), number: 3, place: .area(CGRect(x: 300, y: 200, width: 150, height: 90), tip: .bottomRight),
                       comments: [Pin.Comment(text: "Whole card", agent: true, agentName: "Codex")])
        let drawing = Drawing(key: key, pixels: pixels, pointScale: 2, marks: [Mark(geometry: .ellipse(CGRect(x: 10, y: 10, width: 40, height: 40)))],
                              pins: [point, area], nextPin: 5)
        try store.write(drawing)
        let back = try XCTUnwrap(store.read(key: key, pixels: pixels, style: .standard))
        XCTAssertEqual(back.pins, [point, area])
        XCTAssertEqual(back.nextPin, 5)
        XCTAssertEqual(back.marks.map(\.geometry), drawing.marks.map(\.geometry))
        XCTAssertEqual(lines.all, [])
        let object = try file()
        XCTAssertEqual(object["version"] as? Int, 2)
        XCTAssertEqual(object["nextPin"] as? Int, 5)
        let pins = try XCTUnwrap(object["pins"] as? [[String: Any]])
        XCTAssertEqual(Set(pins[0].keys), ["id", "number", "x", "y", "comments"])
        XCTAssertEqual(Set(pins[1].keys), ["id", "number", "x", "y", "w", "h", "corner", "comments"])
        XCTAssertEqual(pins[1]["x"] as? Double, 300)
        XCTAssertEqual(pins[1]["corner"] as? String, "bottomRight")
        let comments = try XCTUnwrap(pins[0]["comments"] as? [[String: Any]])
        XCTAssertEqual(comments.map { $0["at"] as? String }, [nil, "2026-11-18T11:06:40Z"])
        XCTAssertEqual(comments.map { $0["session"] as? String }, [nil, session.id])
        XCTAssertEqual(comments.map { $0["sessionName"] as? String }, [nil, "vignette"])

        let untimed = try XCTUnwrap(written([item(1, comments: [["text": "Too tight", "at": "yesterday"]])]))
        let pin = try XCTUnwrap(untimed.pins.first)
        XCTAssertEqual(pin.comments, [Pin.Comment(id: Pin.Comment.standInID(pin: pin.id, index: 0), text: "Too tight")], "a time that does not read costs the comment nothing but its time")
    }

    func testOnlyAFileHoldingPinsANextPinOrAPinStepIsVersion2() throws {
        let box = Mark(geometry: .rectangle(CGRect(x: 10, y: 10, width: 50, height: 50)))
        try store.write(Drawing(key: key, pixels: pixels, pointScale: 2, marks: [box]))
        XCTAssertEqual(try file()["version"] as? Int, 1)
        XCTAssertNil(try file()["pins"])
        XCTAssertNil(try file()["nextPin"])

        try store.write(Drawing(key: key, pixels: pixels, pointScale: 2, marks: [box], nextPin: 4))
        XCTAssertEqual(try file()["version"] as? Int, 2)

        try store.remove(key: key)
        let gone = pin(1)
        let deleted = EditorHistory(undo: [.drawing(EditStep(name: .delete, changes: [], selectionBefore: [], selectionAfter: [],
                                                             pins: [EditStep.PinChange(id: gone.id, before: gone, after: nil)]))])
        try store.write(Drawing(key: key, pixels: pixels, pointScale: 2, marks: [box]), history: deleted)
        XCTAssertEqual(try file()["version"] as? Int, 2)
        let step = try XCTUnwrap((try file()["history"] as? [String: Any])?["undo"] as? [[String: Any]]).first
        XCTAssertNil(step?["changes"], "a step that changed only pins")
        XCTAssertEqual((step?["pins"] as? [[String: Any]])?.first?["id"] as? String, gone.id.uuidString)
        try store.writeMessage("words", for: Drawing(key: key, pixels: pixels, pointScale: 2, marks: [box]), history: deleted)
        XCTAssertEqual(try file()["version"] as? Int, 2)
        try store.writeMessage("words", for: Drawing(key: key, pixels: pixels, pointScale: 2, marks: [box]))
        XCTAssertEqual(try file()["version"] as? Int, 1)

        try store.write(Drawing(key: key, pixels: pixels, pointScale: 2, marks: [box], nextPin: 6))
        try store.write(Drawing(key: key, pixels: pixels, pointScale: 2, marks: [box]))
        XCTAssertEqual(try file()["version"] as? Int, 2, "the file's nextPin is kept, and with it version 2")
    }

    func testADrawingHoldingOnlyPinsKeepsItsFileAndAnEmptyOneLosesItWhateverItsNextPin() throws {
        try store.write(Drawing(key: key, pixels: pixels, pointScale: 2, marks: [], pins: [pin(1)], nextPin: 2))
        XCTAssertEqual(try XCTUnwrap(store.read(key: key, pixels: pixels, style: .standard)).pins.map(\.number), [1])
        XCTAssertEqual(store.scan().drawings, [key])
        try store.write(Drawing(key: key, pixels: pixels, pointScale: 2, marks: [], nextPin: 2))
        XCTAssertFalse(FileManager.default.fileExists(atPath: store.url(for: key).path))
    }

    func testAWriteKeepsTheFilesHigherNextPin() throws {
        try store.write(Drawing(key: key, pixels: pixels, pointScale: 2, marks: [], pins: [pin(1)], nextPin: 7))
        try store.write(Drawing(key: key, pixels: pixels, pointScale: 2, marks: [], pins: [pin(1)]))
        XCTAssertEqual(try file()["nextPin"] as? Int, 7)
    }

    func testAPinOutsideTheImageIsMovedInWithOneLogLine() throws {
        let drawing = try XCTUnwrap(written([item(1, x: 900, y: -20),
                                             ["id": UUID().uuidString, "number": 2, "x": 700, "y": 550, "w": 300, "h": 200, "comments": [["text": "a"]]]]))
        XCTAssertEqual(drawing.pins.map(\.tip), [CGPoint(x: 800, y: 0), CGPoint(x: 500, y: 400)])
        guard case .area(let frame, _) = drawing.pins[1].place else { return XCTFail("the area pin became a point") }
        XCTAssertEqual(frame.size, CGSize(width: 300, height: 200))
        XCTAssertEqual(lines.all.filter { $0.hasPrefix("[drawing] moved pin=") }.count, 2, "\(lines.all)")
    }

    func testABadPinIsDroppedWithALogLineAndNextPinPassesTheHighestKept() throws {
        let repeated = UUID()
        let drawing = try XCTUnwrap(written([
            item(1, id: repeated),
            item(2, comments: []),
            item(1),
            item(3, id: repeated),
            item(4, comments: [["text": String(repeating: "a", count: MarkFields.maxTextLength + 1)]]),
            ["number": 5, "x": 1, "y": 1, "comments": [["text": "no id"]]],
            item(6),
        ], nextPin: 3))
        XCTAssertEqual(drawing.pins.map(\.number), [1, 6])
        XCTAssertEqual(drawing.nextPin, 7)
        XCTAssertEqual(try XCTUnwrap(written([item(4), item(2)])).pins.map(\.number), [2, 4], "read in number order")
        XCTAssertEqual(lines.all.filter { $0.hasPrefix("[drawing] dropped pin=") }.count, 5, "\(lines.all)")

        XCTAssertEqual(try XCTUnwrap(written([item(1)], nextPin: 9)).nextPin, 9, "a deleted pin's number is not given again")
    }

    func testPinsPastTheMostAScreenshotHoldsAreDropped() throws {
        let drawing = try XCTUnwrap(written((1...(Pin.maxCount + 1)).map { item($0) }))
        XCTAssertEqual(drawing.pins.count, Pin.maxCount)
    }
    func testATeardropAtThePicturesTopOrRightEdgeFlipsInsideIt() {
        let picture = CGRect(x: 0, y: 0, width: 800, height: 600)
        let cases: [(CGPoint, PinTeardrop.Orientation)] = [
            (CGPoint(x: 400, y: 300), .upRight),
            (CGPoint(x: 400, y: 10), .downRight),
            (CGPoint(x: 790, y: 300), .upLeft),
            (CGPoint(x: 790, y: 10), .downLeft),
            (CGPoint(x: 400, y: MarkStyle.standard.pin.side * 2 + 1), .downRight),
            (CGPoint(x: 800 - MarkStyle.standard.pin.side * 2 - 1, y: 300), .upLeft),
        ]
        for (tip, orientation) in cases {
            let drop = PinTeardrop(Pin(id: UUID(), number: 12, place: .point(tip), comments: [Pin.Comment(text: "a")]),
                                   in: pixels, pointScale: 2, markStyle: .standard)
            XCTAssertEqual(drop.orientation, orientation, "at \(tip)")
            XCTAssertTrue(picture.contains(drop.square), "at \(tip): \(drop.square)")
            XCTAssertTrue(drop.body.contains(tip.moved(toward: drop.square, by: 1)), "the tip is the body's corner at \(tip)")
        }
    }
}

private extension CGPoint {
    func moved(toward square: CGRect, by distance: CGFloat) -> CGPoint {
        CGPoint(x: x + (square.midX > x ? distance : -distance), y: y + (square.midY > y ? distance : -distance))
    }
}
