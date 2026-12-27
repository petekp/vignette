import AppKit
import Metal
import QuartzCore
import XCTest

final class LiveVeilTests: XCTestCase {
    private let style = UITweaks().markStyle
    private let screen = CGRect(x: 0, y: 0, width: 1100, height: 800)

    private func pin(from start: CGPoint, to end: CGPoint) -> LivePin {
        let area = CGRect(x: min(start.x, end.x), y: min(start.y, end.y), width: abs(end.x - start.x), height: abs(end.y - start.y))
        return LivePin(number: 1, at: .area(area, tip: Pin.Corner(from: start, to: end)), on: screen, markStyle: style)
    }

    private func box(_ area: CGRect, id: Mark.ID = UUID()) throws -> LiveVeilOpening.Box {
        let pin = pin(from: area.origin, to: CGPoint(x: area.maxX, y: area.maxY))
        return try XCTUnwrap(LiveVeilOpening.Box(pin, id: id, smallest: 4))
    }

    private func opening(_ areas: CGRect...) throws -> LiveVeilOpening {
        LiveVeilOpening(boxes: try areas.map { try box($0) })
    }

    private func isClear(_ rect: CGRect, in opening: LiveVeilOpening) -> Bool {
        [CGPoint(x: rect.minX, y: rect.minY), CGPoint(x: rect.maxX, y: rect.minY), CGPoint(x: rect.midX, y: rect.midY),
         CGPoint(x: rect.minX, y: rect.maxY), CGPoint(x: rect.maxX, y: rect.maxY)].allSatisfy { opening.darkness(at: $0) == 0 }
    }

    func testOnlyADrawnBoxHasAClearPlace() {
        let start = CGPoint(x: 300, y: 300)
        let point = LivePin(number: 1, at: .point(start), on: screen, markStyle: style)
        XCTAssertNil(LiveVeilOpening.Box(point, id: UUID(), smallest: 4))
        for end in [CGPoint(x: 303, y: 600), CGPoint(x: 600, y: 303), CGPoint(x: 297, y: 297)] {
            XCTAssertNil(LiveVeilOpening.Box(pin(from: start, to: end), id: UUID(), smallest: 4), "\(end)")
        }
        XCTAssertNotNil(LiveVeilOpening.Box(pin(from: start, to: CGPoint(x: 304, y: 296)), id: UUID(), smallest: 4))
    }

    func testTheBoxIsClearAndThePageBesideItIsDarkWhereAFieldHangs() throws {
        for size in [CGSize(width: 4, height: 4), CGSize(width: 60, height: 200), CGSize(width: 600, height: 20), CGSize(width: 340, height: 180)] {
            let area = CGRect(origin: CGPoint(x: 100, y: 200), size: size), opening = try opening(area)
            XCTAssertTrue(isClear(area, in: opening), "\(size)")
            for point in [CGPoint(x: area.minX - 12, y: area.midY), CGPoint(x: area.midX, y: area.maxY + 12), CGPoint(x: area.maxX + 25, y: area.midY)] {
                XCTAssertEqual(opening.darkness(at: point), 1, "\(point) with a box of \(size)")
            }
        }
    }

    func testEachBoxStaysClearAndThePageBetweenThemIsDark() throws {
        let first = CGRect(x: 100, y: 100, width: 200, height: 150), second = CGRect(x: 330, y: 100, width: 200, height: 150)
        let opening = try self.opening(first, second)
        XCTAssertTrue(isClear(first, in: opening))
        XCTAssertTrue(isClear(second, in: opening))
        XCTAssertEqual(opening.darkness(at: CGPoint(x: 315, y: 175)), 1)
    }

    @MainActor
    func testWhatIsDrawnIsTheDarknessOfTheOpeningEverywhere() throws {
        let openings = [
            try opening(CGRect(x: 300, y: 200, width: 240, height: 160)),
            try opening(CGRect(x: 300.5, y: 200.25, width: 33.5, height: 20)),
            try opening(CGRect(x: 100, y: 100, width: 200, height: 150), CGRect(x: 250, y: 180, width: 300, height: 200)),
            try opening(CGRect(x: 420, y: 480, width: 240, height: 160)),
            try opening(CGRect(x: -20, y: 650, width: 200, height: 200), CGRect(x: 1000, y: -40, width: 200, height: 100)),
            try opening(CGRect(x: 500, y: 300, width: 4, height: 4)),
        ]
        let picture = try RenderedLayer(size: screen.size)
        let drawing = LiveVeilDrawing(openings[0], over: screen)
        picture.root.addSublayer(drawing.root)
        drawing.fade(to: 0.5, duration: 0)
        for (index, opening) in openings.enumerated() {
            drawing.move(to: opening)
            CATransaction.flush()
            let greens = try picture.greens(at: CACurrentMediaTime())
            var worst = 0.0
            for y in stride(from: 0, to: 800, by: 3) {
                for x in stride(from: 0, to: 1100, by: 3) {
                    let dark = Double(opening.darkness(at: CGPoint(x: Double(x) + 0.5, y: Double(y) + 0.5))) * 0.5
                    worst = max(worst, abs(Double(greens[y * 1100 + x]) - (255 * (1 - dark) + 6 * dark)))
                }
            }
            XCTAssertLessThan(worst, 5, "opening \(index)")
        }
    }

    @MainActor
    func testABoxDraggedTooSmallLosesTheVeilUntilItGrowsAgain() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let veil = LiveVeil(), pin = UUID()
        let opening = LiveVeilOpening(boxes: [try box(CGRect(x: 300, y: 300, width: 80, height: 60), id: pin)])
        func drag() { veil.show(opening, for: pin, on: screen, display: 1, strength: 0.2, placed: false) }
        drag()
        XCTAssertEqual(veil.pin, pin)
        veil.rest(for: pin)
        XCTAssertNil(veil.pin)
        drag()
        XCTAssertEqual(veil.pin, pin)
        let faded = expectation(description: "the fade it began while too small would have ended")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { faded.fulfill() }
        wait(for: [faded], timeout: 5)
        XCTAssertEqual(veil.pin, pin)
        veil.lift(because: "test")
    }

    @MainActor
    func testTheVeilSaysItIsGoneOnlyOnceNothingOfItShows() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let veil = LiveVeil(), first = UUID(), second = UUID()
        let opening = try self.opening(CGRect(x: 300, y: 300, width: 80, height: 60))
        var gone = 0
        veil.onGone = { gone += 1 }
        func show(_ pin: Mark.ID) { veil.show(opening, for: pin, on: screen, display: 1, strength: 0.2, placed: true) }
        func wait(_ time: TimeInterval) {
            let waited = expectation(description: "\(time) s went by")
            DispatchQueue.main.asyncAfter(deadline: .now() + time) { waited.fulfill() }
            self.wait(for: [waited], timeout: 5)
        }
        show(first)
        show(second)
        wait(0.8)
        XCTAssertEqual(gone, 0, "the second box's veil took over from the first's")
        veil.lift(because: "test")
        XCTAssertEqual(gone, 0, "it is still fading")
        wait(0.8)
        XCTAssertEqual(gone, 1)
        show(UUID())
        veil.goAtOnce(because: "test")
        XCTAssertEqual(gone, 2)
    }

    @MainActor
    func testAnEarlierBoxThatGoesLiftsTheVeilButWordsForItsPinDoNot() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let veil = LiveVeil(), first = UUID(), second = UUID()
        let boxes = [try box(CGRect(x: 100, y: 100, width: 80, height: 60), id: first), try box(CGRect(x: 400, y: 300, width: 80, height: 60), id: second)]
        veil.show(LiveVeilOpening(boxes: boxes), for: second, on: screen, display: 1, strength: 0.2, placed: true)
        XCTAssertEqual(veil.boxes(beside: second), [boxes[0]])
        veil.lift(from: [first], because: "test")
        XCTAssertEqual(veil.pin, second)
        veil.lift(for: [UUID()], because: "test")
        XCTAssertEqual(veil.pin, second)
        veil.lift(for: [first], because: "test")
        XCTAssertNil(veil.pin)
    }

    @MainActor
    func testTheVeilReadsThePageAsItComesUpAndAsThePinIsPlacedButNotWhileDragging() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let pin = UUID(), veil = LiveVeil()
        var readings = 0
        func strength() -> CGFloat {
            readings += 1
            return 0.2
        }
        func area(_ width: CGFloat) throws -> LiveVeilOpening { try opening(CGRect(x: 300, y: 300, width: width, height: 90)) }
        for width in stride(from: CGFloat(40), to: 400, by: 40) {
            veil.show(try area(width), for: pin, on: screen, display: 1, strength: strength(), placed: false)
        }
        XCTAssertEqual(readings, 1)
        veil.show(try area(400), for: pin, on: screen, display: 1, strength: strength(), placed: true)
        XCTAssertEqual(readings, 2)
        veil.lift(because: "test")
    }

    @MainActor
    func testTheVeilLiftsOnlyForItsOwnPinAndANewPinBringsItBack() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let first = UUID(), second = UUID()
        let opening = try self.opening(CGRect(x: 300, y: 300, width: 80, height: 60))
        let veil = LiveVeil()
        func show(_ pin: Mark.ID) { veil.show(opening, for: pin, on: screen, display: 1, strength: 0.2, placed: true) }
        show(first)
        XCTAssertEqual(veil.pin, first)
        veil.lift(from: [second], because: "test")
        XCTAssertEqual(veil.pin, first)
        veil.lift(from: [first], because: "test")
        XCTAssertNil(veil.pin)
        show(first)
        XCTAssertNil(veil.pin, "the veil that lifted for a pin stays away from it")
        let faded = expectation(description: "the veil faded out")
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.8) { faded.fulfill() }
        wait(for: [faded], timeout: 5)
        show(first)
        XCTAssertNil(veil.pin, "the veil stays away once its fade has ended too")
        show(second)
        XCTAssertEqual(veil.pin, second)
        veil.lift(because: "test")
        XCTAssertNil(veil.pin)
    }

    @MainActor
    func testAnAnswerLiftsTheVeilOnlyAsItFirstHasWords() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let opening = try self.opening(CGRect(x: 300, y: 300, width: 80, height: 60))
        let veil = LiveVeil(), first = UUID(), second = UUID()
        let ask = LiveAsks.Ask.ID(1)
        veil.show(opening, for: first, on: screen, display: 1, strength: 0.2, placed: true)
        veil.answerCame(for: ask)
        XCTAssertNil(veil.pin)
        veil.show(opening, for: second, on: screen, display: 1, strength: 0.2, placed: true)
        veil.answerCame(for: ask)
        XCTAssertEqual(veil.pin, second)
        veil.lift(because: "test")
    }

    @MainActor
    func testAnotherAppComingToTheFrontLiftsTheVeilOnceThePinIsPlaced() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let other = try XCTUnwrap(NSWorkspace.shared.runningApplications.first { $0 != .current && !SystemPrompts.isPromptApp($0) })
        let opening = try self.opening(CGRect(x: 300, y: 300, width: 80, height: 60))
        let veil = LiveVeil(), first = UUID(), second = UUID()
        func comesForward(_ app: NSRunningApplication) {
            NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didActivateApplicationNotification, object: NSWorkspace.shared,
                                                       userInfo: [NSWorkspace.applicationUserInfoKey: app])
        }
        veil.show(opening, for: first, on: screen, display: 1, strength: 0.2, placed: false)
        comesForward(other)
        XCTAssertEqual(veil.pin, first, "the area is still being dragged")
        veil.liftOnceAway(from: first, pinnedOn: other.processIdentifier, returningTo: nil)
        comesForward(other)
        XCTAssertEqual(veil.pin, first, "the pin was placed on its window")
        veil.show(opening, for: second, on: screen, display: 1, strength: 0.2, placed: true)
        veil.liftOnceAway(from: second, pinnedOn: nil, returningTo: nil)
        comesForward(.current)
        XCTAssertEqual(veil.pin, second, "Vignette is no other app")
        comesForward(other)
        XCTAssertNil(veil.pin)
    }

    @MainActor
    func testAScreenshotTakesTheVeilAndItsWindowAwayAtOnce() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        func panels() -> [NSWindow] { NSApp.windows.filter { $0 is LiveVeilPanel && $0.isVisible } }
        let before = panels().count
        let veil = LiveVeil(), pin = UUID()
        veil.holdReady(on: [(1, screen)])
        veil.show(try opening(CGRect(x: 300, y: 300, width: 80, height: 60)), for: pin, on: screen, display: 1, strength: 0.2, placed: true)
        XCTAssertEqual(panels().count, before + 1)
        veil.goAtOnce(because: "test")
        XCTAssertEqual(panels().count, before)
        XCTAssertNil(veil.stateJSON)
    }

    func testTheScreenshotShortcutsAreThePersonsOwn() throws {
        func pressed(_ keyCode: UInt16, _ flags: NSEvent.ModifierFlags, saved: [String: Any]) throws -> Bool {
            let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                                                       characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: keyCode))
            return MacScreenshotShortcut.withAPicker(saved: saved).contains { $0.isPressed(by: event) }
        }
        XCTAssertTrue(try pressed(21, [.command, .shift], saved: [:]))
        XCTAssertTrue(try pressed(21, [.command, .shift, .control, .capsLock], saved: [:]))
        XCTAssertTrue(try pressed(23, [.command, .shift], saved: [:]))
        XCTAssertFalse(try pressed(20, [.command, .shift], saved: [:]), "a picture of the whole screen shows the veil")
        XCTAssertFalse(try pressed(21, [.command], saved: [:]))
        let moved: [String: Any] = ["30": ["enabled": 1, "value": ["parameters": [65535, 97, 8_388_608 + 262_144], "type": "standard"]], "184": ["enabled": 0]]
        XCTAssertTrue(try pressed(97, [.control, .function], saved: moved))
        XCTAssertFalse(try pressed(21, [.command, .shift], saved: moved))
        XCTAssertFalse(try pressed(23, [.command, .shift], saved: moved))
    }

    @MainActor
    func testAnAppVignetteHandsTheKeysBackToOrThePinWasPlacedOnCountsOnlyLater() {
        let pinned: pid_t = 10, before: pid_t = 20, another: pid_t = 30
        let watch = LiveVeilAppWatch(pinnedOn: pinned, returningTo: before, placedAt: 100) {}
        XCTAssertFalse(watch.isPersonTurning(to: pinned, at: 100.2, handedBackAt: nil))
        XCTAssertTrue(watch.isPersonTurning(to: pinned, at: 103, handedBackAt: nil))
        XCTAssertFalse(watch.isPersonTurning(to: before, at: 103, handedBackAt: 102.9))
        XCTAssertTrue(watch.isPersonTurning(to: before, at: 103, handedBackAt: 101))
        XCTAssertTrue(watch.isPersonTurning(to: before, at: 103, handedBackAt: nil))
        XCTAssertTrue(watch.isPersonTurning(to: another, at: 100.1, handedBackAt: 100))
    }
}

@MainActor
private struct RenderedLayer {
    let root = CALayer()
    private let queue: MTLCommandQueue
    private let texture: MTLTexture
    private let renderer: CARenderer

    init(size: CGSize) throws {
        let device = try XCTUnwrap(MTLCreateSystemDefaultDevice())
        queue = try XCTUnwrap(device.makeCommandQueue())
        let form = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: .bgra8Unorm, width: Int(size.width), height: Int(size.height), mipmapped: false)
        form.usage = [.renderTarget, .shaderRead]
        form.storageMode = .shared
        texture = try XCTUnwrap(device.makeTexture(descriptor: form))
        renderer = CARenderer(mtlTexture: texture, options: [kCARendererMetalCommandQueue: queue])
        root.frame = CGRect(origin: .zero, size: size)
        root.isGeometryFlipped = true
        root.backgroundColor = CGColor(srgbRed: 1, green: 1, blue: 1, alpha: 1)
        renderer.layer = root
        renderer.bounds = root.frame
    }

    func greens(at time: CFTimeInterval) throws -> [UInt8] {
        renderer.beginFrame(atTime: time, timeStamp: nil)
        renderer.addUpdate(renderer.bounds)
        renderer.render()
        renderer.endFrame()
        let drawn = try XCTUnwrap(queue.makeCommandBuffer())
        drawn.commit()
        drawn.waitUntilCompleted()
        var bytes = [UInt8](repeating: 0, count: texture.width * texture.height * 4)
        texture.getBytes(&bytes, bytesPerRow: texture.width * 4, from: MTLRegionMake2D(0, 0, texture.width, texture.height), mipmapLevel: 0)
        return (0..<texture.height).reversed().flatMap { row in (0..<texture.width).map { bytes[(row * texture.width + $0) * 4 + 1] } }
    }
}
