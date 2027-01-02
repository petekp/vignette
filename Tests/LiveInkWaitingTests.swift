import AppKit
import XCTest

@MainActor
final class LiveInkWaitingTests: LiveInkWaitingCase {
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

    func testTheFieldGoesToTheChosenCommentOnceTheAppInFrontHasTakenItsKeys() throws {
        let note = try write("make it blue")
        try goOnWriting("and this", in: note)
        try XCTSkipUnless(note.hasKeys, "macOS gave the field no keys")
        cover()
        liveInk.goTo(a)
        inFront = []
        comeForward(page.pid)
        runTheMainQueueBlocksDue(within: 0.3)
        XCTAssertEqual(liveInk.pins.open, b)
        try XCTUnwrap(note.content.window).resignKey()
        XCTAssertFalse(note.hasKeys)
        runTheMainQueueBlocksDue(within: 0.1)
        XCTAssertEqual(liveInk.pins.open, a)
        XCTAssertEqual(liveInk.note?.content.field.stringValue, "make it blue")
    }

    func testTheAppThatCameForwardIsTheOneMacOSNamesWhileItStillAnswersWithTheOneBefore() {
        let waiting = WaitingComments(), app = NSRunningApplication.current
        waiting.activations = NotificationCenter()
        waiting.frontApp = { .max }
        waiting.come(a)
        waiting.activations.post(name: NSWorkspace.didActivateApplicationNotification, object: nil, userInfo: [NSWorkspace.applicationUserInfoKey: app])
        runTheMainQueue()
        XCTAssertEqual(waiting.front, app.processIdentifier)
        waiting.end()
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

    func testAChosenCommentClosesTheAnnotatorAsAPressOutsideDoesAndItsWordsAreKept() throws {
        _ = try write("make it blue")
        liveInk.closeField()
        cover()
        let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vignette-chosen-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: folder) }
        let key = ScreenshotKey(asGiven: folder.appendingPathComponent("Screenshot.png"))
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 400, pixelsHigh: 200, bitsPerSample: 8, samplesPerPixel: 4,
                                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: key.url)
        let annotator = AnnotationController(), room = try XCTUnwrap(NSScreen.main).visibleFrame
        var stored: [String] = [], closed: [String] = []
        annotator.onDrawing = { _, words, _, _ in stored.append(words) }
        annotator.onMessage = { words, _, _ in stored.append(words) }
        annotator.onClosed = { [weak self] ending, via in
            closed.append("\(ending) \(via.rawValue)")
            annotator.hide()
            self?.mayInk = true
        }
        defer {
            annotator.abandon()
            annotator.window?.orderOut(nil)
        }
        mayInk = false
        annotator.prepare(Screenshot(key: key), opening: Opening(id: 1, key: key),
                          in: NSRect(x: room.midX - 200, y: room.midY - 100, width: 400, height: 200), room: room)
        annotator.toolbar.model.begin(replyTo: AgentDestination(id: "s", name: "Ledger", address: .claudeSession("session-1")), carryingTarget: false)
        annotator.show(watchesClickOutside: true)
        annotator.toolbar.model.message = "the box scrolls"

        liveInk.goTo(a)
        runTheMainQueue(within: 2) { self.liveInk.waiting.coming?.asked != nil }
        XCTAssertEqual(closed, ["clickedAway click-outside"])
        XCTAssertEqual(stored.last, "the box scrolls")
        inFront = []
        comeForward(page.pid)
        waitForField(on: a)
        XCTAssertNil(liveInk.waiting.notice)

        liveInk.closeField()
        mayInk = false
        liveInk.goTo(a)
        runTheMainQueueBlocksDue(within: 0.2)
        XCTAssertEqual(closed.count, 1)
        XCTAssertEqual(stored.last, "the box scrolls")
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

    private func openPastTheEdge() throws {
        _ = try write("make it blue")
        liveInk.closeField()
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
        XCTAssertNotNil(liveInk.waiting.notice, "the picture leaves its place out")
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
        enum Deletion: CaseIterable { case emptied, dropped, trashed }
        for deletion in Deletion.allCases {
            page.frame.size.width = 400
            try openPastTheEdge()
            let note = try XCTUnwrap(liveInk.note)
            liveInk.followTrash(of: note)
            if deletion == .emptied { try deleteAll(in: note) }
            runTheMainQueueBlocksDue(within: 0.05)
            switch deletion {
            case .emptied: liveInk.closeField()
            case .dropped: liveInk.drop(liveInk.pins.unsent)
            case .trashed: note.content.trash.performClick(nil)
            }
            runTheMainQueueBlocksDue(within: 0.05)
            XCTAssertEqual(liveInk.pins.unsent.map(\.words), [], "\(deletion)")
            XCTAssertNil(liveInk.windows.atEdge)
            counts = []
            liveInk.undoLastChange()
            runTheMainQueue(within: 1) { self.counts == [1] }
            XCTAssertEqual(counts, [1])
            XCTAssertEqual(liveInk.waitingComments.map(\.words), ["make it blue"])
            XCTAssertEqual(ownArea, CGRect(x: 60, y: 60, width: 120, height: 80))
            XCTAssertFalse(try isShown())
        }
    }

    func testStoppingTheAnswerToACommentSentFromTheEdgeShowsItThereAgainWithItsField() throws {
        try openPastTheEdge()
        _ = liveInk.askAsCommand("make it blue", to: .claude, sendingTo: (inbox, "Blue"))
        liveInk.followEdge()
        XCTAssertNil(liveInk.windows.atEdge)
        liveInk.closeNote()
        liveInk.stop(try XCTUnwrap(liveInk.newestToStop()))
        XCTAssertEqual(liveInk.pins.open, a)
        XCTAssertEqual(liveInk.windows.atEdge, a)
        XCTAssertTrue(try isShown())
        XCTAssertEqual(ownArea, CGRect(x: 60, y: 60, width: 120, height: 80))
        runTheMainQueue(within: 1) { self.drawnArea?.minX == 0 }
        try expectTheFieldAtTheMarker()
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
