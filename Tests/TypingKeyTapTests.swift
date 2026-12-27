import AppKit
import XCTest

@MainActor
final class TypingKeyTapTests: XCTestCase {
    private let otherApp: pid_t = 1
    private var now: TimeInterval { ProcessInfo.processInfo.systemUptime }

    private func openLink() throws -> TypingKeyTap.Link {
        let link = TypingKeyTap.Link()
        link.open(try XCTUnwrap(CFMachPortCreate(nil, nil, nil, nil)))
        return link
    }

    private func event(_ code: CGKeyCode, for pid: pid_t, isDown: Bool = true) throws -> CGEvent {
        let event = try XCTUnwrap(CGEvent(keyboardEventSource: nil, virtualKey: code, keyDown: isDown))
        event.setIntegerValueField(.eventTargetUnixProcessID, value: Int64(pid))
        return event
    }

    private func passes(_ link: TypingKeyTap.Link, _ code: CGKeyCode, for pid: pid_t, isDown: Bool = true) throws -> Bool {
        link.pass(try event(code, for: pid, isDown: isDown), isDown: isDown) != nil
    }

    private func heldKeys(of link: TypingKeyTap.Link) -> [String] {
        var keys: [String] = []
        while let key = link.nextKey() { keys.append("\(key.event.getIntegerValueField(.keyboardEventKeycode)) \(key.isDown ? "down" : "up")") }
        return keys
    }

    func testKeysBoundForAnotherAppWaitInOrderWithTheKeysTypedAfterThem() throws {
        let link = try openLink()
        link.hold(until: now + 5)
        XCTAssertTrue(try passes(link, 4, for: getpid()))
        XCTAssertFalse(try passes(link, 5, for: otherApp))
        XCTAssertTrue(try passes(link, 4, for: otherApp, isDown: false), "its press reached the field")
        XCTAssertFalse(try passes(link, 5, for: otherApp, isDown: false))
        XCTAssertFalse(try passes(link, 6, for: getpid()), "it goes behind the keys that wait")
        XCTAssertEqual(heldKeys(of: link), ["5 down", "5 up", "6 down"])
        XCTAssertTrue(try passes(link, 7, for: getpid()))
    }

    func testNoKeyWaitsUnlessTheFieldMayKeepThem() throws {
        let link = try openLink()
        XCTAssertTrue(try passes(link, 5, for: otherApp))
        link.hold(until: now - 1)
        XCTAssertTrue(try passes(link, 5, for: otherApp))
        link.hold(until: now + 5)
        link.flagsChanged(.shift)
        XCTAssertFalse(try passes(link, 6, for: otherApp))
        XCTAssertEqual(heldKeys(of: link), ["6 down"])
        link.flagsChanged(.command)
        XCTAssertTrue(try passes(link, 7, for: otherApp), "Command may be the start of a switch")
        link.hold(until: now + 5)
        XCTAssertTrue(try passes(link, 7, for: 0), "macOS names no process")
    }

    func testAKeyHeldDownAsTheAppComesForwardRepeatsForTheField() throws {
        let link = try openLink()
        link.hold(until: now + 5)
        let held = try event(5, for: otherApp)
        held.setIntegerValueField(.keyboardEventAutorepeat, value: 1)
        XCTAssertNil(link.pass(held, isDown: true))
        XCTAssertEqual(heldKeys(of: link), ["5 down"])
    }
}
