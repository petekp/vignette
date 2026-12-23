import AppKit
import XCTest

final class LiveKeyTapTests: XCTestCase {
    private let everyKey: [(name: String, code: UInt32)] = [
        ("h", 4), ("space", 49), ("return", 36), ("tab", 48), ("delete", 51), ("left", 123), ("right", 124), ("down", 125), ("up", 126),
        ("dead circumflex on a French keyboard", 33), ("keypad enter", 76), ("escape", 53),
    ]
    private var keys: [(name: String, code: UInt32)] { everyKey.filter { $0.code != LiveEscape.keyCode } }
    private let deviceBits = NSEvent.ModifierFlags(rawValue: 0x207f)

    private func eachChord(_ check: (LiveInkChord, FieldKeys, _ first: NSEvent.ModifierFlags, _ second: NSEvent.ModifierFlags) -> Void) {
        for choice in LiveInkChord.allCases {
            let flags = choice.keys.map(\.flag)
            check(choice, FieldKeys(chord: choice.flags), flags[0], flags[1])
        }
    }

    func testAKeyTypedUnderTheChordGoesOnWithoutIt() {
        eachChord { choice, field, _, _ in
            for key in keys {
                XCTAssertEqual(field.flags(for: key.code, with: choice.flags), [], "\(choice.glyphs) \(key.name)")
                XCTAssertEqual(field.flags(for: key.code, with: choice.flags.union([.function, .numericPad, .capsLock])),
                               [.function, .numericPad, .capsLock], "\(choice.glyphs) \(key.name)")
            }
        }
    }

    func testAKeyIsStillTheFieldsWithOneOfTheChordsModifiersLetGoInEitherOrder() {
        eachChord { choice, field, first, second in
            for (stillDown, letGo) in [(first, second), (second, first)] {
                var field = field
                field.flagsChanged(stillDown)
                for key in everyKey { XCTAssertEqual(field.flags(for: key.code, with: stillDown), [], "\(choice.glyphs) \(key.name)") }
                field.flagsChanged(choice.flags)
                XCTAssertEqual(field.flags(for: 4, with: choice.flags), [], "\(choice.glyphs) pressed again before both were up")
                field.flagsChanged(letGo)
                field.flagsChanged([])
                XCTAssertTrue(field.isOver, choice.glyphs)
            }
        }
    }

    func testEveryKeyIsLeftAloneOnceTheChordIsLetGo() {
        eachChord { choice, field, _, _ in
            var field = field
            field.flagsChanged([])
            for key in everyKey {
                XCTAssertNil(field.flags(for: key.code, with: []), "\(choice.glyphs) \(key.name)")
                XCTAssertNil(field.flags(for: key.code, with: choice.flags), "\(choice.glyphs) \(key.name)")
            }
        }
    }

    func testShiftStillMakesACapitalUnlessItIsTheChords() {
        eachChord { choice, field, _, _ in
            let left = field.flags(for: 4, with: choice.flags.union(.shift))
            XCTAssertEqual(left, choice.flags.contains(.shift) ? [] : .shift, choice.glyphs)
        }
    }

    func testAKeyWithAnotherModifierIsAShortcutAndLeftAlone() {
        eachChord { choice, field, _, _ in
            for other in [NSEvent.ModifierFlags.control, .option, .command] where !choice.flags.contains(other) {
                for key in everyKey { XCTAssertNil(field.flags(for: key.code, with: choice.flags.union(other)), "\(choice.glyphs) \(key.name)") }
            }
        }
    }

    func testAKeyWithNoneOfTheChordsModifiersIsLeftAlone() {
        eachChord { choice, field, _, _ in
            for key in everyKey { XCTAssertNil(field.flags(for: key.code, with: []), "\(choice.glyphs) \(key.name)") }
        }
    }

    func testEscapeWithTheWholeChordIsLeftForItsHotkey() {
        eachChord { choice, field, _, _ in
            XCTAssertNil(field.flags(for: LiveEscape.keyCode, with: choice.flags), choice.glyphs)
            guard !choice.flags.contains(.shift) else { return }
            XCTAssertEqual(field.flags(for: LiveEscape.keyCode, with: choice.flags.union(.shift)), choice.flags, "\(choice.glyphs) with Shift joined")
        }
    }

    func testEscapeLosesTheChordOnceItsHotkeyIsHeldWithoutIt() {
        eachChord { choice, field, _, _ in
            var field = field
            field.escapeKeepsChord = false
            XCTAssertEqual(field.flags(for: LiveEscape.keyCode, with: choice.flags), [], choice.glyphs)
        }
    }

    func testTheBitsForEachSidesKeyGoWithTheirModifier() {
        eachChord { choice, field, _, _ in
            let left = field.flags(for: 4, with: choice.flags.union(.shift).union(deviceBits))
            for (flag, bits) in [(NSEvent.ModifierFlags.control, UInt(0x2001)), (.shift, 0x6), (.command, 0x18), (.option, 0x60)] {
                XCTAssertEqual(left.map { $0.rawValue & bits }, choice.flags.contains(flag) ? 0 : bits, choice.glyphs)
            }
        }
    }

    func testAReleaseNoEventToldOfCountsOnceTheKeyboardHasReadUpForASecond() {
        eachChord { choice, field, first, _ in
            var field = field
            field.read([], at: 10)
            field.read([], at: 10.9)
            XCTAssertFalse(field.isOver, choice.glyphs)
            field.read(first, at: 10.95)
            field.read([], at: 11)
            field.read([], at: 11.9)
            XCTAssertFalse(field.isOver, "\(choice.glyphs) was read down in between")
            field.read([], at: 12)
            XCTAssertTrue(field.isOver, choice.glyphs)
        }
    }

    func testTheKeyTypesWhatItTypesWithNoModifierInTheLayoutInUse() throws {
        func typed(_ code: UInt32, _ flags: NSEvent.ModifierFlags) throws -> String? {
            let event = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: true))
            event.modifierFlags = flags
            return NSEvent(cgEvent: event)?.characters
        }
        for choice in LiveInkChord.allCases {
            for code: UInt32 in [0, 4, 12, 14, 49] {
                let flags = try XCTUnwrap(FieldKeys(chord: choice.flags).flags(for: code, with: choice.flags))
                XCTAssertEqual(try typed(code, flags), try typed(code, []), choice.glyphs)
                XCTAssertNotEqual(try typed(code, flags), "", choice.glyphs)
            }
        }
    }

    func testShiftMayJoinTheChordOnlyWhileTheFieldHasTheKeys() {
        var chord = HeldChord([.control, .option])
        XCTAssertEqual(chord.flagsChanged([.control, .option]), .began)
        chord.shiftMayJoin = true
        XCTAssertNil(chord.flagsChanged([.control, .option, .shift]))
        XCTAssertTrue(chord.isHeld)
        XCTAssertNil(chord.flagsChanged([.control, .option]))
        XCTAssertEqual(chord.flagsChanged([.control, .option, .command]), .interrupted)

        XCTAssertNil(chord.flagsChanged([]))
        XCTAssertNil(chord.flagsChanged([.control, .option, .shift]), "Shift held first is a larger chord")
        XCTAssertNil(chord.flagsChanged([]))
        XCTAssertEqual(chord.flagsChanged([.control, .option]), .began)
        chord.shiftMayJoin = false
        XCTAssertEqual(chord.flagsChanged([.control, .option, .shift]), .interrupted)
    }

    func testTheChordIsPartlyDownFromWhenItBeginsUntilBothItsModifiersAreUp() {
        var chord = HeldChord([.control, .option])
        XCTAssertNil(chord.flagsChanged([.control, .option, .command]))
        XCTAssertNil(chord.flagsChanged([.control, .option]))
        XCTAssertFalse(chord.isAnyDown, "a larger chord never began it")
        XCTAssertNil(chord.flagsChanged([]))

        XCTAssertEqual(chord.flagsChanged([.control, .option]), .began)
        XCTAssertEqual(chord.flagsChanged(.option), .ended)
        XCTAssertTrue(chord.isAnyDown)
        XCTAssertNil(chord.flagsChanged([]))
        XCTAssertFalse(chord.isAnyDown)
    }
}
