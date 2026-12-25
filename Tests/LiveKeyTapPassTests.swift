import AppKit
import XCTest

@MainActor
final class LiveKeyTapPassTests: XCTestCase {
    private func waitingLink() throws -> LiveKeyTap.Link {
        let link = LiveKeyTap.Link(FieldKeys(chord: [.control, .option], unused: UnusedFieldKeys(menu: MainMenu.make())))
        link.open(try XCTUnwrap(CFMachPortCreate(nil, nil, nil, nil)))
        link.flagsChanged([])
        XCTAssertEqual(link.pressed(), 1)
        return link
    }

    private func event(_ code: CGKeyCode, _ flags: NSEvent.ModifierFlags = [], isDown: Bool = true) throws -> CGEvent {
        let event = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: isDown))
        event.modifierFlags = flags
        return event
    }

    private func waitingKeys(of link: LiveKeyTap.Link) -> [String] {
        var keys: [String] = []
        while let key = link.nextKey(for: 1) { keys.append("\(key.event.getIntegerValueField(.keyboardEventKeycode)) \(key.isDown ? "down" : "up")") }
        return keys
    }

    func testAnAppleKeyboardsTopRowAndGlobeShortcutsGoOnUnchangedWhileLettersWait() throws {
        let link = try waitingLink()
        let missionControl: CGKeyCode = 160, spotlight: CGKeyCode = 129, dictation: CGKeyCode = 176, focus: CGKeyCode = 178
        let c: CGKeyCode = 8, f: CGKeyCode = 3, space: CGKeyCode = 49
        let others: [(CGKeyCode, NSEvent.ModifierFlags)] = [
            (missionControl, []), (spotlight, []), (dictation, []), (focus, []), (missionControl, .function), (dictation, .command),
            (c, .function), (f, [.function, .control]), (space, .function),
        ]
        for (code, flags) in others {
            for isDown in [true, false] {
                let pressed = try event(code, flags, isDown: isDown)
                XCTAssertTrue(link.pass(pressed, isDown: isDown) === pressed, "\(code) \(flags.rawValue)")
                XCTAssertEqual(pressed.modifierFlags, flags, "\(code)")
            }
        }
        let fieldsKeys: [(CGKeyCode, NSEvent.ModifierFlags)] = [(c, []), (123, [.function, .numericPad]), (117, .function), (76, .function), (83, .numericPad)]
        for (code, flags) in fieldsKeys { XCTAssertNil(link.pass(try event(code, flags), isDown: true), "\(code) is the field's") }
        XCTAssertEqual(waitingKeys(of: link), fieldsKeys.map { "\($0.0) down" })
    }

    func testAWaitingKeysReleaseWaitsBehindItWhateverModifiersAreDownByThen() throws {
        let link = try waitingLink()
        let s: CGKeyCode = 1, h: CGKeyCode = 4
        XCTAssertNil(link.pass(try event(s), isDown: true))
        XCTAssertNil(link.pass(try event(h), isDown: true))
        XCTAssertNil(link.pass(try event(s, .command, isDown: false), isDown: false))
        XCTAssertNotNil(link.pass(try event(s, .command), isDown: true))
        XCTAssertNotNil(link.pass(try event(s, .command, isDown: false), isDown: false))
        XCTAssertEqual(waitingKeys(of: link), ["1 down", "4 down", "1 up"])
    }

    func testKeysPassUnchangedBeforeAPressAndOnceNoneWaits() throws {
        let link = LiveKeyTap.Link(FieldKeys(chord: [.control, .option], unused: UnusedFieldKeys(menu: MainMenu.make())))
        link.open(try XCTUnwrap(CFMachPortCreate(nil, nil, nil, nil)))
        let chord: NSEvent.ModifierFlags = [.control, .option]
        let before = try event(4, chord)
        XCTAssertTrue(link.pass(before, isDown: true) === before)
        XCTAssertEqual(before.modifierFlags, chord)
        XCTAssertEqual(link.pressed(), 1)
        XCTAssertNil(link.pass(try event(5, chord), isDown: true))
        XCTAssertEqual(link.nextKey(for: 1)?.fieldFlags, [])
        XCTAssertNil(link.nextKey(for: 1))
        link.setFieldTakesKeys(true)
        let after = try event(5, chord)
        XCTAssertTrue(link.pass(after, isDown: true) === after)
        XCTAssertEqual(after.modifierFlags, [], "the field takes it without the chord")
    }
}
