import AppKit
import XCTest

extension PinDrawingTests {
    func testARenderingOutlinesEachAreaAndSendsNoWords() throws {
        let (shot, drawing) = try pinned(pins: [pin(1, .area(CGRect(x: 50, y: 50, width: 150, height: 100), tip: .topLeft))])
        let image = try XCTUnwrap(NSBitmapImageRep(data: Rendering.png(of: drawing, imageAt: shot, style: .standard, markStyle: .standard)))
        XCTAssertEqual(image.pixelsHigh, 200, "Send's picture is the screenshot's size")
        XCTAssertTrue(isPinBlue(image, at: CGPoint(x: 125, y: 150)))
        XCTAssertTrue(isPinBlue(image, at: CGPoint(x: 200, y: 100)))
        XCTAssertTrue(isBlue(image, at: CGPoint(x: 125, y: 100)))
    }

    func testTeardropsOnOnePlaceTurnUntilTheyOverlapThenMoveAway() throws {
        let place = Pin.Place.point(CGPoint(x: 150, y: 100))
        let (_, drawing) = try pinned(pins: (1...5).map { pin($0, place) })
        let drops = drawing.renderedTeardrops(markStyle: .standard)
        XCTAssertEqual(drops.prefix(4).map(\.drop.orientation), [.upRight, .downRight, .upLeft, .downLeft])
        XCTAssertEqual(drops.map(\.moved), [false, false, false, false, true])
        for (index, drop) in drops.enumerated() {
            for earlier in drops[..<index] {
                let shared = drop.drop.square.intersection(earlier.drop.square)
                XCTAssertFalse(shared.width > 0.5 && shared.height > 0.5, "pin \(drop.pin.number) covers pin \(earlier.pin.number)")
            }
        }
    }

    func testACopiedRenderingsTextIsItsPathThenItsPinsWords() throws {
        let pasteboard = NSPasteboard(name: NSPasteboard.Name("com.petepetrash.vignette.tests.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        let (_, drawing) = try pinned()
        let file = dir.appendingPathComponent("Shot one-annotated.png")
        Clipboard.copy([.rendering(PendingRendering(file: file), words: Pin.clipboardWords(of: drawing))], to: pasteboard)
        XCTAssertEqual(pasteboard.string(forType: .string), "'\(file.path)' Pin 1: Too tight.")
        var bare = drawing
        bare.pins = []
        XCTAssertNil(Pin.clipboardWords(of: bare))
        var shelly = drawing
        shelly.pins = [pin(1, .point(.zero), "Too tight"), pin(2, .point(.zero), "runs $(rm -rf ~)"),
                       pin(3, .point(.zero), "see `ls`"), pin(4, .point(.zero), "it's wide")]
        XCTAssertEqual(Pin.clipboardWords(of: shelly),
                       #"Pin 1: Too tight. Pin 2: 'runs $(rm -rf ~)' Pin 3: 'see `ls`' Pin 4: 'it'\''s wide.'"#)
    }

    func testCopyKeepsAnOriginalBetweenRenderingsAndPairsOnlyOpenPinWordsWithTheirPaths() throws {
        let pasteboard = NSPasteboard(name: .init("com.petepetrash.vignette.tests.\(UUID().uuidString)"))
        defer { pasteboard.releaseGlobally() }
        let place = Pin.Place.point(CGPoint(x: 100, y: 80))
        var resolved = pin(2, place, "Done")
        resolved.resolved = .byPerson()
        let a = try pinned("First card", pins: [pin(1, place, "Left"), resolved])
        let b = try pinned("Middle card", pins: [resolved])
        let c = try pinned("Last card", pins: [pin(3, place, "Right")])
        let inputs = [a, b, c].map { (Screenshot(key: $0.shot.screenshotKey), $0.drawing) }
        let copies = Clipboard.copyDrawings(inputs, ui: UITweaks(), to: pasteboard)
        XCTAssertEqual(copies.map(\.shot.url), [a.shot, b.shot, c.shot])
        guard copies.count == 3 else { return XCTFail("The selection lost a card") }
        let first = try XCTUnwrap(copies[0].rendering?.file)
        XCTAssertNil(copies[1].rendering)
        let last = try XCTUnwrap(copies[2].rendering?.file)
        let paths = "'\(first.path)' Pin 1: Left.\n'\(b.shot.path)'\n'\(last.path)' Pin 3: Right."
        XCTAssertEqual(pasteboard.string(forType: .string), paths)
        let items = try XCTUnwrap(pasteboard.pasteboardItems)
        let urls = try items.map { try XCTUnwrap($0.string(forType: .fileURL)) }
        XCTAssertEqual(urls, [first, b.shot, last].map(\.absoluteString))
        XCTAssertEqual(items.first?.data(forType: .png), try Data(contentsOf: first))
        XCTAssertEqual(items.last?.data(forType: .png), try Data(contentsOf: last))
        XCTAssertNotEqual(items.first?.data(forType: .png), items.last?.data(forType: .png))
    }

    func testAPinChangesTheFingerprintOfWhatTheAgentSent() throws {
        let (shot, drawing) = try pinned()
        Agent.record(sentDrawing: nil, on: shot)
        defer { Agent.forgetSentDrawing(on: shot) }
        var empty = drawing
        empty.pins = []
        XCTAssertTrue(Agent.hasSentDrawing(empty, at: shot))
        XCTAssertFalse(Agent.hasSentDrawing(drawing, at: shot))
        Agent.record(sentDrawing: drawing, on: shot)
        var moved = drawing
        moved.pins[0].place = .point(CGPoint(x: 120, y: 150))
        XCTAssertTrue(Agent.hasSentDrawing(drawing, at: shot))
        XCTAssertFalse(Agent.hasSentDrawing(moved, at: shot))
    }
}
