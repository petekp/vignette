import AppKit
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
}
