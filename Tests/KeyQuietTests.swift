import XCTest

final class KeyQuietTests: XCTestCase {
    func testATapSoonAfterAKeyBeginsNoDoubleTap() {
        var quiet = KeyQuiet()
        XCTAssertFalse(quiet.begins(sincePress: 1.0, presses: 7))
        XCTAssertTrue(quiet.begins(sincePress: 1.1, presses: 7))
    }

    func testAKeyBetweenTheTapsEndsTheDoubleTap() {
        var quiet = KeyQuiet()
        XCTAssertTrue(quiet.begins(sincePress: 5, presses: 7))
        XCTAssertTrue(quiet.continues(presses: 7))
        XCTAssertFalse(quiet.continues(presses: 8))
    }
}
