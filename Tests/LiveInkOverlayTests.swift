import AppKit
import XCTest

@MainActor
final class LiveInkOverlayTests: XCTestCase {
    func testAnOverlayTakesThePointerOnlyWhileInkingWithNoTap() throws {
        let overlay = LiveInkOverlay(screen: try XCTUnwrap(NSScreen.screens.first), display: CGMainDisplayID())
        defer { overlay.close() }
        XCTAssertTrue(overlay.ignoresMouseEvents, "at rest the pointer is the app's")

        overlay.tapTakesPresses = true
        overlay.setInking(true)
        XCTAssertTrue(overlay.ignoresMouseEvents, "the app under it keeps its hover state")

        overlay.tapTakesPresses = false
        XCTAssertFalse(overlay.ignoresMouseEvents, "macOS turned the tap off, so presses would reach the app")

        overlay.setInking(false)
        XCTAssertTrue(overlay.ignoresMouseEvents, "inking ended")

        overlay.tapTakesPresses = true
        overlay.setInking(true)
        XCTAssertTrue(overlay.ignoresMouseEvents, "the next hold has a tap again")
    }
}
