import AppKit
import Metal
import QuartzCore
import XCTest

final class LiveVeilTests: XCTestCase {
    private let field = CGRect(x: 640, y: 420, width: 300, height: 110)

    func testTheOpeningKeepsTheAreaThePinAndTheFieldFullyClear() {
        for size in [CGSize(width: 4, height: 1), CGSize(width: 60, height: 300), CGSize(width: 900, height: 40), CGSize(width: 1200, height: 700)] {
            let area = CGRect(origin: CGPoint(x: 300, y: 200), size: size)
            let square = CGRect(x: area.maxX, y: area.maxY, width: 32, height: 32)
            let opening = LiveVeilOpening(area: area, tip: CGPoint(x: area.maxX, y: area.maxY), square: square).taking(in: field)
            for rect in [area, square, field] { XCTAssertTrue(opening.isClear(rect), "\(rect) under an area of \(size)") }
        }
    }

    func testAClicksOpeningIsACircleThatTakesTheFieldInWithItsCorners() {
        let tip = CGPoint(x: 600, y: 400)
        let square = CGRect(x: 600, y: 368, width: 32, height: 32)
        let alone = LiveVeilOpening(area: nil, tip: tip, square: square)
        XCTAssertEqual(alone.frame, CGRect(x: 480, y: 280, width: 240, height: 240))
        XCTAssertEqual(alone.darkness(at: CGPoint(x: 600, y: 200)), 1)
        XCTAssertEqual(alone.darkness(at: CGPoint(x: 500, y: 300)), 1, accuracy: 0.01)
        let withField = alone.taking(in: field)
        XCTAssertTrue(withField.isClear(field))
        XCTAssertTrue(withField.isClear(square))
        XCTAssertEqual(withField.taking(in: field), withField)
    }

    func testThePlatesCoverTheDisplayRoundTheOpeningWithNoGapOrOverlap() {
        let display = CGRect(x: 0, y: 0, width: 1512, height: 982)
        for edge in [CGRect(x: 1400, y: -60, width: 300, height: 200), CGRect(x: 10.25, y: 700.5, width: 94, height: 94)] {
            let frames = LiveVeilDrawing.frames(round: edge, reach: 3024)
            let covered = frames.map { $0.intersection(display) }.filter { !$0.isNull }.reduce(0) { $0 + $1.width * $1.height }
            XCTAssertEqual(covered, display.width * display.height, accuracy: 0.001)
        }
    }

    @MainActor
    func testNoPartIsDrawnOverAnotherAsTheOpeningGrowsAndShrinks() throws {
        let size = CGSize(width: 1100, height: 800)
        let small = LiveVeilOpening(area: nil, tip: CGPoint(x: 400, y: 400), square: .null)
        let large = small.taking(in: field)
        for (from, to) in [(small, large), (large, small)] {
            let drawing = LiveVeilDrawing(from, over: size)
            let picture = try RenderedLayer(size: size)
            picture.root.addSublayer(drawing.root)
            drawing.fade(to: 0.5, duration: 0)
            CATransaction.flush()
            drawing.ease(to: to, duration: 0.45)
            CATransaction.flush()
            let start = CACurrentMediaTime()
            for time in [0.02, 0.1, 0.2, 0.3] {
                let greens = try picture.greens(at: start + time)
                XCTAssertEqual(Double(greens.min() ?? 0), (255 + 6) / 2, accuracy: 2, "\(time) s in, growing: \(to == large)")
                XCTAssertEqual(greens.max(), 255)
            }
        }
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
        func area(_ width: CGFloat) -> LiveVeilOpening {
            LiveVeilOpening(area: CGRect(x: 300, y: 300, width: width, height: 90), tip: CGPoint(x: 300, y: 300), square: .null)
        }
        for width in stride(from: CGFloat(40), to: 400, by: 40) {
            veil.show(area(width), for: pin, on: screen, display: 1, strength: strength(), placed: false)
        }
        XCTAssertEqual(readings, 1)
        veil.show(area(400), for: pin, on: screen, display: 1, strength: strength(), placed: true)
        XCTAssertEqual(readings, 2)
        veil.lift(because: "test")
    }

    @MainActor
    func testTheVeilLiftsOnlyForItsOwnPinAndANewPinBringsItBack() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let first = UUID(), second = UUID()
        let opening = LiveVeilOpening(area: nil, tip: CGPoint(x: 300, y: 300), square: .null)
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
        let opening = LiveVeilOpening(area: nil, tip: CGPoint(x: 300, y: 300), square: .null)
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
        let opening = LiveVeilOpening(area: nil, tip: CGPoint(x: 300, y: 300), square: .null)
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
        return stride(from: 1, to: bytes.count, by: 4).map { bytes[$0] }
    }
}
