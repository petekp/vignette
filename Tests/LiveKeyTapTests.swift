import AppKit
import XCTest

@MainActor
final class LiveKeyTapTests: XCTestCase {
    private let unused = UnusedFieldKeys(menu: MainMenu.make())
    private let everyKey: [(name: String, code: UInt32)] = [
        ("h", 4), ("space", 49), ("return", 36), ("tab", 48), ("delete", 51), ("left", 123), ("right", 124), ("down", 125), ("up", 126),
        ("dead circumflex on a French keyboard", 33), ("keypad enter", 76), ("escape", 53),
    ]
    private var keys: [(name: String, code: UInt32)] { everyKey.filter { $0.code != LiveEscape.keyCode } }
    private let deviceBits = NSEvent.ModifierFlags(rawValue: 0x207f)

    private func eachChord(_ check: (LiveInkChord, FieldKeys, _ first: NSEvent.ModifierFlags, _ second: NSEvent.ModifierFlags) -> Void) {
        for choice in LiveInkChord.allCases {
            let flags = choice.keys.map(\.flag)
            check(choice, FieldKeys(chord: choice.flags, unused: unused), flags[0], flags[1])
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
                let flags = try XCTUnwrap(FieldKeys(chord: choice.flags, unused: unused).flags(for: code, with: choice.flags))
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

    // MARK: Keys typed before the field has them

    func testAKeyTypedBeforeTheFieldHasTheKeysWaitsWithTheChordHeldPartlyHeldOrLetGo() {
        eachChord { choice, field, first, second in
            for key in keys {
                for held in [choice.flags, first, second] {
                    XCTAssertEqual(field.beforeField(key.code, with: held), .waits([]), "\(choice.glyphs) \(key.name)")
                }
            }
            var letGo = field
            letGo.flagsChanged([])
            for flags in [NSEvent.ModifierFlags(), .shift, .option] {
                for key in keys {
                    XCTAssertEqual(letGo.beforeField(key.code, with: flags), .waits(flags), "\(choice.glyphs) \(key.name)")
                }
            }
            letGo.chordBegan()
            XCTAssertEqual(letGo.beforeField(4, with: choice.flags), .waits([]), "\(choice.glyphs) pressed again")
        }
    }

    func testAShortcutWithTheChordAndAnotherModifierNeverWaits() {
        eachChord { choice, field, _, _ in
            for other in [NSEvent.ModifierFlags.control, .option, .command] where !choice.flags.contains(other) {
                let flags = choice.flags.union(other)
                for key in everyKey { XCTAssertEqual(field.beforeField(key.code, with: flags), .goesOn(flags), "\(choice.glyphs) \(key.name)") }
            }
        }
    }

    func testAKeyTheFieldHasNoUseForGoesOnAtOnceAsItWasPressed() {
        let f5: UInt32 = 96, f6: UInt32 = 97, left: UInt32 = 123, space: UInt32 = 49, one: UInt32 = 18, h: UInt32 = 4
        eachChord { choice, field, _, _ in
            var letGo = field
            letGo.flagsChanged([])
            for key in [f5, f6] {
                XCTAssertEqual(field.beforeField(key, with: choice.flags), .goesOn(choice.flags), choice.glyphs)
                for flags in [NSEvent.ModifierFlags(), .function, .shift, .option, .control] {
                    XCTAssertEqual(letGo.beforeField(key, with: flags), .goesOn(flags), "\(choice.glyphs) \(key)")
                }
            }
            for key in [left, space, one] { XCTAssertEqual(letGo.beforeField(key, with: .control), .goesOn(.control), "\(choice.glyphs) \(key)") }
            XCTAssertEqual(letGo.beforeField(h, with: [.control, .option]), .goesOn([.control, .option]), choice.glyphs)
            for key in [left, space, one, h] { XCTAssertEqual(letGo.beforeField(key, with: []), .waits([]), "\(choice.glyphs) \(key)") }
            XCTAssertEqual(letGo.beforeField(h, with: .control), .waits(.control), "\(choice.glyphs) deletes")
        }
    }

    func testACommandKeyWaitsOnlyWhenTheCommentOrVignettesMenuHasIt() {
        let s: UInt32 = 1, a: UInt32 = 0, z: UInt32 = 6, c: UInt32 = 8, v: UInt32 = 9
        let returnKey: UInt32 = 36, delete: UInt32 = 51, left: UInt32 = 123, pageDown: UInt32 = 121
        let used: [(UInt32, NSEvent.ModifierFlags)] = [
            (a, .command), (z, .command), (z, [.command, .shift]), (c, .command), (v, .command), (v, [.command, .capsLock]),
            (returnKey, .command), (returnKey, [.command, .shift]), (delete, .command), (47, .command),
            (left, [.command, .function, .numericPad]), (left, [.command, .shift, .function, .numericPad]),
        ]
        let unused: [(UInt32, NSEvent.ModifierFlags)] = [
            (s, .command), (s, [.command, .shift]), (c, [.command, .shift]), (v, [.command, .option]), (a, [.command, .control]),
            (left, [.command, .option, .function, .numericPad]), (pageDown, [.command, .function]), (48, .command), (48, [.command, .shift]), (49, .command), (96, [.command, .function]),
        ]
        eachChord { choice, field, _, _ in
            var letGo = field
            letGo.flagsChanged([])
            for (key, flags) in used { XCTAssertEqual(letGo.beforeField(key, with: flags), .waits(flags), "\(choice.glyphs) \(key) \(flags.rawValue)") }
            for (key, flags) in unused { XCTAssertEqual(letGo.beforeField(key, with: flags), .goesOn(flags), "\(choice.glyphs) \(key) \(flags.rawValue)") }
        }
    }

    func testEscapeNeverWaitsAndGoesOnAsItsHotkeyIsHeld() {
        eachChord { choice, field, first, _ in
            for held in [choice.flags, choice.flags.union(.shift), first, []] {
                var field = field
                XCTAssertEqual(field.beforeField(LiveEscape.keyCode, with: held), .goesOn(choice.flags), choice.glyphs)
                field.escapeKeepsChord = false
                XCTAssertEqual(field.beforeField(LiveEscape.keyCode, with: held), .goesOn([]), choice.glyphs)
            }
        }
    }

    private func typed(_ text: String, into waiting: inout WaitingKeys<String>) -> String {
        text.enumerated().filter { !waiting.take(String($0.element), keyCode: UInt32($0.offset), isDown: true, isRepeat: false) }.map { String($0.element) }.joined()
    }

    private func given(_ press: Int, by waiting: inout WaitingKeys<String>) -> String {
        var text = ""
        while let key = waiting.next(for: press) { text += key }
        return text
    }

    func testKeysWaitFromThePressUntilTheFieldHasTakenThemAllInOrder() {
        var waiting = WaitingKeys<String>()
        XCTAssertEqual(typed("ab", into: &waiting), "ab", "before a press a key goes on")
        let press = waiting.pressed(at: 0)
        XCTAssertEqual(typed("hell", into: &waiting), "")
        XCTAssertEqual(waiting.next(for: press), "h")
        XCTAssertEqual(typed("o", into: &waiting), "", "a key typed as the field takes the others goes behind them")
        XCTAssertEqual(given(press, by: &waiting), "ello")
        XCTAssertFalse(waiting.isWaiting)
        XCTAssertEqual(typed("!", into: &waiting), "!")
    }

    func testKeysTypedAfterASecondPressWaitForItsField() {
        var waiting = WaitingKeys<String>()
        let first = waiting.pressed(at: 0)
        XCTAssertEqual(typed("one", into: &waiting), "")
        let second = waiting.pressed(at: 0.1)
        XCTAssertEqual(typed("two", into: &waiting), "")
        XCTAssertEqual(given(first, by: &waiting), "one")
        XCTAssertTrue(waiting.isWaiting)
        XCTAssertFalse(waiting.isWaiting(for: first))
        XCTAssertEqual(typed("!", into: &waiting), "")
        XCTAssertEqual(given(second, by: &waiting), "two!")
        XCTAssertFalse(waiting.isWaiting)
    }

    func testAPressThatOpensNoFieldGivesItsKeysBackOnce() {
        var waiting = WaitingKeys<String>()
        let press = waiting.pressed(at: 0)
        XCTAssertEqual(typed("abc", into: &waiting), "")
        XCTAssertEqual(waiting.end(press), ["a", "b", "c"])
        XCTAssertEqual(waiting.end(press), [])
        XCTAssertNil(waiting.next(for: press))
        XCTAssertEqual(typed("d", into: &waiting), "d")
    }

    func testTheReleaseOfAKeyTheFieldTookNeverGoesBackAlone() {
        var waiting = WaitingKeys<String>()
        let press = waiting.pressed(at: 0)
        for (key, isDown, isRepeat) in [("down", true, false), ("repeat", true, true), ("up", false, false)] {
            XCTAssertTrue(waiting.take(key, keyCode: 36, isDown: isDown, isRepeat: isRepeat))
        }
        XCTAssertEqual(waiting.next(for: press), "down", "Return closes the field")
        XCTAssertEqual(waiting.endToGiveBack(press), [])

        let next = waiting.pressed(at: 1)
        XCTAssertTrue(waiting.take("down", keyCode: 36, isDown: true, isRepeat: false))
        XCTAssertEqual(waiting.endToGiveBack(next), ["down"])
    }

    func testAKeyTheFieldTookIsGivenBackWhenTypedAgainForAPressWithNoField() {
        var waiting = WaitingKeys<String>()
        let press = waiting.pressed(at: 0)
        XCTAssertTrue(waiting.take("h", keyCode: 4, isDown: true, isRepeat: false))
        XCTAssertEqual(waiting.next(for: press), "h")
        XCTAssertNil(waiting.next(for: press))
        waiting.released(4)

        let next = waiting.pressed(at: 1)
        XCTAssertTrue(waiting.take("h again", keyCode: 4, isDown: true, isRepeat: false))
        XCTAssertEqual(waiting.endToGiveBack(next), ["h again"])
    }

    func testAKeyTypedWhileOthersGoBackFollowsThem() {
        var waiting = WaitingKeys<String>()
        let press = waiting.pressed(at: 0)
        XCTAssertFalse(waiting.followsKeysGoingBack())
        XCTAssertEqual(typed("ab", into: &waiting), "")
        XCTAssertEqual(waiting.endToGiveBack(press), ["a", "b"])
        waiting.cameBack()
        XCTAssertTrue(waiting.followsKeysGoingBack(), "b has not reached the app")
        waiting.cameBack()
        XCTAssertTrue(waiting.followsKeysGoingBack(), "the key behind b has not")
        waiting.cameBack()
        waiting.cameBack()
        XCTAssertFalse(waiting.followsKeysGoingBack())
        waiting.goBack(1)
        XCTAssertTrue(waiting.followsKeysGoingBack(), "the field had no use for a key")
    }

    func testWhatTheTapsHandOverRunsInOrderAndAMenuOpenedFromItHoldsUpNothing() {
        let closed = expectation(description: "the menu closed")
        var order: [String] = [], queueRan = false
        EventTapThread.onMain {
            order.append("press")
            DispatchQueue.main.async { queueRan = true }
            EventTapThread.onMain { order.append("chord let go") }
            let end = Date().addingTimeInterval(5)
            while !queueRan || order.count < 3, Date() < end { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
            closed.fulfill()
        }
        EventTapThread.onMain { order.append("release") }
        wait(for: [closed], timeout: 10)
        XCTAssertTrue(queueRan)
        XCTAssertEqual(order, ["press", "release", "chord let go"])
    }

    func testKeysTheFieldCannotTakeAreAddedToThePinsWords() throws {
        func key(_ code: CGKeyCode, _ flags: NSEvent.ModifierFlags = [], isDown: Bool = true) throws -> WaitingKey {
            WaitingKey(event: try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: isDown)), isDown: isDown, fieldFlags: flags)
        }
        func letter(_ code: CGKeyCode) throws -> String { try XCTUnwrap(key(code).forField?.characters) }
        let keys = try [key(4), key(4, isDown: false), key(49), key(0), key(51), key(1), key(36), key(125), key(9, .command)]
        XCTAssertEqual(WaitingKey.words("ok ", thenTyping: keys), try "ok " + letter(4) + letter(49) + letter(1))
        XCTAssertEqual(WaitingKey.words("", thenTyping: [try key(51)]), "")
    }

    func testKeysGoBackOnceTheyHaveWaitedTheLimitWithTheButtonUp() {
        var waiting = WaitingKeys<String>()
        let limit = WaitingKeys<String>.limit
        _ = waiting.pressed(at: 10)
        XCTAssertEqual(typed("ab", into: &waiting), "")
        XCTAssertEqual(waiting.endIfLate(isButtonDown: true, at: 10 + limit * 3), [], "an area is still being drawn")
        XCTAssertEqual(waiting.endIfLate(isButtonDown: false, at: 10 + limit * 3.9), [])
        XCTAssertEqual(waiting.endIfLate(isButtonDown: false, at: 10 + limit * 4), ["a", "b"])
        XCTAssertFalse(waiting.isWaiting)
        XCTAssertEqual(waiting.endIfLate(isButtonDown: false, at: 10 + limit * 5), [])
    }

    func testTheRepeatsAndTheReleaseOfAKeyGoWhereItsPressWent() {
        var waiting = WaitingKeys<String>()
        _ = waiting.pressed(at: 0)
        XCTAssertFalse(waiting.take("repeat", keyCode: 4, isDown: true, isRepeat: true), "it went down before the press")
        XCTAssertFalse(waiting.take("up", keyCode: 4, isDown: false, isRepeat: false))
        XCTAssertTrue(waiting.take("down", keyCode: 5, isDown: true, isRepeat: false))
        XCTAssertTrue(waiting.take("repeat", keyCode: 5, isDown: true, isRepeat: true))
        XCTAssertTrue(waiting.take("up", keyCode: 5, isDown: false, isRepeat: false))
        XCTAssertFalse(waiting.take("up", keyCode: 5, isDown: false, isRepeat: false), "it came up already")

        XCTAssertTrue(waiting.take("down", keyCode: 6, isDown: true, isRepeat: false))
        _ = waiting.end(1)
        waiting.released(6)
        _ = waiting.pressed(at: 1)
        XCTAssertFalse(waiting.take("repeat", keyCode: 6, isDown: true, isRepeat: true), "it came up between the presses")
    }
}
