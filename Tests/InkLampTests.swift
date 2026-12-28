import XCTest

@MainActor
final class InkLampTests: XCTestCase {
    func testTheLightTrailsThePointerAndComesToRestOnIt() {
        let pointer = CGPoint(x: 400, y: 90)
        var lamp = InkLamp(at: .zero)
        XCTAssertTrue(lamp.follow(pointer, for: 5, lag: 0.5, sway: 0.15))
        XCTAssertLessThan(lamp.place.x, 40)

        var steps = 0
        while lamp.follow(pointer, for: 1.0 / 120, lag: 0.5, sway: 0.15), steps < 1000 { steps += 1 }
        XCTAssertLessThan(steps, 240)
        XCTAssertEqual(lamp.place, pointer)
    }

    func testWithNoLagTheLightIsOnThePointer() {
        var lamp = InkLamp(at: .zero)
        XCTAssertTrue(lamp.follow(CGPoint(x: 7, y: 8), for: 1.0 / 120, lag: 0, sway: 0.5))
        XCTAssertEqual(lamp.place, CGPoint(x: 7, y: 8))
        XCTAssertFalse(lamp.follow(CGPoint(x: 7, y: 8), for: 1.0 / 120, lag: 0, sway: 0.5))
    }
}
