import AppKit
import XCTest

@MainActor
final class LiveInkWaitingTests: LiveInkListeningCase {
    private struct Window {
        let id: CGWindowID
        let pid: pid_t
        let app: String
        var frame: CGRect
        var level = 0
        var isOnScreen = true

        var entry: [String: Any] {
            [kCGWindowNumber as String: id, kCGWindowOwnerPID as String: pid, kCGWindowOwnerName as String: app, kCGWindowLayer as String: level,
             kCGWindowIsOnscreen as String: isOnScreen, kCGWindowBounds as String: frame.dictionaryRepresentation]
        }
    }

    private var page = Window(id: .max - 1, pid: .max - 1, app: "Safari", frame: .zero)
    private var article = Window(id: .max - 2, pid: .max - 2, app: "Preview", frame: .zero)
    private var inFront: [Window] = []
    private var frontApp: pid_t?
    private var mayInk = true
    private var counts: [Int] = []

    override func setUp() async throws {
        try await super.setUp()
        let screen = StateReport.flipped(try XCTUnwrap(NSScreen.main, "a window needs a screen").visibleFrame)
        try XCTSkipIf(screen.width < 900 || screen.height < 500)
        page.frame = CGRect(x: screen.minX + 20, y: screen.minY + 20, width: 400, height: 300)
        article.frame = page.frame.offsetBy(dx: 450, dy: 0)
    }

    override func tearDown() async throws {
        liveInk.setOn(false)
        liveInk.windows.removeAll()
        liveInk.waiting.end()
        liveInk.waiting.notice?.close(after: 0)
        try await super.tearDown()
    }

    private func write(_ words: String) throws -> LiveNotePopover {
        let note = openNote(on: a, mayInk: { [weak self] in self?.mayInk ?? true })
        liveInk.isInking = false
        liveInk.waiting.onCount = { [weak self] in self.map { $0.counts.append($0.liveInk.waiting.pins.count) } }
        liveInk.waiting.frontApp = { [weak self] in self?.frontApp }
        liveInk.windows.reader = WindowReader(onScreen: { [weak self] in self?.listed.filter(\.isOnScreen).map(\.entry) ?? [] },
                                              describe: { [weak self] ids in self?.listed.filter { ids.contains($0.id) }.map(\.entry) ?? [] })
        pin(a, number: 1, to: page)
        try type(words, in: note)
        return note
    }

    private func goOnWriting(_ words: String, in note: LiveNotePopover) throws {
        pin(b, number: 2, to: article)
        liveInk.pins.place(b)
        liveInk.openField(on: b)
        try type(words, in: note)
    }

    private func pin(_ id: Mark.ID, number: Int, to window: Window) {
        let style = UITweaks().markStyle, area = CGRect(x: 60, y: 60, width: 120, height: 80).offsetBy(dx: window.frame.minX, dy: window.frame.minY)
        let pin = LivePin(number: number, at: .area(area, tip: .bottomRight), on: window.frame, markStyle: style)
        liveInk.windows.pin(Mark(id: id, pin, markStyle: style), to: LiveWindows.Target(id: window.id, pid: window.pid, app: window.app, frame: window.frame))
    }

    private var listed: [Window] {
        inFront + [page, article].flatMap { window in
            let overlay = liveInk.windows.windows[window.id].map {
                Window(id: CGWindowID($0.overlay.windowNumber), pid: ProcessInfo.processInfo.processIdentifier, app: "", frame: window.frame, isOnScreen: window.isOnScreen)
            }
            return [overlay, window].compactMap { $0 }
        }
    }

    private func cover(_ app: String = "Notes", pid: pid_t = .max - 3, level: Int = 0) {
        inFront = [Window(id: .max - 3, pid: pid, app: app, frame: page.frame.insetBy(dx: -10, dy: -10), level: level)]
        look()
    }

    private func uncover() {
        inFront = []
        look()
    }

    private func look() {
        liveInk.windows.lastCoverLook = 0
        liveInk.windows.look()
    }

    private func comeForward(_ pid: pid_t) {
        frontApp = pid
        NSWorkspace.shared.notificationCenter.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
        look()
    }

    private func waitForField(on id: Mark.ID) {
        runTheMainQueue(within: 3) { self.liveInk.pins.open == id }
        XCTAssertEqual(liveInk.pins.open, id)
    }

    func testACommentCountsWhileAnotherWindowCoversIt() throws {
        _ = try write("make it blue")
        liveInk.closeField()
        look()
        runTheMainQueueBlocksDue(within: 0.05)
        XCTAssertEqual(counts, [])
        cover()
        runTheMainQueue(within: 2) { self.counts == [1] }
        XCTAssertEqual(liveInk.waitingComments, [WaitingComment(id: a, words: "make it blue", place: "Safari", hidden: "behind Notes")])
        uncover()
        runTheMainQueue(within: 2) { self.counts == [1, 0] }
        XCTAssertEqual(liveInk.waitingComments, [])
    }

    func testACommentCountsWhileItsWindowIsMinimizedHiddenOrOnAnotherSpaceAndOpensOnceItIsBack() throws {
        _ = try write("make it blue")
        liveInk.closeField()
        page.isOnScreen = false
        look()
        runTheMainQueue(within: 2) { self.counts == [1] }
        XCTAssertEqual(liveInk.waitingComments, [WaitingComment(id: a, words: "make it blue", place: "Safari", hidden: nil)])
        liveInk.goTo(a)
        runTheMainQueueBlocksDue(within: 0.3)
        XCTAssertNil(liveInk.pins.open)
        page.isOnScreen = true
        comeForward(page.pid)
        waitForField(on: a)
        runTheMainQueue(within: 2) { self.counts == [1, 0] }
        XCTAssertEqual(liveInk.note?.content.field.stringValue, "make it blue")
    }

    func testAChosenCommentOpensWithItsWordsOnceItCanBeSeenAndTheWordsTypedMeanwhileStay() throws {
        let note = try write("make it blue")
        try goOnWriting("and this", in: note)
        cover()
        liveInk.goTo(a)
        runTheMainQueueBlocksDue(within: 0.2)
        XCTAssertEqual(liveInk.pins.open, b)
        inFront = []
        comeForward(page.pid)
        waitForField(on: a)
        XCTAssertEqual(liveInk.note?.content.field.stringValue, "make it blue")
        XCTAssertEqual(liveInk.pins.unsent.map(\.words), ["make it blue", "and this"])
        XCTAssertNil(liveInk.waiting.notice)
    }

    func testAChosenCommentOpensUnderAPanelTheWindowCannotRiseOver() throws {
        _ = try write("make it blue")
        liveInk.closeField()
        cover("Ruler", level: 3)
        XCTAssertEqual(liveInk.waitingComments.map(\.hidden), ["behind Ruler"])
        liveInk.goTo(a)
        comeForward(page.pid)
        waitForField(on: a)
    }

    func testAChosenCommentStaysClosedOnceThePersonWentElsewhere() throws {
        let note = try write("make it blue")
        try goOnWriting("and this", in: note)
        cover()
        liveInk.goTo(a)
        runTheMainQueueBlocksDue(within: 0.05)
        liveInk.closeField()
        inFront = []
        comeForward(page.pid)
        runTheMainQueueBlocksDue(within: 1)
        XCTAssertNil(liveInk.pins.open)
        XCTAssertEqual(liveInk.pins.unsent.map(\.words), ["make it blue", "and this"])
    }

    func testARowThatCannotOpenItsCommentSaysWhy() throws {
        _ = try write("make it blue")
        liveInk.closeField()
        cover()
        liveInk.goTo(a)
        runTheMainQueue(within: 5) { self.liveInk.waiting.coming == nil }
        XCTAssertNil(liveInk.pins.open)
        XCTAssertNotNil(liveInk.waiting.notice)

        liveInk.waiting.notice = nil
        liveInk.goTo(a)
        runTheMainQueueBlocksDue(within: 0.05)
        comeForward(article.pid)
        runTheMainQueue(within: 1) { self.liveInk.waiting.coming == nil }
        XCTAssertNotNil(liveInk.waiting.notice)
    }

    func testTheWindowStaysWhereItIsWhileTheStackOrTheAnnotatorIsUp() throws {
        _ = try write("make it blue")
        liveInk.closeField()
        cover()
        mayInk = false
        liveInk.goTo(a)
        runTheMainQueueBlocksDue(within: 0.3)
        XCTAssertNotNil(liveInk.waiting.coming)
        XCTAssertNil(liveInk.waiting.coming?.asked)
        runTheMainQueue(within: 2) { self.liveInk.waiting.coming == nil }
        XCTAssertNotNil(liveInk.waiting.notice)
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
        inFront = []
        comeForward(page.pid)
        waitForField(on: a)
        XCTAssertEqual(liveInk.pins.sent.map(\.words), ["and this"])
        XCTAssertEqual(liveInk.pins.unsent.map(\.words), ["make it blue"])
    }

    func testAChosenCommentPastTheEdgeOfItsWindowComesIntoItWithoutAStepOfUndo() throws {
        _ = try write("make it blue")
        liveInk.closeField()
        page.frame.size.width = 100
        look()
        XCTAssertEqual(liveInk.waitingComments.map(\.hidden), ["past the window's edge"])
        runTheMainQueueBlocksDue(within: 0.05)
        let before = try XCTUnwrap(liveInk.boxPin(a)?.pin.area), steps = liveInk.undo.history.count
        XCTAssertEqual(steps, 1)
        liveInk.goTo(a)
        comeForward(page.pid)
        waitForField(on: a)
        runTheMainQueueBlocksDue(within: 0.05)
        XCTAssertEqual(liveInk.boxPin(a)?.pin.area, CGRect(x: 0, y: before.minY, width: 100, height: before.height))
        XCTAssertEqual(liveInk.waitingPins, [])
        XCTAssertEqual(liveInk.undo.history.count, steps)
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "make it blue")
    }

    func testAChosenCommentPastTheEdgeOfTheScreenComesOntoIt() throws {
        _ = try write("make it blue")
        liveInk.closeField()
        let left = try XCTUnwrap(StateReport.screenFrames.map(\.minX).min())
        page.frame.origin.x = left - 300
        look()
        XCTAssertEqual(liveInk.waitingComments.map(\.hidden), ["past the screen's edge"])
        liveInk.goTo(a)
        comeForward(page.pid)
        waitForField(on: a)
        XCTAssertEqual(liveInk.boxPin(a)?.pin.area?.minX, 300)
        XCTAssertEqual(liveInk.waitingPins, [])
    }

    func testTheRowOfACommentWithoutWordsIsNamedAfterItsWindow() {
        let onAPage = WaitingComment(id: a, words: " \n", place: "Price list", hidden: "behind Notes")
        XCTAssertEqual(onAPage.title, "Price list")
        XCTAssertEqual(onAPage.subtitle, "No words yet, behind Notes")
        XCTAssertEqual(WaitingComment(id: a, words: "", place: nil, hidden: nil).title, "On another Space")
    }
}
