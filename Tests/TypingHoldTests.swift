import AppKit
import XCTest

final class TypingHoldTests: XCTestCase {
    private let browser = TypingHold.Newcomer(pid: 10, isOrdinary: true)
    private let other = TypingHold.Newcomer(pid: 11, isOrdinary: true)
    private let words = TypingHold.Field(hasKeys: true, holdsWords: true)
    private let empty = TypingHold.Field(hasKeys: true, holdsWords: false)

    private func typing() -> TypingHold {
        var hold = TypingHold()
        type(&hold, from: 0, to: 3)
        return hold
    }

    private func type(_ hold: inout TypingHold, from start: TimeInterval, to end: TimeInterval) {
        for time in stride(from: start, through: end, by: 0.2) { hold.fieldGotKey(at: time) }
    }

    func testAnAppThatComesForwardWhileThePersonTypesIsRefused() {
        var hold = typing()
        XCTAssertEqual(hold.keyBound(for: browser, over: words, at: 3.1), .keeps)
        XCTAssertEqual(hold.cameForward(browser, over: words, at: 3.12), .keeps)
        XCTAssertEqual(hold.keyBound(for: browser, over: words, at: 3.13), .keeps)
        XCTAssertEqual(hold.refusalsMade, 1)
    }

    func testAFieldWithUnsentWordsIsKeptThroughAPause() {
        var hold = typing()
        XCTAssertEqual(hold.cameForward(browser, over: words, at: 300), .keeps)
    }

    func testAnEmptyFieldIsKeptOnlyJustAfterAKey() {
        var hold = typing()
        XCTAssertNotNil(hold.keepsUntil(empty, at: 7.9))
        XCTAssertEqual(hold.cameForward(browser, over: empty, at: 8.5), .lets(.notTyping))
    }

    func testWordsNobodyTypedInThisFieldAreNotKept() {
        var fresh = TypingHold()
        XCTAssertEqual(fresh.cameForward(browser, over: words, at: 1), .lets(.notTyping))
        var hold = typing()
        hold.fieldChanged()
        XCTAssertEqual(hold.cameForward(browser, over: words, at: 3.1), .lets(.notTyping))
    }

    func testAFieldWithoutTheKeysIsNotKept() {
        var hold = typing()
        XCTAssertEqual(hold.cameForward(browser, over: .init(hasKeys: false, holdsWords: true), at: 3.1), .lets(.notTyping))
    }

    func testPromptsAndLaunchersAlwaysGetTheKeys() {
        var hold = typing()
        XCTAssertEqual(hold.cameForward(.init(pid: 12, isOrdinary: false), over: words, at: 3.1), .lets(.notOrdinary))
    }

    func testThePersonsOwnSwitchesGoAtOnce() {
        let switches: [(String, (inout TypingHold) -> Void)] = [
            ("a press of the mouse", { $0.personSigned(at: 3.1) }),
            ("Command still held", { $0.modifiersChanged(to: .command, at: 3.1) }),
            ("Command-Tab", { $0.modifiersChanged(to: .command, at: 3.05); $0.modifiersChanged(to: [], at: 3.1) }),
            ("Control with an arrow", { $0.modifiersChanged(to: .control, at: 3.05); $0.modifiersChanged(to: [], at: 3.1) }),
            ("Globe", { $0.modifiersChanged(to: .function, at: 3.05); $0.modifiersChanged(to: [], at: 3.1) }),
            ("Option-Space", { $0.modifiersChanged(to: .option, at: 3.05); $0.modifiersChanged(to: [], at: 3.1) }),
            ("Command-C and then Tab in one hold", {
                $0.modifiersChanged(to: .command, at: 3.05)
                $0.fieldGotKey(at: 3.06, holding: .command)
                $0.modifiersChanged(to: [], at: 3.1)
            }),
        ]
        for (name, act) in switches {
            var hold = typing()
            act(&hold)
            XCTAssertEqual(hold.cameForward(browser, over: words, at: 3.9), .lets(.personsOwn), name)
        }
    }

    func testASignStandsUntilThePersonTypesOn() {
        var hold = typing()
        hold.modifiersChanged(to: .command, at: 3.1)
        hold.modifiersChanged(to: [], at: 3.2)
        XCTAssertNil(hold.keepsUntil(words, at: 60))
        hold.fieldGotKey(at: 60)
        XCTAssertEqual(hold.cameForward(browser, over: words, at: 60.1), .keeps)
    }

    func testAShortcutTheFieldTookIsNoSignForLong() {
        var hold = typing()
        hold.modifiersChanged(to: .command, at: 3.1)
        hold.fieldGotKey(at: 3.2, holding: .command)
        hold.modifiersChanged(to: [], at: 3.3)
        XCTAssertNil(hold.keepsUntil(words, at: 4.2))
        XCTAssertEqual(hold.cameForward(browser, over: words, at: 4.4), .keeps)
    }

    func testAPressInTheFieldsWindowIsNoSignForLong() {
        var hold = typing()
        hold.personSigned(at: 3.1, inFieldsWindow: true)
        XCTAssertNil(hold.keepsUntil(words, at: 3.5))
        XCTAssertNotNil(hold.keepsUntil(words, at: 4.2))
    }

    func testAPressHeardOfLateCountsFromWhenItCame() {
        var hold = typing()
        hold.personSigned(at: 1.5)
        XCTAssertEqual(hold.cameForward(browser, over: words, at: 3.1), .keeps)
    }

    func testAnAppAskedForTwiceWithNoKeyBetweenGetsItsWay() {
        var hold = typing()
        XCTAssertEqual(hold.cameForward(browser, over: words, at: 3.1), .keeps)
        XCTAssertEqual(hold.cameForward(browser, over: words, at: 5), .lets(.cameAgain))
    }

    func testAnotherAppIsRefusedRightAfterTheFirst() {
        var hold = typing()
        XCTAssertEqual(hold.cameForward(browser, over: words, at: 3.1), .keeps)
        XCTAssertEqual(hold.cameForward(other, over: words, at: 3.2), .keeps)
    }

    func testAnAppThatKeepsComingGetsItsWayAfterTheLimit() {
        for (between, limit) in [(0.1, TypingHold.activations), (2, TypingHold.refusals)] {
            var hold = typing()
            var now: TimeInterval = 3.1
            for _ in 0..<limit {
                XCTAssertEqual(hold.cameForward(browser, over: words, at: now), .keeps)
                hold.fieldGotKey(at: now + 0.05)
                now += between
            }
            XCTAssertEqual(hold.cameForward(browser, over: words, at: now), .lets(.limit))
            hold.fieldGotKey(at: now + 11)
            XCTAssertEqual(hold.cameForward(browser, over: words, at: now + 11.1), .keeps)
        }
    }

    func testAnAppThatActivatesTwiceForOnePageIsRefusedOnceForIt() {
        var hold = typing()
        for page in 0..<TypingHold.refusals {
            let now = 3.1 + Double(page) * 2
            XCTAssertEqual(hold.cameForward(browser, over: words, at: now), .keeps)
            XCTAssertEqual(hold.cameForward(browser, over: words, at: now + 0.2), .keeps)
            hold.fieldGotKey(at: now + 0.5)
        }
        XCTAssertEqual(hold.refusalsMade, TypingHold.refusals)
    }

    func testThePersonsSwitchToAnAppJustRefusedGoesAtOnce() {
        var hold = typing()
        XCTAssertEqual(hold.keyBound(for: browser, over: words, at: 3.1), .keeps)
        hold.modifiersChanged(to: .command, at: 3.4)
        hold.modifiersChanged(to: [], at: 3.5)
        XCTAssertEqual(hold.cameForward(browser, over: words, at: 3.6), .lets(.personsOwn))
    }

    func testAModifierLetGoWhileAnotherAppHadTheKeysIsNoSignOnceThePersonTypesOn() {
        var hold = typing()
        hold.modifiersChanged(to: .command, at: 3.1)
        hold.fieldGotKey(at: 10)
        hold.modifiersChanged(to: [], at: 10.1)
        XCTAssertEqual(hold.cameForward(browser, over: words, at: 10.1), .keeps)
    }
}
