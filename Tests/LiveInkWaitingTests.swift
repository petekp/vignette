import AppKit
import XCTest

@MainActor
final class LiveInkWaitingTests: LiveInkListeningCase {
    private let page = CGWindowID.max - 1, article = CGWindowID.max - 2
    private let pageFrame = CGRect(x: 0, y: 40, width: 400, height: 300), articleFrame = CGRect(x: 450, y: 40, width: 400, height: 300)
    private var counts: [Int] = []

    override func setUp() async throws {
        try await super.setUp()
        try XCTSkipIf(NSScreen.screens.isEmpty)
    }

    override func tearDown() async throws {
        liveInk.setOn(false)
        counts = []
        try await super.tearDown()
    }

    private func write(_ words: String) throws -> LiveNotePopover {
        let note = openNote(on: a)
        liveInk.isInking = false
        liveInk.waiting.onCount = { [weak self] in self.map { $0.counts.append($0.liveInk.waiting.pins.count) } }
        put(a, number: 1, onWindow: page, frame: pageFrame, app: "Safari")
        uncover()
        try type(words, in: note)
        return note
    }

    private func goOnWriting(_ words: String, in note: LiveNotePopover) throws {
        put(b, number: 2, onWindow: article, frame: articleFrame, app: "Preview")
        liveInk.pins.place(b)
        liveInk.openField(on: b)
        try type(words, in: note)
    }

    private func put(_ id: Mark.ID, number: Int, onWindow window: CGWindowID, frame: CGRect, app: String) {
        let style = UITweaks().markStyle
        let pin = LivePin(number: number, at: .area(CGRect(x: 60, y: 60, width: 120, height: 80), tip: .bottomRight),
                          on: CGRect(origin: .zero, size: frame.size), markStyle: style)
        let tracked = LiveWindows.Tracked(id: window, pid: 0, app: app, frame: frame, host: nil)
        tracked.pins = [LiveWindows.Placed(mark: Mark(id: id, pin, markStyle: style))]
        liveInk.windows.windows[window] = tracked
    }

    private func list(_ id: CGWindowID, _ frame: CGRect, app: String) -> [String: Any] {
        [kCGWindowNumber as String: id, kCGWindowOwnerPID as String: pid_t(1), kCGWindowOwnerName as String: app, kCGWindowLayer as String: 0,
         kCGWindowIsOnscreen as String: true, kCGWindowBounds as String: frame.dictionaryRepresentation]
    }

    private func cover() { order([list(8, pageFrame.insetBy(dx: -10, dy: -10), app: "Notes")]) }
    private func uncover() { order([]) }

    private func order(_ front: [[String: Any]]) {
        liveInk.windows.tickList = front + [list(page, pageFrame, app: "Safari"), list(article, articleFrame, app: "Preview")]
        liveInk.windows.lookForCovered()
    }

    func testACommentCountsWhileAnotherWindowCoversIt() throws {
        _ = try write("make it blue")
        liveInk.closeField()
        runTheMainQueueBlocksDue(within: 0.05)
        XCTAssertEqual(counts, [])
        cover()
        runTheMainQueue(within: 2) { self.counts == [1] }
        XCTAssertEqual(liveInk.waitingComments, [WaitingComment(id: a, words: "make it blue", place: "Safari", hidden: "behind Notes")])
        uncover()
        runTheMainQueue(within: 2) { self.counts == [1, 0] }
        XCTAssertEqual(liveInk.waitingComments, [])
    }

    func testAChosenCommentOpensWithItsWordsOnceItCanBeSeenAndTheWordsTypedMeanwhileStay() throws {
        let note = try write("make it blue")
        try goOnWriting("and this", in: note)
        cover()
        liveInk.goTo(a)
        runTheMainQueueBlocksDue(within: 0.2)
        XCTAssertEqual(liveInk.pins.open, b)
        uncover()
        runTheMainQueue(within: 3) { self.liveInk.pins.open == self.a }
        XCTAssertEqual(liveInk.note?.content.field.stringValue, "make it blue")
        XCTAssertEqual(liveInk.pins.unsent.map(\.words), ["make it blue", "and this"])
    }

    func testAChosenCommentStaysClosedOnceThePersonWentElsewhere() throws {
        let note = try write("make it blue")
        try goOnWriting("and this", in: note)
        cover()
        liveInk.goTo(a)
        liveInk.closeField()
        uncover()
        runTheMainQueueBlocksDue(within: 1)
        XCTAssertNil(liveInk.pins.open)
        XCTAssertEqual(liveInk.pins.unsent.map(\.words), ["make it blue", "and this"])
    }

    func testAChosenCommentWaitsForWordsStillComingAndIsNotSentWithThem() throws {
        let note = try write("make it blue")
        try goOnWriting("", in: note)
        try listen()
        try say("and this")
        transcriber?.finalWordsAreLate = true
        liveInk.listening?.finish()
        standIns.forEach { $0.end() }
        cover()
        liveInk.goTo(a)
        runTheMainQueueBlocksDue(within: 0.5)
        XCTAssertNotNil(liveInk.waiting.coming)
        XCTAssertNil(liveInk.waiting.coming?.asked)
        XCTAssertEqual(liveInk.pins.entry(b)?.words, "and this")
        transcriber?.finalWordsAreLate = false
        runTheMainQueue(within: 3) { self.liveInk.waiting.coming?.asked != nil }
        uncover()
        runTheMainQueue(within: 3) { self.liveInk.pins.open == self.a }
        XCTAssertEqual(liveInk.pins.sent.map(\.words), ["and this"])
        XCTAssertEqual(liveInk.pins.unsent.map(\.words), ["make it blue"])
    }

    func testTheMenuSaysWhenACommentIsPastAnEdgeAndItsFieldStaysClosed() throws {
        _ = try write("make it blue")
        liveInk.closeField()
        let aside = CGRect(x: -395, y: 40, width: 400, height: 300)
        liveInk.windows.windows[page]?.frame = aside
        liveInk.windows.tickList = [list(page, aside, app: "Safari")]
        liveInk.windows.lookForCovered()
        XCTAssertEqual(liveInk.waitingComments.map(\.hidden), ["past the screen's edge"])
        liveInk.goTo(a)
        runTheMainQueueBlocksDue(within: 1)
        XCTAssertNil(liveInk.pins.open)
    }

    func testACommentWithoutWordsIsListedByWhatItIsOn() {
        let onAPage = WaitingComment(id: a, words: " \n", place: "Price list", hidden: "behind Notes")
        XCTAssertEqual(onAPage.title, "Price list")
        XCTAssertEqual(onAPage.subtitle, "No words yet, behind Notes")
        XCTAssertEqual(WaitingComment(id: a, words: "", place: nil, hidden: nil).title, "On another Space")
    }
}
