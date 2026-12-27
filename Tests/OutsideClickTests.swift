import AppKit
import XCTest

@MainActor
final class OutsideClickTests: XCTestCase {
    private let window = NSWindow.Level.normal.rawValue

    func testALeftPressOnAnAppsWindowLeadsToThatApp() {
        XCTAssertTrue(OutsideClick.leadsAway(.leftMouseDown, holding: [], onLevel: window))
        XCTAssertTrue(OutsideClick.leadsAway(.leftMouseDown, holding: .shift, onLevel: window))
    }

    func testAPressThatLeavesTheAppBehindLeadsNowhere() {
        XCTAssertFalse(OutsideClick.leadsAway(.rightMouseDown, holding: [], onLevel: window))
        XCTAssertFalse(OutsideClick.leadsAway(.leftMouseDown, holding: .command, onLevel: window))
    }

    func testTheDesktopTheDockAndTheMenuBarLeadNowhere() {
        let desktop = Int(CGWindowLevelForKey(.desktopIconWindow)), dock = Int(CGWindowLevelForKey(.dockWindow))
        for level in [desktop, dock, NSWindow.Level.mainMenu.rawValue, nil] {
            XCTAssertFalse(OutsideClick.leadsAway(.leftMouseDown, holding: [], onLevel: level))
        }
    }
}
