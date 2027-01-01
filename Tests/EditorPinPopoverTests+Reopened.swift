import AppKit
import XCTest

extension EditorPinPopoverTests {
    func testAPinOpenedAgainWhileItsCommentClosesTurnsThatCommentRound() throws {
        try XCTSkipIf(Settings.shared.motionScale == 0, "Reduce Motion is on, so the comment only fades")
        let popover = try openPin(comments: ["First"])
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 1))
        view.handle(.composer(.close))
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.05))
        let closing = try XCTUnwrap(popover.window.panel.drawn).shares
        XCTAssertLessThan(closing.away, 1)
        view.openInView(popover.pin)
        XCTAssertTrue(view.pinUI.composer === popover)
        XCTAssertEqual(try XCTUnwrap(popover.window.panel.drawn).shares, closing)
        try type("Second", in: popover)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 1.2))
        XCTAssertEqual(try XCTUnwrap(popover.window.panel.drawn).shares, .whole)
        XCTAssertEqual(popover.window.panel.alphaValue, 1)
        view.handle(.composer(.close))
        XCTAssertEqual(comments, ["First", "Second"])
    }
}
