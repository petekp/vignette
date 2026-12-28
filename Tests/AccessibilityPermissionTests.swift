import XCTest

final class AccessibilityPermissionTests: XCTestCase {
    private func name(_ major: Int, _ minor: Int) -> String {
        AccessibilityPermission.on(OperatingSystemVersion(majorVersion: major, minorVersion: minor, patchVersion: 0)).name
    }

    func testThePermissionHasTheNameTheMacShows() {
        XCTAssertEqual(name(15, 7), "Accessibility")
        XCTAssertEqual(name(26, 4), "Accessibility")
        XCTAssertEqual(name(27, 0), "Device Control and Data Access")
        XCTAssertEqual(name(27, 2), "Device Control and Data Access")
        XCTAssertEqual(name(27, 3), "System & App Protection Override")
        XCTAssertEqual(name(28, 0), "System & App Protection Override")
    }
}
