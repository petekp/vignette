import AppKit
import Carbon.HIToolbox
import XCTest

final class ModifierChordTests: XCTestCase {
    private let chordFlags: NSEvent.ModifierFlags = [.control, .option]

    private func event(_ type: NSEvent.EventType, _ keyCode: Int, at time: TimeInterval, _ flags: NSEvent.ModifierFlags) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: type, location: .zero, modifierFlags: flags, timestamp: time, windowNumber: 0, context: nil,
                                       characters: "", charactersIgnoringModifiers: "", isARepeat: false, keyCode: UInt16(keyCode)))
    }

    @MainActor func testAHoldBeginsAgainAfterAKeyEndedTheLastOneAndItsReleaseWasNeverHeard() throws {
        var changes: [HeldChord.Change] = []
        let chord = ModifierChord(chordFlags, tag: "test", name: "the chord") { changes.append($0) }
        chord.heard(try event(.flagsChanged, kVK_Option, at: 10, chordFlags))
        chord.heard(try event(.keyDown, kVK_ANSI_K, at: 10.1, chordFlags))
        XCTAssertEqual(changes, [.began, .interrupted])
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.2))
        XCTAssertFalse(chord.isAnyDown)
        chord.heard(try event(.flagsChanged, kVK_Option, at: 11, chordFlags))
        XCTAssertEqual(changes, [.began, .interrupted, .began])
    }

    @MainActor func testAKeyHeardEndsTheHoldAtOnceButNotEscNorAKeyOfTheField() throws {
        var changes: [HeldChord.Change] = []
        let chord = ModifierChord(chordFlags, tag: "test", name: "the chord") { changes.append($0) }
        chord.heard(try event(.keyDown, kVK_ANSI_K, at: 9, chordFlags))
        chord.heard(try event(.flagsChanged, kVK_Option, at: 10, chordFlags))
        XCTAssertEqual(changes, [.began])

        chord.heard(try event(.keyDown, kVK_ANSI_K, at: 9.9, chordFlags))
        chord.heard(try event(.keyDown, kVK_Escape, at: 10.1, chordFlags))
        XCTAssertEqual(changes, [.began], "a key from before the hold, and Esc, which live ink answers first")

        chord.lastFieldKey = { 10.3 }
        chord.heard(try event(.keyDown, kVK_ANSI_K, at: 10.2, chordFlags))
        XCTAssertEqual(changes, [.began], "typed in the comment field")

        chord.heard(try event(.keyDown, kVK_ANSI_K, at: 10.4, chordFlags))
        XCTAssertEqual(changes, [.began, .interrupted])
    }
}
