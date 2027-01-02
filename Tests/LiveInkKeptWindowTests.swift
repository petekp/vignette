import AppKit
import XCTest

@MainActor
final class LiveInkKeptWindowTests: LiveInkWaitingCase {
    private func chooseWithTheWindowOffTheScreen(onASpace: Bool?, named: Bool?, besideAnother: Bool = false) throws {
        _ = try write("make it blue")
        if besideAnother {
            pin(b, number: 2, to: page)
            liveInk.pins.place(b)
            liveInk.pins.write("and this", on: b)
        }
        liveInk.closeField()
        liveInk.windows.reader.isOnASpace = { _ in onASpace }
        liveInk.windows.reader.isNamedByItsApp = { _, _ in named }
        page.isOnScreen = false
        look()
        XCTAssertEqual(liveInk.waitingPins, besideAnother ? [a, b] : [a])
        runTheMainQueueBlocksDue(within: 0.05)
        liveInk.goTo(a)
        comeForward(page.pid)
    }

    func testTheChosenCommentOfAWindowItsAppClosedAndKeepsOpensWhereItStoodAndStaysThere() throws {
        try chooseWithTheWindowOffTheScreen(onASpace: false, named: false, besideAnother: true)
        let stood = CGRect(x: page.frame.minX + 60, y: page.frame.minY + 60, width: 120, height: 80)
        runTheMainQueueBlocksDue(within: 2.5)
        XCTAssertEqual(liveInk.windows.window(of: a), page.id)
        runTheMainQueue(within: 3) { self.liveInk.waiting.coming == nil }
        XCTAssertEqual(liveInk.pins.open, a)
        XCTAssertEqual(liveInk.note?.content.field.stringValue, "make it blue")
        XCTAssertNil(liveInk.waiting.notice)
        XCTAssertEqual(liveInk.screenMarks.first { $0.id == a }?.livePin?.area, stood)
        XCTAssertEqual(liveInk.windows.window(of: b), page.id)
        XCTAssertEqual(liveInk.waitingPins, [b])

        page.isOnScreen = true
        look()
        XCTAssertNil(liveInk.windows.window(of: a))
        runTheMainQueueBlocksDue(within: 0.05)
        liveInk.drop(liveInk.pins.unsent.filter { $0.id == a })
        XCTAssertNil(liveInk.pins.entry(a))
        runTheMainQueueBlocksDue(within: 0.05)
        liveInk.undoLastChange()
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "make it blue")
        XCTAssertEqual(liveInk.screenMarks.first { $0.id == a }?.livePin?.area, stood)
    }

    func testTheChosenCommentStaysOnAWindowThatIsInTheDockOrOnAnotherSpaceOrCannotBeToldApart() throws {
        for (onASpace, named) in [(false, true), (true, false), (false, nil), (nil, false)] as [(Bool?, Bool?)] {
            page.isOnScreen = true
            try chooseWithTheWindowOffTheScreen(onASpace: onASpace, named: named)
            runTheMainQueue(within: 5) { self.liveInk.waiting.coming == nil }
            XCTAssertNil(liveInk.pins.open)
            XCTAssertNotNil(liveInk.waiting.notice)
            XCTAssertEqual(liveInk.windows.window(of: a), page.id)
            XCTAssertEqual(liveInk.waitingPins, [a])
            liveInk.waiting.notice = nil
            liveInk.drop(liveInk.pins.unsent)
        }
    }

    func testAWindowThatComesAfterTwoAndAHalfSecondsKeepsItsComment() throws {
        try chooseWithTheWindowOffTheScreen(onASpace: false, named: false)
        runTheMainQueueBlocksDue(within: 2.5)
        page.isOnScreen = true
        look()
        waitForField(on: a)
        runTheMainQueueBlocksDue(within: 0.6)
        XCTAssertEqual(liveInk.windows.window(of: a), page.id)
        XCTAssertNil(liveInk.waiting.notice)
    }
}
