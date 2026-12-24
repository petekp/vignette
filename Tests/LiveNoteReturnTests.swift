import AppKit
import XCTest

@MainActor
final class LiveNoteReturnTests: XCTestCase {
    private func commandReturn(isRepeat: Bool) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
                                       characters: "\r", charactersIgnoringModifiers: "\r", isARepeat: isRepeat, keyCode: 36))
    }

    func testCommandReturnHeldDownSendsOnce() throws {
        let content = NoteContent()
        var sends = 0
        content.onCommandReturn = { sends += 1 }
        XCTAssertTrue(content.performKeyEquivalent(with: try commandReturn(isRepeat: false)))
        XCTAssertTrue(content.performKeyEquivalent(with: try commandReturn(isRepeat: true)), "a repeat goes nowhere else")
        XCTAssertEqual(sends, 1)
    }
}
