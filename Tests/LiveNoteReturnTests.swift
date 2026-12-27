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

    func testEscTakesBackAComposedWordBeforeItClosesTheComment() throws {
        let note = LiveNotePopover(at: PopoverPlace(at: .zero, edge: .below, body: .zero, foot: .zero))
        let window = KeyWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 200), styleMask: .borderless, backing: .buffered, defer: true)
        window.contentView = note.content
        XCTAssertTrue(window.makeFirstResponder(note.content.field))
        note.setSessions(.init(destinations: [], complete: true, fresh: true))
        var escapes = 0
        note.onEscape = { escapes += 1 }
        func take(_ key: NSEvent) {
            note.content.field.currentEditor()?.inputContext?.activate()
            note.take(key)
        }
        let text = try XCTUnwrap(note.messageText), escape = #selector(NSResponder.cancelOperation(_:))

        text.insertText("make ", replacementRange: NSRange(location: NSNotFound, length: 0))
        text.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertFalse(note.readComposing())
        XCTAssertTrue(note.control(note.content.field, textView: text, doCommandBy: escape))
        XCTAssertEqual(note.content.field.stringValue, "make ")
        XCTAssertFalse(note.isComposing)
        XCTAssertEqual(escapes, 0)
        XCTAssertTrue(note.readComposing())
        XCTAssertTrue(note.control(note.content.field, textView: text, doCommandBy: escape))
        XCTAssertEqual(escapes, 1)

        let accent = try key(14, .maskAlternate)
        try XCTSkipUnless(accent.characters?.isEmpty == true, "this keyboard layout has no dead key on Option-E")
        for start in ["", "@"] {
            text.insertText(start, replacementRange: NSRange(location: 0, length: (text.string as NSString).length))
            take(accent)
            XCTAssertTrue(note.isComposing)
            XCTAssertFalse(note.readComposing())
            take(try key(53))
            XCTAssertEqual(note.content.field.stringValue, start + "´")
            XCTAssertEqual(escapes, 1)
            XCTAssertTrue(note.readComposing())
        }
        text.insertText("", replacementRange: NSRange(location: 0, length: 2))
        take(try key(53))
        XCTAssertEqual(escapes, 2)
    }

    private func press(_ key: NSEvent, in note: LiveNotePopover) {
        note.content.field.currentEditor()?.inputContext?.activate()
        note.take(key)
    }

    private func noteSearching(for words: String) throws -> (note: LiveNotePopover, window: NSWindow) {
        let note = LiveNotePopover(at: PopoverPlace(at: .zero, edge: .below, body: .zero, foot: .zero))
        let window = KeyWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 200), styleMask: .borderless, backing: .buffered, defer: true)
        window.contentView = note.content
        XCTAssertTrue(window.makeFirstResponder(note.content.field))
        note.setSessions(.init(destinations: [AgentDestination(id: "i", name: "Inbox", detail: "/Users/p/Code/vignette", address: .claudeSession("i"),
                                                               lastUsed: Date(timeIntervalSince1970: 0))], complete: true, fresh: true))
        for letter in "@" + words {
            press(try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                characters: String(letter), charactersIgnoringModifiers: String(letter), isARepeat: false, keyCode: 0)), in: note)
        }
        XCTAssertNotNil(note.search.open)
        return (note, window)
    }

    func testEscHeldDownAsItEndsAComposedWordKeepsTheListOpen() throws {
        let (note, window) = try noteSearching(for: "in")
        defer { window.contentView = nil }
        var escapes = 0
        note.onEscape = { escapes += 1 }
        let text = try XCTUnwrap(note.messageText)
        text.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertFalse(note.readComposing())
        XCTAssertTrue(note.control(note.content.field, textView: text, doCommandBy: #selector(NSResponder.cancelOperation(_:))))
        XCTAssertTrue(note.readComposing())
        XCTAssertNotNil(note.search.open)
        press(try key(53, isRepeat: true), in: note)
        XCTAssertNotNil(note.search.open)
        XCTAssertEqual(note.content.field.stringValue, "@in")
        press(try key(53), in: note)
        XCTAssertNil(note.search.open)
        XCTAssertEqual(note.content.field.stringValue, "")
        XCTAssertEqual(escapes, 0)
    }

    func testCommandWTakesTheSameStepsAsEsc() throws {
        let (note, window) = try noteSearching(for: "in")
        defer { window.contentView = nil }
        var escapes = 0
        note.onEscape = { escapes += 1 }
        let text = try XCTUnwrap(note.messageText)
        func pressCommandW(isRepeat: Bool = false) {
            text.inputContext?.activate()
            let commandW = NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: .command, timestamp: 0, windowNumber: 0, context: nil,
                characters: "w", charactersIgnoringModifiers: "w", isARepeat: isRepeat, keyCode: 13)
            XCTAssertEqual(commandW.map(window.performKeyEquivalent), true)
        }

        pressCommandW()
        XCTAssertNil(note.search.open)
        XCTAssertEqual(escapes, 0)

        text.insertText("make ", replacementRange: NSRange(location: 0, length: (text.string as NSString).length))
        pressCommandW()
        pressCommandW(isRepeat: true)
        XCTAssertEqual(escapes, 1)

        let accent = try key(14, .maskAlternate)
        try XCTSkipUnless(accent.characters?.isEmpty == true, "this keyboard layout has no dead key on Option-E")
        for (words, close) in [("make ´", { self.press($0, in: note) }), ("make ´´", { _ in pressCommandW() })] as [(String, (NSEvent) -> Void)] {
            press(accent, in: note)
            XCTAssertFalse(note.readComposing())
            close(try key(53))
            XCTAssertEqual(note.content.field.stringValue, words)
            XCTAssertTrue(note.readComposing())
            XCTAssertEqual(escapes, 1)
        }
    }

    func testInlinePredictionsStayOffAfterASearch() throws {
        let (note, window) = try noteSearching(for: "in")
        defer { window.contentView = nil }
        note.search.cancel()
        XCTAssertNil(note.search.open)
        XCTAssertEqual(note.messageText?.inlinePredictionType, .no)
    }

    func testKeysThatWaitedAreTypedInTheNoteAsIfJustPressed() throws {
        let note = LiveNotePopover(at: PopoverPlace(at: .zero, edge: .below, body: .zero, foot: .zero))
        let window = KeyWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 200), styleMask: .borderless, backing: .buffered, defer: true)
        window.contentView = note.content
        XCTAssertTrue(window.makeFirstResponder(note.content.field))
        var returns: [Bool] = [], escapes = 0
        func take(_ key: NSEvent) {
            note.content.field.currentEditor()?.inputContext?.activate()
            note.take(key)
        }
        note.onReturn = { returns.append($0) }
        note.onEscape = { escapes += 1 }

        let codes: [CGKeyCode] = [0, 1, 2, 49, 3]
        let expected = try codes.map { try XCTUnwrap(key($0).characters) }.joined()
        for code in codes {
            take(try key(code))
            take(try key(code, isDown: false))
        }
        XCTAssertEqual(note.content.field.stringValue, expected)

        let accent = try key(14, .maskAlternate)
        let isDeadKey = accent.characters?.isEmpty == true
        if isDeadKey {
            take(accent)
            take(try key(14))
        }
        let words = expected + (isDeadKey ? "é" : "")
        XCTAssertEqual(note.content.field.stringValue, words)

        take(try key(36))
        take(try key(36, isRepeat: true))
        XCTAssertEqual(returns, [false], "Return held down counts once")
        take(try key(36, .maskCommand))
        XCTAssertEqual(returns, [false, true])
        take(try key(53))
        XCTAssertEqual(escapes, 1)
        for code in [48, 1] as [CGKeyCode] { take(try key(code, .maskCommand)) }
        XCTAssertEqual(note.content.field.stringValue, words, "Cmd+Tab and Cmd+S type nothing")
        for code in [123, 124, 115, 119] as [CGKeyCode] { take(try key(code, .maskSecondaryFn)) }
        take(try key(123, [.maskSecondaryFn, .maskAlternate]))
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

        take(try key(14, .maskControl))
        let space = try key(49, .maskAlternate)
        take(space)
        XCTAssertEqual(note.content.field.stringValue, words + (try XCTUnwrap(space.characters)))
        take(try key(4, .maskControl))
        XCTAssertEqual(note.content.field.stringValue, words)

        let arrow: CGEventFlags = [.maskCommand, .maskSecondaryFn, .maskNumericPad]
        let letter = try XCTUnwrap(key(0).characters)
        take(try key(123, arrow))
        take(try key(0))
        XCTAssertEqual(note.content.field.stringValue, letter + words, "Cmd+Left goes to the start before the next letter")
        take(try key(124, arrow))
        take(try key(51, .maskCommand))
        take(try key(0))
        XCTAssertEqual(note.content.field.stringValue, letter, "Cmd+Delete clears the line before the next letter")
    }
}
