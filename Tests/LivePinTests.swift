import CoreGraphics
import XCTest

@MainActor
final class LivePinTests: XCTestCase {
    private let style = UITweaks().markStyle
    private let second = CGRect(x: 1512, y: -200, width: 1920, height: 1080)

    func testATeardropTurnsAwayFromTheEdgesOfTheScreenItIsOn() {
        func facing(_ x: CGFloat, _ y: CGFloat) -> PinTeardrop.Orientation {
            LivePin(number: 1, at: .point(CGPoint(x: x, y: y)), on: second, markStyle: style).orientation
        }
        XCTAssertEqual(facing(second.midX, second.midY), .upRight)
        XCTAssertEqual(facing(second.midX, second.minY + 2), .downRight)
        XCTAssertEqual(facing(second.maxX - 2, second.midY), .upLeft)
        XCTAssertEqual(facing(second.maxX - 2, second.minY + 2), .downLeft)
    }

    func testAnAreasTeardropStaysOutsideItAndInsideTheScreen() {
        let area = CGRect(x: 1700, y: 100, width: 300, height: 200)
        for corner in Pin.Corner.allCases {
            let pin = LivePin(number: 1, at: .area(area, tip: corner), on: second, markStyle: style)
            let square = pin.teardrop(style.pin).square
            XCTAssertTrue(square.intersection(area).isEmpty, "\(corner)")
            XCTAssertTrue(second.contains(square), "\(corner)")
            XCTAssertEqual(pin.teardrop(style.pin).tip, corner.point(of: area), "\(corner)")
        }
    }

    func testAPinMovesWithItsWindowAndKeepsFacingTheSameWay() {
        let pin = LivePin(number: 3, at: .point(CGPoint(x: second.maxX - 2, y: 300)), on: second, markStyle: style)
        let moved = LiveWindows.translated(Mark(pin, markStyle: style), by: CGVector(dx: -900, dy: 40))
        XCTAssertEqual(moved.livePin?.tip, CGPoint(x: second.maxX - 902, y: 340))
        XCTAssertEqual(moved.livePin?.orientation, pin.orientation)
        XCTAssertEqual(LiveWindows.point(of: moved), moved.livePin?.tip)
        XCTAssertEqual(moved.shapeExtent, moved.livePin?.frame(style.pin))
    }

    func testAPinsDrawnExtentHoldsItsTeardropAndItsArea() throws {
        let area = CGRect(x: 1700, y: 100, width: 300, height: 200)
        let pin = LivePin(number: 1, at: .area(area, tip: .topRight), on: second, markStyle: style)
        let extent = try XCTUnwrap(LiveInk.shapeExtent(of: Mark(pin, markStyle: style), markStyle: style))
        XCTAssertTrue(extent.contains(area))
        XCTAssertTrue(extent.contains(pin.teardrop(style.pin).square))
    }
}
