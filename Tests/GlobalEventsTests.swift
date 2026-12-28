import AppKit
import XCTest

@MainActor
final class GlobalEventsTests: XCTestCase {
    private let events = GlobalEvents.shared
    private var watches: [Any] = []

    override func tearDown() async throws {
        watches.forEach(events.remove)
        watches = []
    }

    private func pass(_ kind: NSEvent.EventType) throws {
        events.pass(try XCTUnwrap(NSEvent.mouseEvent(with: kind, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0,
                                                     context: nil, eventNumber: 0, clickCount: 1, pressure: 0)))
    }

    func testAWatchHearsOnlyTheEventsItAskedFor() throws {
        var heard: [NSEvent.EventType] = []
        watches.append(events.add(matching: [.leftMouseDown, .mouseMoved]) { heard.append($0.type) })
        for kind in [NSEvent.EventType.leftMouseDown, .leftMouseUp, .rightMouseDown, .mouseMoved] { try pass(kind) }
        XCTAssertEqual(heard, [.leftMouseDown, .mouseMoved])
    }

    func testARemovedWatchHearsNothingMoreAndTheOthersDo() throws {
        var first = 0, second = 0
        let removed = events.add(matching: .leftMouseDown) { _ in first += 1 }
        watches.append(events.add(matching: .leftMouseDown) { _ in second += 1 })
        events.remove(removed)
        try pass(.leftMouseDown)
        XCTAssertEqual([first, second], [0, 1])
    }

    func testAWatchRemovedByAnEarlierOneDoesNotHearThatEvent() throws {
        var later: Any?, heard = 0
        watches.append(events.add(matching: .leftMouseDown) { [events] _ in
            later.map(events.remove)
            later = nil
        })
        later = events.add(matching: .leftMouseDown) { _ in heard += 1 }
        try pass(.leftMouseDown)
        XCTAssertEqual(heard, 0)
    }
}
