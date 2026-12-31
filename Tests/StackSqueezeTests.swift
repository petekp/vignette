import AppKit
import XCTest

@MainActor
final class StackSqueezeTests: XCTestCase {
    private var folder: URL!
    private var controller: ThumbnailController!

    override func setUp() async throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("squeeze-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        controller = ThumbnailController()
    }

    override func tearDown() async throws {
        controller.dismiss(by: .esc)
        run(0.8)
        try FileManager.default.removeItem(at: folder)
    }

    private func run(_ seconds: Double) {
        let end = Date(timeIntervalSinceNow: seconds)
        while Date() < end {
            RunLoop.main.run(until: min(end, Date(timeIntervalSinceNow: 1.0 / 120)))
            controller.model.squeeze.step(to: CACurrentMediaTime())
        }
    }

    private func shots(_ count: Int) throws -> [Screenshot] {
        let context = try XCTUnwrap(CGContext(data: nil, width: 440, height: 280, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let picture = try XCTUnwrap(NSBitmapImageRep(cgImage: XCTUnwrap(context.makeImage())).representation(using: .png, properties: [:]))
        return try (0..<count).map { index in
            let key = ScreenshotKey(folder: folder, name: "Screenshot \(index).png")
            try picture.write(to: key.url)
            return Screenshot(key: key)
        }
    }

    private func open(_ count: Int) throws {
        let shots = try shots(count)
        controller.recentListing = { (shots, "") }
        _ = controller.toggleRecent(by: .url)
        run(0.8)
    }

    private func event(_ type: NSEvent.EventType, _ code: UInt16, _ characters: String = "", _ flags: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: ProcessInfo.processInfo.systemUptime,
                                       windowNumber: controller.panel.windowNumber, context: nil, characters: characters,
                                       charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
    }

    private func pressShift(with other: NSEvent.ModifierFlags = []) throws {
        GlobalEvents.shared.pass(try event(.flagsChanged, 60, "", other.union(.shift)))
    }

    func testLoneThumbnailsAnswerShiftPressedInAnotherAppButNotItsCommandShortcuts() throws {
        try XCTSkipIf(Settings.shared.motionScale == 0, "Reduce Motion is on, so no card moves")
        var isShiftDown = true
        controller.model.squeeze.isShiftDown = { isShiftDown }
        for shot in try shots(3) {
            controller.show(shot)
            run(0.8)
        }
        XCTAssertFalse(controller.stackShowing)
        func heights() -> [CGFloat] { controller.model.cards.map { controller.drawnFrame(of: $0).midY } }
        let rest = heights()
        XCTAssertEqual(rest.count, 3)

        try pressShift(with: .command)
        run(0.3)
        for (now, before) in zip(heights(), rest) { XCTAssertEqual(now, before, accuracy: 0.1) }

        try pressShift()
        run(0.3)
        XCTAssertTrue(zip(heights(), rest).allSatisfy { $0 < $1 })
        isShiftDown = false
        run(1.5)
        for (now, before) in zip(heights(), rest) { XCTAssertEqual(now, before, accuracy: 0.1) }
    }

    func testWhatLandsOnAThumbnailAddsToItsMovementAndLeavesTheOthersAlone() throws {
        try XCTSkipIf(Settings.shared.motionScale == 0, "Reduce Motion is on, so no card moves")
        controller.model.squeeze.isShiftDown = { false }
        for shot in try shots(2) {
            controller.show(shot)
            run(0.8)
        }
        let cards = controller.model.cards.map(\.id), hit = cards[0], other = cards[1], squeeze = controller.model.squeeze
        let knock = StackPush.Knock(CGVector(dx: 800, dy: 500), weight: 0.2, at: CGVector(dx: -80, dy: -50), on: controller.drawnFrame(of: controller.model.cards[0]).size)
        func mostAside(after landings: Int) -> Double {
            var most = 0.0
            for _ in 0..<landings {
                let before = squeeze.drawn[hit] ?? SqueezePose()
                controller.landed(on: hit, knock)
                XCTAssertEqual(squeeze.drawn[hit] ?? SqueezePose(), before)
                run(0.02)
                most = max(most, squeeze.drawn[hit]?.aside ?? 0)
            }
            for _ in 0..<30 {
                run(0.01)
                most = max(most, squeeze.drawn[hit]?.aside ?? 0)
                XCTAssertEqual(squeeze.drawn[other]?.aside ?? 0, 0)
            }
            run(2.5)
            XCTAssertNil(squeeze.drawn[hit])
            return most
        }
        let once = mostAside(after: 1), twice = mostAside(after: 2)
        XCTAssertGreaterThan(once, 1)
        XCTAssertGreaterThan(twice, 1.4 * once)
    }

    func testTheStackStaysDownWhileShiftIsAndComesUpWithNoKeyUp() throws {
        try XCTSkipIf(Settings.shared.motionScale == 0, "Reduce Motion is on, so no card moves")
        try open(4)
        var isShiftDown = true
        controller.model.squeeze.isShiftDown = { isShiftDown }
        func heights() -> [CGFloat] { controller.model.cards.map { controller.drawnFrame(of: $0).midY } }
        let rest = heights()
        XCTAssertEqual(rest.count, 4)

        XCTAssertTrue(controller.handleKey(try event(.keyDown, 36, "\r")))
        run(0.1)
        XCTAssertEqual(heights(), rest)

        try pressShift()
        run(0.6)
        let down = heights()
        for (gap, pressed) in zip(zip(rest, rest.dropFirst()), zip(down, down.dropFirst())) {
            XCTAssertLessThan(pressed.1 - pressed.0, gap.1 - gap.0)
        }
        XCTAssertTrue(zip(down, rest).allSatisfy { $0 < $1 })
        isShiftDown = false
        run(1.5)
        for (now, before) in zip(heights(), rest) { XCTAssertEqual(now, before, accuracy: 0.1) }
    }

    func testCardsSlidingOutStillAnswerShiftUntilTheLastHasLeft() throws {
        try XCTSkipIf(Settings.shared.motionScale == 0, "Reduce Motion is on, so no card moves")
        let squeeze = controller.model.squeeze
        var isShiftDown = true
        squeeze.isShiftDown = { isShiftDown }
        for isHeldAsTheyLeave in [true, false] {
            try open(4)
            isShiftDown = true
            if isHeldAsTheyLeave { try pressShift() }
            run(0.4)
            controller.dismiss(by: .esc)
            if !isHeldAsTheyLeave { try pressShift() }
            run(0.2)
            XCTAssertFalse(controller.visible)
            XCTAssertEqual(squeeze.drawn.count, 4)
            XCTAssertTrue(squeeze.drawn.values.allSatisfy { $0.drop > 1 })
            run(0.8)
            XCTAssertFalse(squeeze.isListening)
            XCTAssertTrue(squeeze.drawn.isEmpty)
        }
    }

    func testCardsThatComeIntoViewWhileShiftIsDownAreDownToo() throws {
        try XCTSkipIf(Settings.shared.motionScale == 0, "Reduce Motion is on, so no card moves")
        try open(30)
        let squeeze = controller.model.squeeze
        squeeze.isShiftDown = { true }
        defer { squeeze.isShiftDown = { false } }
        try pressShift()
        run(0.3)
        let first = Set(squeeze.drawn.keys)
        XCTAssertTrue(controller.cardsInView.isSubset(of: first))
        XCTAssertLessThan(first.count, 30)

        controller.model.widthScale = 0.4
        run(0.3)
        let shown = controller.cardsInView
        XCTAssertFalse(shown.isSubset(of: first))
        XCTAssertTrue(shown.isSubset(of: Set(squeeze.drawn.keys)))
    }

    func testTheCardTheArrowsReachWhileShiftIsDownIsDrawnInView() throws {
        try XCTSkipIf(Settings.shared.motionScale == 0, "Reduce Motion is on, so no card moves")
        try open(30)
        controller.model.squeeze.isShiftDown = { true }
        defer { controller.model.squeeze.isShiftDown = { false } }
        try pressShift()
        for (step, delta) in (Array(repeating: 1, count: 20) + Array(repeating: -1, count: 12)).enumerated() {
            controller.moveFocus(toward: delta, extend: true)
            run(0.05)
            guard step == 19 || step == 31 else { continue }
            run(0.6)
            let focused = try XCTUnwrap(controller.model.cards.first { $0.id == controller.model.focused })
            let bottom = controller.panel.frame.minY + controller.model.safeBottom
            XCTAssertGreaterThan(controller.drawnFrame(of: focused).minY, bottom)
            XCTAssertLessThan(controller.drawnFrame(of: focused).maxY, controller.panel.frame.maxY)
        }
    }
}
