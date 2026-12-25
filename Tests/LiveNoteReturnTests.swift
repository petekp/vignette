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

    private final class KeyWindow: NSWindow {
        override var canBecomeKey: Bool { true }
        override var isKeyWindow: Bool { true }
    }

    private func key(_ code: CGKeyCode, _ flags: CGEventFlags = [], isDown: Bool = true, isRepeat: Bool = false) throws -> NSEvent {
        let event = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: isDown))
        event.flags = flags
        event.setIntegerValueField(.keyboardEventAutorepeat, value: isRepeat ? 1 : 0)
        return try XCTUnwrap(NSEvent(cgEvent: event))
    }

    func testKeysThatWaitedAreTypedInTheNoteAsIfJustPressed() throws {
        let note = LiveNotePopover(at: PopoverPlace(at: .zero, edge: .below, body: .zero, foot: .zero))
        let window = KeyWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 200), styleMask: .borderless, backing: .buffered, defer: true)
        window.contentView = note.content
        XCTAssertTrue(window.makeFirstResponder(note.content.field))
        var returns: [Bool] = [], escapes = 0
        func take(_ key: NSEvent) -> Bool {
            note.content.field.currentEditor()?.inputContext?.activate()
            return note.take(key)
        }
        note.onReturn = { returns.append($0) }
        note.onEscape = { escapes += 1 }

        let codes: [CGKeyCode] = [0, 1, 2, 49, 3]
        let expected = try codes.map { try XCTUnwrap(key($0).characters) }.joined()
        for code in codes {
            XCTAssertTrue(take(try key(code)))
            XCTAssertTrue(take(try key(code, isDown: false)))
        }
        XCTAssertEqual(note.content.field.stringValue, expected)

        let accent = try key(14, .maskAlternate)
        let isDeadKey = accent.characters?.isEmpty == true
        if isDeadKey {
            XCTAssertTrue(take(accent))
            XCTAssertTrue(take(try key(14)))
        }
        let words = expected + (isDeadKey ? "é" : "")
        XCTAssertEqual(note.content.field.stringValue, words)

        XCTAssertTrue(take(try key(36)))
        XCTAssertTrue(take(try key(36, isRepeat: true)))
        XCTAssertEqual(returns, [false], "Return held down counts once")
        XCTAssertTrue(take(try key(36, .maskCommand)))
        XCTAssertEqual(returns, [false, true])
        XCTAssertTrue(take(try key(53)))
        XCTAssertEqual(escapes, 1)
        XCTAssertFalse(take(try key(48, .maskCommand)), "Cmd+Tab is the system's")
        XCTAssertFalse(take(try key(1, .maskCommand)), "the comment has no Cmd+S")
        window.sendEvent(try key(1, .maskCommand))
        XCTAssertEqual(note.content.field.stringValue, words, "posted again, Cmd+S does nothing here")
        for code in [123, 124, 115, 119] as [CGKeyCode] { XCTAssertTrue(take(try key(code, .maskSecondaryFn)), "\(code) moves the caret") }
        XCTAssertTrue(take(try key(123, [.maskSecondaryFn, .maskAlternate])))
        let othersKeys: [(CGKeyCode, CGEventFlags, String)] = [
            (123, .maskControl, "Control-Left"), (126, .maskControl, "Control-Up"), (49, .maskControl, "Control-Space"),
            (18, .maskControl, "Control-1"), (0, [.maskControl, .maskAlternate], "Control-Option-A"),
            (96, .maskSecondaryFn, "F5"), (103, [.maskSecondaryFn, .maskShift], "Shift-F11"),
        ]
        let unused = UnusedFieldKeys(menu: MainMenu.make())
        for (code, flags, name) in othersKeys {
            XCTAssertTrue(unused.contains(UInt32(code), with: try key(code, flags).modifierFlags), "\(name) is the system's or another app's")
        }
        XCTAssertEqual(note.content.field.stringValue, words)

        XCTAssertTrue(take(try key(14, .maskControl)), "Control-E goes to the end")
        let space = try key(49, .maskAlternate)
        XCTAssertTrue(take(space), "Option-Space types a space")
        XCTAssertEqual(note.content.field.stringValue, words + (try XCTUnwrap(space.characters)))
        XCTAssertTrue(take(try key(4, .maskControl)), "Control-H deletes")
        XCTAssertEqual(note.content.field.stringValue, words)
    }
}
