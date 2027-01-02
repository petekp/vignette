import AppKit
import XCTest

@MainActor
final class LiveInkWaitingTests: LiveInkListeningCase {
    private struct Window {
        var id: CGWindowID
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
        liveInk.chord = ModifierChord([.control, .option], tag: "test", name: "the chord") { _ in }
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
        liveInk.showMarks()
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

    func testAChosenCommentUnderAPanelItsWindowCannotRiseOverStaysClosedAndSaysWhy() throws {
        _ = try write("make it blue")
        liveInk.closeField()
        cover("Ruler", level: 3)
        XCTAssertEqual(liveInk.waitingComments.map(\.hidden), ["behind Ruler"])
        liveInk.goTo(a)
        comeForward(page.pid)
        runTheMainQueue(within: 1) { self.liveInk.waiting.coming == nil }
        XCTAssertNil(liveInk.pins.open)
        XCTAssertNotNil(liveInk.waiting.notice)
        XCTAssertEqual(liveInk.waitingPins, [a])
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
        XCTAssertNil(liveInk.pins.open)
        XCTAssertNil(liveInk.waiting.notice, "the person went to another app themselves")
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

    private var ownArea: CGRect? { liveInk.boxPin(a)?.pin.area }

    private var drawnArea: CGRect? { if case .area(let area, _) = liveInk.boxPlace(a) { area } else { nil } }

    private func openPastTheEdge(pictured: Bool = false) throws {
        _ = try write("make it blue")
        liveInk.closeField()
        if pictured { try picture(page) }
        page.frame.size.width = 100
        look()
        XCTAssertEqual(liveInk.waitingComments.map(\.hidden), ["past the window's edge"])
        runTheMainQueueBlocksDue(within: 0.05)
        liveInk.goTo(a)
        comeForward(page.pid)
        waitForField(on: a)
    }

    private func picture(_ window: Window) throws {
        let size = window.frame.size, mark = try XCTUnwrap(liveInk.windows.drawnMark(a))
        let context = try XCTUnwrap(CGContext(data: nil, width: Int(size.width), height: Int(size.height), bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let packet = LivePacket(frame: window.frame, windowID: window.id, app: window.app, title: nil, location: nil, page: nil, lines: [], picture: Data(),
                                detail: nil, luminance: nil, capture: try XCTUnwrap(context.makeImage()), windows: [], alone: [],
                                subject: .window(window.id), shownRegions: nil)
        let of = LiveCapturedInk(ink: [mark], new: [a], windows: [window.id: window.frame], showsMenu: false)
        liveInk.prepared = LiveInk.Prepared(of: of, plan: .window(window.id), packet: Task { packet }, done: packet)
    }

    private func isShown() throws -> Bool { try XCTUnwrap(liveInk.windows.windows[page.id]).overlay.marks.isShown(a) }

    private func closePage() {
        page.id = .max - 9
        look()
        XCTAssertNil(liveInk.windows.placed(a))
    }

    private func expectTheFieldAtTheMarker() throws {
        runTheMainQueue(within: 2) { self.liveInk.boxes.lastTick == nil }
        let marks = try XCTUnwrap(liveInk.windows.windows[page.id]?.overlay.marks)
        let hungFrom = try XCTUnwrap(marks.note?.place.at).offsetBy(dx: marks.noteShift.dx, dy: marks.noteShift.dy)
        let marker = try XCTUnwrap(liveInk.windows.drawnMark(a)?.livePin?.square(UITweaks().markStyle.pin)).offsetBy(dx: -page.frame.minX, dy: -page.frame.minY)
        XCTAssertEqual(hungFrom.midX, marker.midX, accuracy: 1)
        XCTAssertEqual(hungFrom.midY, marker.midY, accuracy: 1)
    }

    func testAChosenCommentPastTheEdgeOfItsWindowIsShownAtTheEdgeOnlyWhileItsFieldIsOpen() throws {
        try openPastTheEdge()
        let own = CGRect(x: 60, y: 60, width: 120, height: 80), steps = liveInk.undo.history.count
        XCTAssertEqual(drawnArea, CGRect(x: 0, y: 60, width: 100, height: 80))
        XCTAssertEqual(ownArea, own)
        XCTAssertEqual(liveInk.prepared?.of.ink.compactMap(\.livePin?.area), [own.offsetBy(dx: page.frame.minX, dy: page.frame.minY)])
        XCTAssertEqual(liveInk.waitingPins, [])
        try expectTheFieldAtTheMarker()

        liveInk.closeField()
        runTheMainQueue(within: 1) { self.drawnArea == own }
        XCTAssertEqual(ownArea, own)
        XCTAssertEqual(liveInk.waitingPins, [a])
        XCTAssertEqual(liveInk.undo.history.count, steps)
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "make it blue")
    }

    func testACommentShownAtTheEdgeGoesToItsOwnPlaceOnceItsWindowGrowsOverIt() throws {
        try openPastTheEdge()
        page.frame.size.width = 400
        look()
        runTheMainQueue(within: 1) { self.drawnArea == self.ownArea }
        XCTAssertEqual(ownArea, CGRect(x: 60, y: 60, width: 120, height: 80))
        XCTAssertEqual(liveInk.pins.open, a)
        try expectTheFieldAtTheMarker()
        page.frame.size.width = 100
        look()
        XCTAssertTrue(try isShown(), "a marker that is hidden takes the keys from its field")
        runTheMainQueue(within: 1) { self.drawnArea?.minX == 0 }
        XCTAssertEqual(liveInk.waitingPins, [])
        liveInk.closeField()
        runTheMainQueue(within: 1) { self.liveInk.waitingPins == [self.a] }
        XCTAssertFalse(try isShown())
    }

    func testUndoBringsBackACommentDeletedAtTheEdgeUnsentOutOfSightAndCounted() throws {
        for isEmptied in [true, false] {
            page.frame.size.width = 400
            try openPastTheEdge()
            if isEmptied { try deleteAll(in: XCTUnwrap(liveInk.note)) }
            runTheMainQueueBlocksDue(within: 0.05)
            if isEmptied { liveInk.closeField() } else { liveInk.drop(liveInk.pins.unsent) }
            runTheMainQueueBlocksDue(within: 0.05)
            XCTAssertEqual(liveInk.pins.unsent.map(\.words), [])
            counts = []
            liveInk.undoLastChange()
            runTheMainQueue(within: 1) { self.counts == [1] }
            XCTAssertEqual(counts, [1])
            XCTAssertEqual(liveInk.waitingComments.map(\.words), ["make it blue"])
            XCTAssertEqual(ownArea, CGRect(x: 60, y: 60, width: 120, height: 80))
            XCTAssertFalse(try isShown())
        }
    }

    func testACommentSentFromPastTheEdgeTakesTheLastPictureThatShowedItsPlace() throws {
        try openPastTheEdge(pictured: true)
        let then = CGRect(origin: page.frame.origin, size: CGSize(width: 400, height: 300))
        page.frame.origin.x += 30
        look()
        runTheMainQueueBlocksDue(within: 0.05)
        XCTAssertEqual(liveInk.waiting.pictures.count, 1)
        _ = liveInk.askAsCommand("make it blue", to: .claude, sendingTo: (inbox, "Blue"))
        let sent = try XCTUnwrap(liveInk.captures.values.first)
        var drawn: LivePacket?
        Task { drawn = try? await sent.packet.value }
        runTheMainQueue(within: 5) { drawn != nil }
        let packet = try XCTUnwrap(drawn)
        XCTAssertEqual(packet.frame, then)
        XCTAssertEqual(sent.of.ink.compactMap(\.livePin?.area), [CGRect(x: 60, y: 60, width: 120, height: 80).offsetBy(dx: then.minX, dy: then.minY)])
        XCTAssertEqual(sent.of.ink.compactMap(\.livePin?.words), ["make it blue"])
        XCTAssertTrue(sent.of.ink.allSatisfy(packet.shows))
        liveInk.letGoOfPictures()
        XCTAssertTrue(liveInk.waiting.pictures.isEmpty)
    }

    func testTheFieldGoesToTheMarkerWhenTheWindowClosesUnderACommentAtItsEdge() throws {
        try openPastTheEdge()
        closePage()
        runTheMainQueueBlocksDue(within: 0.1)
        XCTAssertEqual(liveInk.pins.open, a)
        XCTAssertNil(liveInk.windows.atEdge)
        let marker = try XCTUnwrap(liveInk.boxPin(a)?.pin.square(UITweaks().markStyle.pin)), hungFrom = try XCTUnwrap(liveInk.notePlace?.at)
        XCTAssertEqual(hungFrom.midX, marker.midX, accuracy: 1)
        XCTAssertEqual(hungFrom.midY, marker.midY, accuracy: 1)
    }

    func testACommentUnderTheDockMovesIntoSightAsItsWindowClosesAndKeepsItsPicture() throws {
        _ = try write("make it blue")
        liveInk.closeField()
        let lowest = try XCTUnwrap(StateReport.visibleFrames.max { $0.maxY < $1.maxY })
        page.frame.origin = CGPoint(x: lowest.minX + 20, y: lowest.maxY - 40)
        look()
        try picture(page)
        closePage()
        let marker = try XCTUnwrap(liveInk.boxPin(a)?.pin.square(UITweaks().markStyle.pin))
        XCTAssertTrue(lowest.contains(marker))
        XCTAssertEqual(liveInk.prepared?.of.isLastPicture, true)
    }

    func testACommentDraggedWhileItIsShownAtTheEdgeStaysWhereItWasDropped() throws {
        try openPastTheEdge()
        let own = CGRect(x: 60, y: 60, width: 120, height: 80)
        let grab = CGPoint(x: page.frame.minX + 50, y: page.frame.minY + 100)
        liveInk.boxActed(.pressed(a, .inside, grab, clicks: 1))
        liveInk.drag(to: CGPoint(x: grab.x, y: grab.y + 30))
        liveInk.endDrag(puttingBack: true)
        XCTAssertTrue(try isShown())
        runTheMainQueue(within: 1) { self.drawnArea?.minX == 0 }
        XCTAssertEqual(ownArea, own)

        liveInk.boxActed(.pressed(a, .inside, grab, clicks: 1))
        liveInk.drag(to: CGPoint(x: grab.x, y: grab.y + 30))
        liveInk.boxActed(.released(CGPoint(x: grab.x, y: grab.y + 30)))
        XCTAssertEqual(ownArea, CGRect(x: 0, y: 90, width: 100, height: 80))
        liveInk.closeField()
        runTheMainQueueBlocksDue(within: 0.1)
        XCTAssertEqual(ownArea, CGRect(x: 0, y: 90, width: 100, height: 80))
        XCTAssertEqual(liveInk.waitingPins, [])
        liveInk.undoLastChange()
        XCTAssertEqual(ownArea, CGRect(x: 0, y: 60, width: 100, height: 80), "where it was shown, inside the window as it is now")
    }

    func testACommentPastTheEdgeOfTheScreenIsShownOnThePartOfItThePersonSees() throws {
        _ = try write("make it blue")
        liveInk.closeField()
        let screens = NSScreen.screens.map { (whole: StateReport.flipped($0.frame), free: StateReport.flipped($0.visibleFrame)) }
        let lowest = try XCTUnwrap(screens.max { $0.whole.maxY < $1.whole.maxY })
        page.frame.origin = CGPoint(x: lowest.free.minX + 20, y: lowest.free.maxY - 50)
        look()
        XCTAssertEqual(liveInk.waitingComments.map(\.hidden), ["past the screen's edge"])
        liveInk.goTo(a)
        comeForward(page.pid)
        waitForField(on: a)
        XCTAssertEqual(ownArea, CGRect(x: 60, y: 60, width: 120, height: 80))
        let marker = try XCTUnwrap(liveInk.windows.drawnMark(a)?.livePin?.square(UITweaks().markStyle.pin))
        XCTAssertLessThanOrEqual(marker.maxY, lowest.free.maxY)
        XCTAssertEqual(liveInk.waitingPins, [])
    }

    func testTheRowOfACommentWithoutWordsIsNamedAfterItsWindow() {
        let onAPage = WaitingComment(id: a, words: " \n", place: "Price list", hidden: "behind Notes")
        XCTAssertEqual(onAPage.title, "Price list")
        XCTAssertEqual(onAPage.subtitle, "No words yet, behind Notes")
        XCTAssertEqual(WaitingComment(id: a, words: "", place: nil, hidden: nil).title, "On another Space")
    }
}
