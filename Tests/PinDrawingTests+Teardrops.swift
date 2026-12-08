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
        Clipboard.copyRendering(PendingRendering(file: file), words: Pin.clipboardWords(of: drawing), to: pasteboard)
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
