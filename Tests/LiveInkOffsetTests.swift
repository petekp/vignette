import CoreGraphics
import XCTest

@MainActor
final class LiveInkOffsetTests: XCTestCase {
    private let screens = [CGRect(x: 0, y: 0, width: 1000, height: 800), CGRect(x: 1000, y: 200, width: 1600, height: 900)]

    func testAPinOnADisplayThatWentMovesOntoTheNearestScreen() {
        let pin = CGRect(x: 2700, y: 500, width: 40, height: 40)
        let offset = LiveInk.offset(moving: pin, intoNearestOf: screens)
        XCTAssertEqual(pin.offsetBy(dx: offset.dx, dy: offset.dy), CGRect(x: 2560, y: 500, width: 40, height: 40))
    }

    func testAPinTheDockLeavesInSightStaysAndOneUnderItMoves() throws {
        let free = try XCTUnwrap(StateReport.visibleFrames.first), style = UITweaks().markStyle, liveInk = LiveInk(mayInk: { true })
        func offset(at tip: CGPoint) -> CGVector {
            liveInk.offsetIntoSight(of: Mark(LivePin(number: 1, at: .point(tip), on: free, markStyle: style), markStyle: style))
        }
        XCTAssertEqual(offset(at: CGPoint(x: free.midX, y: free.maxY - 2)), .zero)
        XCTAssertLessThan(offset(at: CGPoint(x: free.midX, y: free.maxY + 60)).dy, -60)
    }

    func testTheDockHidesWhatIsUnderItExceptInFullScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1000, height: 800), free = CGRect(x: 0, y: 30, width: 1000, height: 700)
        XCTAssertEqual(LiveWindows.visible(for: CGRect(x: 0, y: 30, width: 1000, height: 740), on: screen, free: free), free)
        XCTAssertEqual(LiveWindows.visible(for: CGRect(x: 0, y: 30, width: 500, height: 770), on: screen, free: free), free)
        XCTAssertEqual(LiveWindows.visible(for: CGRect(x: 0, y: 0, width: 500, height: 800), on: screen, free: free), screen)
        let underTheHousing = CGRect(x: 0, y: 28, width: 1000, height: 772)
        XCTAssertEqual(LiveWindows.visible(for: underTheHousing, on: screen, free: free, cameraHousing: 28), screen)
        XCTAssertEqual(LiveWindows.visible(for: underTheHousing.offsetBy(dx: 0, dy: 2), on: screen, free: free, cameraHousing: 28), free)
    }
}
