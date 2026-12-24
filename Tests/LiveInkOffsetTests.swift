import CoreGraphics
import XCTest

@MainActor
final class LiveInkOffsetTests: XCTestCase {
    private let screens = [CGRect(x: 0, y: 0, width: 1000, height: 800), CGRect(x: 1000, y: 200, width: 1600, height: 900)]

    func testAPinOnADisplayThatWentMovesOntoTheNearestScreen() {
        let pin = CGRect(x: 2700, y: 500, width: 40, height: 40)
        let offset = LiveInk.offset(moving: pin, ontoNearestOf: screens)
        XCTAssertEqual(pin.offsetBy(dx: offset.dx, dy: offset.dy), CGRect(x: 2560, y: 500, width: 40, height: 40))
    }

    func testAPinSomeScreenShowsStaysWhereItIs() {
        XCTAssertEqual(LiveInk.offset(moving: CGRect(x: 980, y: 100, width: 40, height: 40), ontoNearestOf: screens), .zero)
    }
}
