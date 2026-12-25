import XCTest

final class DecisionRailTests: XCTestCase {
    private func card(_ options: [[String: Any]] = [
        ["id": "pill", "title": "Pill", "recommended": true],
        ["id": "corner", "title": "Folded corner with a long shadow"],
        ["id": "none", "title": "Delete all 14", "risk": "destructive"],
    ], kind: String = "single", note: String? = nil) throws -> DecisionCard {
        let decision = try Decision.parse(["id": "flip-style", "prompt": "Which flip style?", "kind": kind, "options": options],
                                          marks: 0).decision
        return DecisionCard(decision: decision, say: nil, note: note, areas: [], asked: Date(timeIntervalSince1970: 0))
    }

    func testNothingIsStagedOnOpenAndADigitOrAClickStagesOne() throws {
        var rail = DecisionRail(card: try card(), sent: [])
        XCTAssertEqual(rail.staged, [], "the recommended option is not staged for the person")
        XCTAssertEqual(rail.sendTitle, "Send")
        XCTAssertEqual(rail.returnPress(hasWords: false, hasDrawing: false), .nothing)
        XCTAssertEqual(rail.returnPress(hasWords: true, hasDrawing: false), .send)
        XCTAssertEqual(rail.returnPress(hasWords: false, hasDrawing: true), .send)

        XCTAssertTrue(rail.stage(number: 1))
        XCTAssertEqual(rail.sendTitle, "Send Pill")
        XCTAssertEqual(rail.returnPress(hasWords: false, hasDrawing: false), .send)
        XCTAssertTrue(rail.stage("corner"))
        XCTAssertEqual(rail.staged, ["corner"], "a question that picks one keeps one staged")
        XCTAssertEqual(rail.sendTitle, "Send", "a title too long for the button leaves Send unnamed")
        XCTAssertFalse(rail.stage(number: 7))
        XCTAssertFalse(rail.stage("missing"))
    }

    func testArrowsMoveTheStagedOptionAndStopAtTheEnds() throws {
        var rail = DecisionRail(card: try card(), sent: [])
        XCTAssertTrue(rail.move(by: 1))
        XCTAssertEqual(rail.staged, ["pill"])
        XCTAssertTrue(rail.move(by: 1))
        XCTAssertTrue(rail.move(by: 1))
        XCTAssertEqual(rail.staged, ["none"])
        XCTAssertFalse(rail.move(by: 1))
        rail = DecisionRail(card: try card(), sent: [])
        XCTAssertTrue(rail.move(by: -1))
        XCTAssertEqual(rail.staged, ["none"])
    }

    func testAnOptionThatCantBeUndoneGoesByAClickAndOnceFromItsCard() throws {
        var rail = DecisionRail(card: try card(), sent: [])
        rail.stage("none")
        XCTAssertEqual(rail.sendTitle, "Delete all 14")
        XCTAssertEqual(rail.returnPress(hasWords: true, hasDrawing: true), .clickToSend("Delete all 14"))
        XCTAssertEqual(rail.picked?.destructive, true)

        let sentAt = Date(timeIntervalSince1970: 600)
        var after = DecisionRail(card: try card(), sent: [.init(options: ["none"], at: sentAt)])
        let none = try XCTUnwrap(after.question.options.last)
        XCTAssertTrue(after.isLocked(none))
        XCTAssertEqual(after.sentAt(none), sentAt)
        XCTAssertFalse(after.stage("none"))
        XCTAssertTrue(after.move(by: -1))
        XCTAssertEqual(after.staged, ["corner"], "the arrows pass over a locked option")
    }

    func testAPickAfterAnEarlierSendGoesAgainAndSaysWhatItReplaces() throws {
        let first = Date(timeIntervalSince1970: 600)
        var rail = DecisionRail(card: try card(), sent: [.init(options: ["corner"], at: first)])
        rail.stage("pill")
        XCTAssertEqual(rail.sendTitle, "Send again")
        let picked = try XCTUnwrap(rail.picked)
        XCTAssertEqual(picked.options, ["pill"])
        XCTAssertEqual(picked.replaces, ["corner"])
        XCTAssertEqual(picked.replacesSent, first)
        rail.stage("corner")
        XCTAssertEqual(rail.sendTitle, "Send again")
    }

    func testTheAgentsOwnLabelsLeadTheTitlesOnlyWhenEveryTitleHasOne() throws {
        var lettered = DecisionRail(card: try card([["id": "out", "title": "A. Lit from outside"], ["id": "in", "title": "B) Lit from within"],
                                                    ["id": "through", "title": "C. Light passes through the glass", "risk": "destructive"]]),
                                    sent: [])
        XCTAssertEqual(lettered.labels, [.init(label: "A", title: "Lit from outside", key: 1), .init(label: "B", title: "Lit from within", key: 2),
                                         .init(label: "C", title: "Light passes through the glass", key: 3)])
        lettered.stage("in")
        XCTAssertEqual(lettered.sendTitle, "Send Lit from within", "Send names the title without its label")
        XCTAssertEqual(lettered.picked?.titles, ["B) Lit from within"], "the line the session gets keeps the agent's own title")
        lettered.stage("through")
        XCTAssertEqual(lettered.sendTitle, "Light passes through the glass", "an option that can't be undone is named in full")

        let numbered = DecisionRail(card: try card([["id": "a", "title": "1. Pill"], ["id": "b", "title": "2. Corner"]]), sent: [])
        XCTAssertEqual(numbered.labels.map(\.key), [nil, nil], "a label that is its own digit needs no key beside it")
        let mixed = DecisionRail(card: try card([["id": "a", "title": "A. Pill"], ["id": "b", "title": "Corner"], ["id": "c", "title": "I. e. this"]]), sent: [])
        XCTAssertEqual(mixed.labels, [.init(label: "1", title: "A. Pill", key: nil), .init(label: "2", title: "Corner", key: nil),
                                      .init(label: "3", title: "I. e. this", key: nil)])
        let bare = DecisionRail(card: try card([["id": "a", "title": "A."], ["id": "b", "title": "B."]]), sent: [])
        XCTAssertEqual(bare.labels.map(\.label), ["1", "2"], "a label with no words after it is the title")
    }

    func testAPickSentBeforeTheQuestionWasAskedAnsweredAnotherQuestion() throws {
        var asked = try card()
        asked.asked = Date(timeIntervalSince1970: 1000)
        var rail = DecisionRail(card: asked, sent: [.init(options: ["none"], at: Date(timeIntervalSince1970: 600))])
        XCTAssertFalse(rail.isLocked(try XCTUnwrap(rail.question.options.last)))
        rail.stage("pill")
        XCTAssertEqual(rail.sendTitle, "Send Pill")
        XCTAssertNil(rail.picked?.replaces)
    }

    func testAQuestionThatPicksSeveralTogglesAndCounts() throws {
        var rail = DecisionRail(card: try card([["id": "a", "title": "A"], ["id": "b", "title": "B"], ["id": "c", "title": "C"]],
                                                kind: "multi"), sent: [])
        rail.stage(number: 3)
        rail.stage(number: 1)
        XCTAssertEqual(rail.staged, ["a", "c"], "staged in the order the card lists them")
        XCTAssertEqual(rail.sendTitle, "Send 2 choices")
        rail.stage(number: 3)
        XCTAssertEqual(rail.sendTitle, "Send A")
        XCTAssertFalse(rail.move(by: 1))
    }

    func testTheChipNamesWhatGoesWithThePick() {
        XCTAssertNil(DecisionRail.chip(marks: 0, comments: 0))
        XCTAssertEqual(DecisionRail.chip(marks: 1, comments: 0), "1 mark")
        XCTAssertEqual(DecisionRail.chip(marks: 2, comments: 3), "2 marks · 3 comments")
        XCTAssertEqual(DecisionRail.chip(marks: 0, comments: 1), "1 comment")
    }

    @MainActor
    func testSeveralDraftCommentsThenAPickThenSendDeliverOneMessage() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = ScreenshotKey(asGiven: "Flip styles.png")
        let session = AgentDestination(id: "6d1f0a52-0000-4000-8000-000000000001", name: "vignette",
                                       address: .claudeSession("6d1f0a52-0000-4000-8000-000000000001"))
        let catcher = CommentLineCatcher()
        let deliveries = CommentDeliveries(store: nil, connections: [.claude: catcher], now: { 0 }, schedule: { _, work in work() })
        let pins = [
            Pin(id: UUID(), number: 1, place: .point(CGPoint(x: 10, y: 20)), comments: [Pin.Comment(text: "too much padding")]),
            Pin(id: UUID(), number: 2, place: .point(CGPoint(x: 40, y: 20)), comments: [Pin.Comment(text: "this label wraps")]),
            Pin(id: UUID(), number: 3, place: .area(CGRect(x: 5, y: 50, width: 30, height: 20), tip: .topLeft),
                comments: [Pin.Comment(text: "the arrow is cut off")]),
        ]
        var before: [Pin] = []
        for count in 1...pins.count {
            let after = Array(pins.prefix(count))
            deliveries.update(on: file, from: before, to: Drawing(key: file.path, pixels: PixelSize(width: 100, height: 100), pointScale: 1, marks: [], pins: after),
                              running: [session], last: session.address, grace: 0)
            before = after
        }
        await withCheckedContinuation { done in DispatchQueue.main.async { done.resume() } }
        XCTAssertEqual(catcher.lines, [], "the person's comments wait for Send")

        var rail = DecisionRail(card: try card(), sent: [])
        XCTAssertTrue(rail.stage(number: 1))
        XCTAssertEqual(DecisionRail.chip(marks: 0, comments: pins.count), "3 comments")
        let requests = ScreenshotRequests(root: root, connections: [.claude: catcher])
        let record = try requests.send(.drawing(png: Data([1]), pins: pins), source: file, to: session,
                                       message: "in brand blue", instructions: "", picked: rail.picked)
        let delivered = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in !catcher.lines.isEmpty }, object: nil)
        await fulfillment(of: [delivered], timeout: 3)
        let image = ReplyProtocol.requestDirectory(root: root, requestID: record.id).appendingPathComponent("image.png").path
        XCTAssertEqual(catcher.lines, ["From the user: Picked \"Pill\" for \"Which flip style?\". in brand blue. "
            + "Pin 1: too much padding. Pin 2: this label wraps. Pin 3: the arrow is cut off. "
            + "[From Vignette: \"\(image)\". Decision \"flip-style\": picked \"pill\".]"])
    }

    @MainActor
    func testTheRailIsAsTallAsWhatItHoldsAndRisesOnlyForTheScreensFoot() {
        let room = NSRect(x: 0, y: 0, width: 1600, height: 1000)
        let picture = NSRect(x: 200, y: 400, width: 800, height: 300)

        let short = DecisionRailPanel.railFrame(beside: picture, height: 200, in: room, margin: 12)
        XCTAssertEqual(short.maxY, picture.maxY, "its top is the picture's top")
        XCTAssertEqual(short.height, 200, "no taller than it needs, though the picture is taller")
        XCTAssertEqual(short.minX, picture.maxX + 12)

        let tall = DecisionRailPanel.railFrame(beside: picture, height: 500, in: room, margin: 12)
        XCTAssertEqual(tall.maxY, picture.maxY)
        XCTAssertEqual(tall.height, 500, "it reaches past the picture's foot")

        let low = NSRect(x: 200, y: 20, width: 800, height: 300)
        let risen = DecisionRailPanel.railFrame(beside: low, height: 500, in: room, margin: 12)
        XCTAssertEqual(risen.minY, 12, "the screen's foot lifts it")
        XCTAssertEqual(risen.height, 500)

        let crowded = DecisionRailPanel.railFrame(beside: picture, height: 2000, in: room, margin: 12)
        XCTAssertEqual(crowded.height, 976, "only a screen shorter than it makes it scroll")
        XCTAssertEqual(crowded.maxY, 988)
    }

    func testTheMessageBoxGrowsUntilTheRailFillsTheRoomAndThenItsWordsScroll() {
        func fit(words: CGFloat, options: CGFloat = 400, noteOpen: Bool = false) -> DecisionRailFit {
            DecisionRailFit(.init(head: 90, note: 70, options: options, words: words), noteOpen: noteOpen, fixed: 74, oneLine: 16, room: 782)
        }
        let empty = fit(words: 16)
        XCTAssertEqual(empty.height, 580)
        XCTAssertEqual(fit(words: 112).height, 676, "the rail grows with the message")
        XCTAssertEqual(fit(words: 208).height, 772)

        let long = fit(words: 592)
        XCTAssertEqual(long.words, 208, "the words scroll in the whole lines that the options leave room for")
        XCTAssertEqual(long.height, 772, "it stops at the screen's margins, less the part of a line left over")
        XCTAssertEqual(long.shownQuestion, 490, "no option is cut for the message")
        XCTAssertEqual(DecisionRailFit.top(height: long.height, pictureTop: 200, room: 782), 10)
        XCTAssertEqual(DecisionRailFit.top(height: empty.height, pictureTop: 200, room: 782), 200)
        XCTAssertEqual(fit(words: 592, noteOpen: true).words, 144, "an open note takes its room from the words")

        let crowded = fit(words: 592, options: 900)
        XCTAssertEqual(crowded.height, 782)
        XCTAssertEqual(crowded.words, 16, "options taller than the screen scroll over one line of words")
        XCTAssertEqual(crowded.shownQuestion, 692)
    }

    @MainActor
    func testAFullMessageBoxScrollsToTheCaret() throws {
        let toolbar = AnnotatorToolbar()
        let rail = DecisionRailPanel(panel: toolbar.railPanel, bar: toolbar.model)
        rail.open(try card(), sent: [])
        rail.place(beside: NSRect(x: -29900, y: -29900, width: 600, height: 300), in: NSRect(x: -30000, y: -30000, width: 1400, height: 420))
        rail.show()
        let content = try XCTUnwrap(toolbar.railPanel.contentView)
        func views(in view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + views(in: $0) } }
        runTheMainQueue(within: 1) { views(in: content).contains { $0 is NSTextField } }
        let field = try XCTUnwrap(views(in: content).first { $0 is NSTextField })
        if !(toolbar.railPanel.firstResponder is NSTextView) { toolbar.railPanel.makeFirstResponder(field) }
        let text = try XCTUnwrap(toolbar.railPanel.firstResponder as? NSTextView)
        let scroll = try XCTUnwrap(field.enclosingScrollView)
        func scrolled() -> CGFloat { scroll.contentView.bounds.minY }
        func hidden() -> CGFloat { (scroll.documentView?.frame.height ?? 0) - scroll.contentView.bounds.height }

        text.insertText(String(repeating: "keep the words for screen readers. ", count: 40), replacementRange: NSRange(location: NSNotFound, length: 0))
        runTheMainQueue(within: 2) { hidden() > 100 && abs(scrolled() - hidden()) < 1 }
        XCTAssertGreaterThan(hidden(), 100)
        XCTAssertEqual(scrolled(), hidden(), accuracy: 1, "the last line is in view")
        XCTAssertEqual(scrolled().remainder(dividingBy: DecisionRailView.oneLine), 0, accuracy: 0.1, "no line is cut at the box's top")
        XCTAssertEqual(scroll.contentView.bounds.height.remainder(dividingBy: DecisionRailView.oneLine), 0, accuracy: 0.1, "no line is cut at its foot")

        text.setSelectedRange(NSRange(location: 0, length: 0))
        runTheMainQueue(within: 1) { scrolled() < 1 }
        XCTAssertEqual(scrolled(), 0, accuracy: 1, "the first line is in view")
    }

    @MainActor
    func testACardOpenedAgainGetsARailAsTallAsTheFirstTimeWithItsNoteClosed() throws {
        let toolbar = AnnotatorToolbar()
        let rail = DecisionRailPanel(panel: toolbar.railPanel, bar: toolbar.model)
        let panel = toolbar.railPanel
        func heightOnOpen() throws -> CGFloat {
            rail.open(try card(note: "the corner looks flat, try a shadow under it"), sent: [])
            rail.place(beside: NSRect(x: -29900, y: -29900, width: 600, height: 700), in: NSRect(x: -30000, y: -30000, width: 1400, height: 1000))
            panel.contentView?.layoutSubtreeIfNeeded()
            runTheMainQueue(within: 1) { (rail.model?.naturalHeight ?? 0) > 0 }
            return try XCTUnwrap(rail.model).naturalHeight
        }
        let first = try heightOnOpen()
        XCTAssertGreaterThan(first, 100)

        panel.animationBehavior = .none
        rail.show()
        defer { panel.orderOut(nil) }
        runTheMainQueueBlocksDue(within: 0.6)
        let railTop = try XCTUnwrap(rail.model).place.pictureTop + DecisionRailView.padding
        for down in stride(from: CGFloat(20), through: 80, by: 6) where rail.model?.naturalHeight == first {
            for type in [NSEvent.EventType.leftMouseDown, .leftMouseUp] {
                let place = NSPoint(x: DecisionRailView.padding + 30, y: panel.frame.height - railTop - down)
                panel.sendEvent(try XCTUnwrap(NSEvent.mouseEvent(with: type, location: place, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime,
                                                                 windowNumber: panel.windowNumber, context: nil, eventNumber: 0, clickCount: 1, pressure: 1)))
            }
            RunLoop.main.run(until: Date().addingTimeInterval(0.05))
        }
        XCTAssertGreaterThan(try XCTUnwrap(rail.model).naturalHeight, first, "a press on the note's line opens it")

        rail.open(nil, sent: [])
        XCTAssertEqual(try heightOnOpen(), first)
        rail.open(nil, sent: [])
    }

    @MainActor
    func testACommentsPopoverKeepsLeftOfTheRailWhileAQuestionIsOpen() {
        let controller = ThumbnailController()
        let screen = controller.screen.visibleFrame
        let gap = Settings.shared.data.ui.annotationToolbarGap
        controller.steppedAside = true
        XCTAssertNil(controller.roomBesideStack, "with the stack aside and no rail, nothing bounds the popover")
        let rail = NSRect(x: screen.minX + 900, y: screen.minY + 100, width: DecisionRailView.width, height: 400)
        controller.decisionRailFrame = { rail }
        guard let room = controller.roomBesideStack else { return XCTFail("no room beside the rail") }
        XCTAssertEqual(room.minX, screen.minX)
        XCTAssertEqual(room.maxX, rail.minX - gap)
        XCTAssertEqual(room.minY, screen.minY)
        XCTAssertEqual(room.height, screen.height)
        controller.decisionRailFrame = { nil }
        XCTAssertNil(controller.roomBesideStack, "a hidden rail bounds nothing")
    }
}
