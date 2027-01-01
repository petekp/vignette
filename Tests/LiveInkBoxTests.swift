import AppKit
import XCTest

@MainActor
final class LiveInkBoxTests: LiveInkListeningCase {
    private let area = CGRect(x: 60, y: 60, width: 120, height: 80)
    private let page = CGWindowID.max - 1

    override func tearDown() async throws {
        liveInk.setOn(false)
        try await super.tearDown()
    }

    private func write(_ words: String, onWindow window: CGWindowID = 7) throws -> LiveNotePopover {
        let note = openNote(on: a)
        liveInk.isInking = false
        liveInk.chord = ModifierChord([.control, .option], tag: "test", name: "the chord") { _ in }
        putInSight([a], onWindow: window)
        let style = UITweaks().markStyle
        let pin = LivePin(number: 1, at: .area(area, tip: .bottomRight), on: CGRect(x: 0, y: 0, width: 400, height: 300), markStyle: style)
        liveInk.windows.windows[window]?.pins = [LiveWindows.Placed(mark: Mark(id: a, pin, markStyle: style))]
        liveInk.windows.drafts = nil
        try type(words, in: note)
        liveInk.recordChanges()
        return note
    }

    private func press(_ part: LiveBox.Part = .inside) { liveInk.boxActed(.pressed(a, part, CGPoint(x: 100, y: 100), clicks: 1)) }

    private var frame: CGRect? { liveInk.windows.placed(a)?.mark.livePin?.area }
    private var words: [String] { liveInk.pins.unsent.map(\.words) }

    func testADragMovesTheBoxKeepsItsWordsAndIsOneStepOfUndo() throws {
        _ = try write("make it blue")
        press()
        liveInk.drag(to: CGPoint(x: 101, y: 101))
        XCTAssertEqual(frame, area, "a click that shook")
        for step in 1...4 { liveInk.drag(to: CGPoint(x: 100 + step * 10, y: 100 + step * 5)) }
        liveInk.boxActed(.released(CGPoint(x: 150, y: 120)))
        XCTAssertEqual(frame, area.offsetBy(dx: 50, dy: 20))
        XCTAssertEqual(liveInk.boxes.selected, a)
        liveInk.recordChanges()
        XCTAssertEqual(words, ["make it blue"])

        liveInk.undoLastChange()
        XCTAssertEqual(frame, area)
        XCTAssertEqual(words, ["make it blue"])
        liveInk.undoLastChange()
        XCTAssertEqual(words, [])
    }

    func testWordsTypedAfterAMoveAreAStepOfTheirOwn() throws {
        let note = try write("make it blue")
        press()
        liveInk.drag(to: CGPoint(x: 130, y: 100))
        liveInk.boxActed(.released(CGPoint(x: 130, y: 100)))
        try type(" and red", in: note)
        liveInk.recordChanges()
        liveInk.closeField()
        liveInk.recordChanges()
        XCTAssertEqual(words, ["make it blue and red"])
        liveInk.undoLastChange()
        XCTAssertEqual(words, ["make it blue"])
        XCTAssertEqual(frame, area.offsetBy(dx: 30, dy: 0))
        liveInk.undoLastChange()
        XCTAssertEqual(words, ["make it blue"])
        XCTAssertEqual(frame, area)
    }

    func testAResizePutBackLeavesNoStep() throws {
        _ = try write("make it blue")
        press(.side(.left))
        liveInk.drag(to: CGPoint(x: 70, y: 100))
        XCTAssertEqual(frame, CGRect(x: 30, y: 60, width: 150, height: 80))
        liveInk.endDrag(puttingBack: true)
        XCTAssertEqual(frame, area)
        liveInk.recordChanges()
        XCTAssertFalse(liveInk.undo.history.endsInMove(inSight: { _, _ in true }))
    }

    private func flick() {
        press()
        liveInk.boxActed(.released(CGPoint(x: 150, y: 120)))
        XCTAssertEqual(frame, area.offsetBy(dx: 50, dy: 20), "a flick with no step between")
    }

    private func showPage(at origin: CGPoint = .zero, under others: [[String: Any]] = []) {
        let frame = CGRect(origin: origin, size: CGSize(width: 400, height: 300))
        liveInk.windows.windows[page]?.frame = frame
        let overlay = liveInk.windows.windows[page].map { list(CGWindowID($0.overlay.windowNumber), frame) }
        liveInk.windows.tickList = others + [overlay, list(page, frame)].compactMap { $0 }
    }

    private func closePage() {
        liveInk.windows.tickList = []
        liveInk.windows.look()
        XCTAssertNil(liveInk.windows.windows[page])
    }

    func testABoxWhoseSendIsTakenBackOnceItsWindowClosedStaysWhereItIs() throws {
        _ = try write("make it blue", onWindow: page)
        flick()
        showPage(at: CGPoint(x: 200, y: 100))
        liveInk.pressReturn(command: false)
        let sent = liveInk.sentPins([a])
        XCTAssertEqual(sent.map(\.window), [page])
        closePage()
        try XCTSkipIf(NSScreen.screens.isEmpty)
        XCTAssertEqual(liveInk.putBack(sent, held: false).count, 1)
        XCTAssertEqual(words, ["make it blue"])
        XCTAssertEqual(liveInk.boxPin(a)?.pin.area, area.offsetBy(dx: 250, dy: 120))
        press()
        liveInk.drag(to: CGPoint(x: 150, y: 150))
        liveInk.boxActed(.released(CGPoint(x: 150, y: 150)))
        XCTAssertEqual(liveInk.boxPin(a)?.pin.area, area.offsetBy(dx: 250, dy: 120))
    }

    func testACommentHiddenWithItsWindowHangsFromItsMovedBoxOnceTheWindowCloses() throws {
        try XCTSkipIf(NSScreen.screens.isEmpty)
        let note = try write("make it blue", onWindow: page)
        flick()
        showPage(at: CGPoint(x: 200, y: 100))
        XCTAssertNil(note.shownPlace)
        closePage()
        let marker = try XCTUnwrap(liveInk.boxPin(a)?.pin.square(UITweaks().markStyle.pin))
        let place = try XCTUnwrap(liveInk.notePlace)
        XCTAssertEqual(place.anchor, a)
        XCTAssertTrue(place.at.intersects(marker), "hangs from \(place.at), and the marker is at \(marker)")
    }

    func testABoxDeletedBeforeItsWindowClosedComesBackWhereItWasAndStaysThere() throws {
        let note = try write("make it blue", onWindow: page)
        flick()
        showPage(at: CGPoint(x: 200, y: 100))
        liveInk.recordChanges()
        try deleteAll(in: note)
        liveInk.pressReturn(command: false)
        liveInk.recordChanges()
        XCTAssertEqual(words, [])
        closePage()
        try XCTSkipIf(NSScreen.screens.isEmpty)
        liveInk.undoLastChange()
        XCTAssertEqual(words, ["make it blue"])
        XCTAssertEqual(liveInk.boxPin(a)?.pin.area, area.offsetBy(dx: 250, dy: 120))
        liveInk.undoLastChange()
        XCTAssertEqual(words, [], "the move is passed over, and the words typed before it go")
    }

    func testAMoveThatAnUndoTakesBackStaysInsideASmallerWindow() {
        let room = CGRect(x: 0, y: 0, width: 150, height: 90)
        XCTAssertEqual(LiveBoxDrag.fitted(.area(area, tip: .bottomRight), in: room), .area(CGRect(x: 30, y: 10, width: 120, height: 80), tip: .bottomRight))
        XCTAssertEqual(LiveBoxDrag.fitted(.point(CGPoint(x: 200, y: 20)), in: room), .point(CGPoint(x: 149, y: 20)))
    }

    private func draw(_ marks: [Mark], on capture: CGImage) throws -> Data {
        let style = UITweaks(), frame = CGRect(x: 0, y: 0, width: 400, height: 300)
        let drawn = try XCTUnwrap(LivePacket.draw(marks, on: capture, frame: frame, style: style.textStyle, markStyle: style.markStyle))
        return try XCTUnwrap(LivePacket.png(drawn, scale: 1))
    }

    private func packet(of window: CGWindowID, showing mark: Mark, goesAlone: Bool) throws -> LivePacket {
        let context = try XCTUnwrap(CGContext(data: nil, width: 400, height: 300, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(.white)
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 300))
        let blank = try XCTUnwrap(context.makeImage()), frame = CGRect(x: 0, y: 0, width: 400, height: 300), picture = try draw([mark], on: blank)
        let alone = LivePacket.Alone(window: window, app: nil, title: nil, picture: picture, ink: [a], covered: [a], outside: [], capture: blank,
                                     frame: frame, drawn: [a])
        return LivePacket(frame: frame, windowID: window, app: nil, title: nil, location: nil, page: nil, lines: [], picture: picture, detail: nil,
                          luminance: nil, capture: blank, windows: [], alone: goesAlone ? [alone] : [], subject: .window(window), shownRegions: nil)
    }

    private func pictureTheBox(onWindow window: CGWindowID, goesAlone: Bool) async throws {
        let mark = try XCTUnwrap(liveInk.windows.placed(a)?.mark), packet = try packet(of: window, showing: mark, goesAlone: goesAlone)
        let pictured = LiveCapturedInk(ink: [mark], new: [a], windows: [window: CGRect(x: 0, y: 0, width: 400, height: 300)], showsMenu: false)
        liveInk.prepared = LiveInk.Prepared(of: pictured, plan: liveInk.picturePlan(for: liveInk.newInk), packet: Task { packet }, glance: nil)
        while liveInk.prepared?.done.packet == nil { try await Task.sleep(nanoseconds: 1_000_000) }
    }

    private func move() {
        press()
        liveInk.drag(to: CGPoint(x: 150, y: 120))
        liveInk.boxActed(.released(CGPoint(x: 150, y: 120)))
        liveInk.closeField()
    }

    private func isInked(_ png: Data, near point: CGPoint) throws -> Bool {
        let image = try XCTUnwrap(NSBitmapImageRep(data: png))
        return try (-2...2).contains { offset in
            let color = try XCTUnwrap(image.colorAt(x: Int(point.x) + offset, y: Int(point.y))?.usingColorSpace(.sRGB))
            return min(color.redComponent, color.greenComponent, color.blueComponent) < 0.9
        }
    }

    private func assertThePicturesSentShowTheNewPlace(count: Int, file: StaticString = #filePath, line: UInt = #line) async throws {
        XCTAssertEqual(words, ["make it blue"], file: file, line: line)
        let packet = try await XCTUnwrap(liveInk.prepared, file: file, line: line).packet.value
        let pictures = [packet.picture] + packet.alone.map(\.picture)
        XCTAssertEqual(pictures.count, count, file: file, line: line)
        for (index, picture) in pictures.enumerated() {
            XCTAssertFalse(try isInked(picture, near: CGPoint(x: area.minX, y: area.midY)), "the old place, picture \(index)", file: file, line: line)
            XCTAssertTrue(try isInked(picture, near: CGPoint(x: area.maxX + 50, y: area.midY + 20)), "the new place, picture \(index)", file: file, line: line)
        }
    }

    private func list(_ id: CGWindowID, _ frame: CGRect) -> [String: Any] {
        [kCGWindowNumber as String: id, kCGWindowOwnerPID as String: pid_t(1), kCGWindowLayer as String: 0,
         kCGWindowIsOnscreen as String: true, kCGWindowBounds as String: frame.dictionaryRepresentation]
    }

    func testABoxMovedAndThenCoveredKeepsItsOwnPicturesWhenItsWindowCloses() async throws {
        _ = try write("make it blue", onWindow: page)
        try await pictureTheBox(onWindow: page, goesAlone: true)
        move()
        let draft = a
        liveInk.windows.lookForCovered()
        liveInk.windows.drafts = { [draft] }
        showPage(under: [list(8, CGRect(x: 0, y: 0, width: 600, height: 500))])
        liveInk.settleBoxes()
        XCTAssertEqual(liveInk.waitingPins, [a])
        liveInk.windows.tickList = []
        liveInk.windows.look()
        XCTAssertNil(liveInk.room(for: a))
        try await assertThePicturesSentShowTheNewPlace(count: 2)
    }

    func testABoxMovedAndThenOffTheScreenKeepsItsOwnPictureWhenItsWindowCloses() async throws {
        let window = NSWindow(contentRect: CGRect(x: 0, y: 0, width: 400, height: 300), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        let id = CGWindowID(window.windowNumber)
        _ = try write("make it blue", onWindow: id)
        try await pictureTheBox(onWindow: id, goesAlone: false)
        move()
        liveInk.settleBoxes()
        XCTAssertEqual(liveInk.waitingPins, [a])
        let marks = try XCTUnwrap(liveInk.windows.placed(a)).window.pins.map(\.mark)
        liveInk.windows.windows[id] = nil
        liveInk.windowClosed(on: marks)
        try await assertThePicturesSentShowTheNewPlace(count: 1)
        window.close()
    }

    func testABoxMovedOnAWindowThatCannotBePicturedAgainIsDrawnInItsOldPictures() async throws {
        _ = try write("make it blue", onWindow: page)
        try await pictureTheBox(onWindow: page, goesAlone: true)
        move()
        showPage()
        liveInk.settleBoxes()
        XCTAssertEqual(liveInk.waitingPins, [])
        try await assertThePicturesSentShowTheNewPlace(count: 2)
    }

    func testAPictureStillBeingReadStopsWhenTheBoxMovesAgain() async throws {
        _ = try write("make it blue", onWindow: page)
        try await pictureTheBox(onWindow: page, goesAlone: false)
        let reading = Task<LivePacket, Error> {
            try await Task.sleep(nanoseconds: 60_000_000_000)
            throw CancellationError()
        }
        let before = try XCTUnwrap(liveInk.prepared)
        liveInk.prepared = LiveInk.Prepared(of: before.of, plan: before.plan, packet: reading, done: before.done.packet)
        move()
        showPage()
        liveInk.settleBoxes()
        XCTAssertTrue(reading.isCancelled)
    }

    private func dragAsTheWordsOfAReturnCome(others: [Mark.ID] = []) throws {
        _ = openNote(on: a)
        liveInk.isInking = false
        others.forEach { liveInk.pins.place($0) }
        liveInk.pins.open(a)
        putInSight([a] + others, onWindow: page)
        let style = UITweaks().markStyle
        let pin = LivePin(number: 1, at: .area(area, tip: .bottomRight), on: CGRect(x: 0, y: 0, width: 400, height: 300), markStyle: style)
        liveInk.windows.windows[page]?.pins[0] = LiveWindows.Placed(mark: Mark(id: a, pin, markStyle: style))
        liveInk.windows.drafts = nil
        liveInk.chord = ModifierChord([.control, .option], tag: "test", name: "the chord") { _ in }
        try listen()
        try say("wider", heard: false)
        transcriber?.finalWordsAreLate = true
        liveInk.pressReturn(command: false)
        standIns.forEach { $0.end() }
        runTheMainQueueBlocksDue(within: 0.5)
        press()
        liveInk.drag(to: CGPoint(x: 150, y: 120))
        InkClock.shared.onTick(liveInk.boxes, nil)
        transcriber?.finalWordsAreLate = false
        runTheMainQueue(within: 1) { !self.liveInk.isListening }
        XCTAssertEqual(liveInk.boxes.drag?.isMoving, true)
        showPage()
        XCTAssertEqual(liveInk.pins.sent.map(\.words), [])
        XCTAssertEqual(words.first, "wider")
    }

    func testAReturnThatWaitedGoesAsTheHandLetsGo() throws {
        try dragAsTheWordsOfAReturnCome()
        liveInk.boxActed(.released(CGPoint(x: 150, y: 120)))
        XCTAssertEqual(liveInk.pins.sent.map(\.words), ["wider"])
        XCTAssertEqual(frame, area.offsetBy(dx: 50, dy: 20))
    }

    func testEscInADragPutsTheBoxBackAndSendsNothing() throws {
        try dragAsTheWordsOfAReturnCome()
        XCTAssertEqual(LiveEscape.next(liveInk.escapeSnapshot), .cancelDrag)
        liveInk.endDrag(puttingBack: true)
        XCTAssertEqual(frame, area)
        XCTAssertEqual(liveInk.pins.sent.map(\.words), [])
        XCTAssertEqual(words, ["wider"])
    }

    func testAReturnInADragCountsOnceWithTheOneThatWaited() throws {
        try dragAsTheWordsOfAReturnCome(others: [b])
        liveInk.pressReturn(command: false)
        XCTAssertEqual(words, ["wider", ""])
        XCTAssertEqual(liveInk.pins.open, b)
        XCTAssertEqual(liveInk.pins.sent.map(\.words), [])
    }

    func testATapThatMacOSRefusedIsAskedForAgainOnceTheAppIsTrusted() throws {
        _ = try write("make it blue")
        var asked = 0, isTrusted = false
        liveInk.boxes.startTap = { _ in
            asked += 1
            return nil
        }
        liveInk.boxes.isTrusted = { isTrusted }
        liveInk.followBoxes()
        liveInk.followBoxes()
        XCTAssertEqual(asked, 1)
        Thread.sleep(forTimeInterval: LiveBoxHand.tapRetry)
        liveInk.followBoxes()
        XCTAssertEqual(asked, 1, "not trusted yet")
        isTrusted = true
        Thread.sleep(forTimeInterval: LiveBoxHand.tapRetry)
        liveInk.followBoxes()
        XCTAssertEqual(asked, 2)
    }

    func testAPressOpensACommentThatTheLastLookTookForCovered() throws {
        _ = try write("make it blue", onWindow: page)
        liveInk.closeField()
        let draft = a
        liveInk.windows.drafts = { [draft] }
        showPage(under: [list(8, CGRect(x: 0, y: 0, width: 600, height: 500))])
        liveInk.windows.lookForCovered()
        XCTAssertEqual(liveInk.waitingPins, [a])
        press()
        XCTAssertEqual(liveInk.pins.open, a)
        XCTAssertEqual(liveInk.boxes.selected, a)
        XCTAssertEqual(liveInk.note?.content.field.stringValue, "make it blue")
    }

    func testAPressOnACommentThatJustWentOutOfSightOpensNoField() throws {
        _ = try write("make it blue")
        liveInk.closeField()
        liveInk.windows.windows[7]?.onScreen = false
        press()
        XCTAssertNil(liveInk.note)
        XCTAssertNil(liveInk.pins.open)
        XCTAssertNil(liveInk.boxes.selected)
        XCTAssertNil(liveInk.boxes.drag)
        XCTAssertEqual(words, ["make it blue"])

        liveInk.windows.windows[7]?.onScreen = true
        press()
        XCTAssertEqual(liveInk.pins.open, a)
        XCTAssertEqual(liveInk.note?.content.field.stringValue, "make it blue")
    }

    func testWordsInTheFieldByThePointerGoAfterThoseOfTheCommentPressed() throws {
        _ = try write("make it blue")
        liveInk.closeField()
        let before = liveInk.pins
        let note = openNote(on: nil)
        liveInk.isInking = false
        liveInk.pins = before
        putInSight([a])
        liveInk.windows.drafts = nil
        try type("and wider", in: note)
        press()
        XCTAssertEqual(words, ["make it blue and wider"])
        XCTAssertEqual(note.content.field.stringValue, "make it blue and wider")
        XCTAssertEqual(liveInk.notePlace?.anchor, a)
    }
}
