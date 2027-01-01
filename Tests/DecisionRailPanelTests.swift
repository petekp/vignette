import XCTest

final class DecisionRailPanelTests: XCTestCase {
    private func card() throws -> DecisionCard {
        let options: [[String: Any]] = [["id": "pill", "title": "Pill", "recommended": true],
                                        ["id": "corner", "title": "Folded corner with a long shadow"],
                                        ["id": "none", "title": "Delete all 14", "risk": "destructive"]]
        let decision = try Decision.parse(["id": "flip-style", "prompt": "Which flip style?", "kind": "single", "options": options], marks: 0).decision
        return DecisionCard(decision: decision, areas: [], asked: Date(timeIntervalSince1970: 0))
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
        if !(toolbar.railPanel.firstResponder is NSTextView) { _ = toolbar.railPanel.makeFirstResponder(field) }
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
    func testACardOpenedAgainGetsARailAsTallAsTheFirstTime() throws {
        let toolbar = AnnotatorToolbar()
        let rail = DecisionRailPanel(panel: toolbar.railPanel, bar: toolbar.model)
        let panel = toolbar.railPanel
        func heightOnOpen() throws -> CGFloat {
            rail.open(try card(), sent: [])
            rail.place(beside: NSRect(x: -29900, y: -29900, width: 600, height: 700), in: NSRect(x: -30000, y: -30000, width: 1400, height: 1000))
            panel.contentView?.layoutSubtreeIfNeeded()
            runTheMainQueue(within: 1) { (rail.model?.naturalHeight ?? 0) > 0 }
            return try XCTUnwrap(rail.model).naturalHeight
        }
        let first = try heightOnOpen()
        XCTAssertGreaterThan(first, 100)

        rail.open(nil, sent: [])
        XCTAssertEqual(try heightOnOpen(), first)
        rail.open(nil, sent: [])
    }

    @MainActor
    func testThePanelTakesTheMouseOnTheRailAndPassesItBesideIt() throws {
        let toolbar = AnnotatorToolbar()
        let panel = toolbar.railPanel
        let rail = DecisionRailPanel(panel: panel, bar: toolbar.model)
        var pointer = CGPoint.zero
        rail.pointer = { pointer }
        rail.open(try card(), sent: [])
        rail.place(beside: NSRect(x: -29900, y: -29900, width: 600, height: 700), in: NSRect(x: -30000, y: -30000, width: 1400, height: 1000))
        rail.show()
        defer { rail.open(nil, sent: []) }
        runTheMainQueue(within: 1) { (rail.model?.naturalHeight ?? 0) > 0 && rail.shownFrame?.height == rail.model?.naturalHeight }
        let model = try XCTUnwrap(rail.model), short = try XCTUnwrap(rail.shownFrame), height = model.naturalHeight
        let moved = try XCTUnwrap(NSEvent.mouseEvent(with: .mouseMoved, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                                                     context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
        func passes(at point: CGPoint) -> Bool {
            pointer = point
            panel.contentView?.mouseMoved(with: moved)
            return panel.ignoresMouseEvents
        }
        for y in stride(from: short.minY + 5, to: short.maxY, by: 40) { XCTAssertFalse(passes(at: CGPoint(x: short.midX, y: y)), "on the rail at \(y)") }
        for y in stride(from: panel.frame.minY + 1, to: short.minY, by: 40) { XCTAssertTrue(passes(at: CGPoint(x: short.midX, y: y)), "under it at \(y)") }
        XCTAssertTrue(passes(at: CGPoint(x: short.midX, y: short.maxY + 8)), "over it")
        XCTAssertFalse(passes(at: CGPoint(x: panel.frame.maxX + 10, y: short.midY)), "past the panel")

        XCTAssertTrue(passes(at: CGPoint(x: short.midX, y: short.minY - 30)))
        model.naturalHeight = height + 60
        runTheMainQueue(within: 1) { !panel.ignoresMouseEvents }
        XCTAssertFalse(panel.ignoresMouseEvents, "the rail grew under a still pointer")
        model.naturalHeight = height
        runTheMainQueue(within: 2) { panel.ignoresMouseEvents }
        XCTAssertTrue(panel.ignoresMouseEvents, "it has left the pointer")
    }

    @MainActor
    func testTheLitOptionIsTheOneAClickTakesOnceTheOptionsAreScrolled() throws {
        let toolbar = AnnotatorToolbar(), panel = toolbar.railPanel
        let rail = DecisionRailPanel(panel: panel, bar: toolbar.model)
        let detail = "The agent names every file it would touch and what each one would hold after the change, so nothing comes as a surprise."
        let options = ["a", "b", "c", "d"].map { ["id": $0, "title": "Option \($0)", "detail": detail] }
        let decision = try Decision.parse(["id": "plan", "prompt": "Which plan?", "kind": "single", "options": options], marks: 0).decision
        var lit: String?, pointer = CGPoint.zero
        rail.pointer = { pointer }
        rail.onPoint = { lit = $0 }
        rail.open(DecisionCard(decision: decision, areas: [], asked: Date(timeIntervalSince1970: 0)), sent: [])
        rail.place(beside: NSRect(x: -29900, y: -29900, width: 600, height: 300), in: NSRect(x: -30000, y: -30000, width: 1400, height: 340))
        rail.show()
        defer { rail.open(nil, sent: []) }
        let content = try XCTUnwrap(panel.contentView)
        func views(in view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + views(in: $0) } }
        let question = try XCTUnwrap(views(in: content).compactMap { $0 as? NSScrollView }.first { views(in: $0).contains { $0 is DecisionOptionCard } })
        func hidden() -> CGFloat { (question.documentView?.frame.height ?? 0) - question.contentView.bounds.height }
        runTheMainQueue(within: 2) { rail.model?.shown == true && hidden() > 150 }
        XCTAssertGreaterThan(hidden(), 150)

        let frame = try XCTUnwrap(rail.shownFrame)
        var taken: Set<String> = []
        func check(_ place: NSPoint, _ what: String) throws {
            let card = try XCTUnwrap(content.hitTest(place) as? DecisionOptionCard, what)
            XCTAssertEqual(lit, card.option.id, what)
            taken.insert(card.option.id)
        }
        for scrolled in [0, 70, 150] as [CGFloat] {
            question.contentView.scroll(to: NSPoint(x: 0, y: scrolled))
            for down in [70, 110, 140] as [CGFloat] {
                pointer = NSPoint(x: frame.midX, y: frame.maxY - down)
                let place = panel.convertPoint(fromScreen: pointer)
                let moved = try XCTUnwrap(NSEvent.mouseEvent(with: .mouseMoved, location: place, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                                                             context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
                content.mouseMoved(with: moved)
                try check(place, "pointed at \(down) down, scrolled \(scrolled)")
                question.contentView.scroll(to: NSPoint(x: 0, y: scrolled + 60))
                try check(place, "scrolled under the pointer at \(down) down from \(scrolled)")
                question.contentView.scroll(to: NSPoint(x: 0, y: scrolled))
            }
        }
        XCTAssertGreaterThan(taken.count, 2)

        XCTAssertNotNil(lit)
        pointer = NSPoint(x: panel.frame.maxX + 100, y: frame.midY)
        question.contentView.scroll(to: NSPoint(x: 0, y: 60))
        XCTAssertNil(lit, "the pointer left unheard")
    }

    @MainActor
    func testAPressInTheWordsDuringAFoldPutsTheCaretAtTheirEnd() throws {
        try XCTSkipIf(Settings.shared.motionScale == 0, "Reduce Motion is on, so the panel does not fold")
        let toolbar = AnnotatorToolbar(), panel = toolbar.railPanel
        let rail = DecisionRailPanel(panel: panel, bar: toolbar.model)
        rail.onChangeAnswer = { rail.model?.rail.changeAnswer() }
        rail.open(try card(), sent: [DecisionRail.Sent(options: ["corner"], at: Date(timeIntervalSince1970: 60))])
        rail.place(beside: NSRect(x: -29900, y: -29900, width: 600, height: 700), in: NSRect(x: -30000, y: -30000, width: 1400, height: 1000))
        rail.show()
        defer { rail.open(nil, sent: []) }
        let content = try XCTUnwrap(panel.contentView)
        func views(in view: NSView) -> [NSView] { view.subviews.flatMap { [$0] + views(in: $0) } }
        runTheMainQueue(within: 1) { rail.model?.shown == true && views(in: content).contains { $0 is NSTextField } }
        let field = try XCTUnwrap(views(in: content).first { $0 is NSTextField })
        if !(panel.firstResponder is NSTextView) { _ = panel.makeFirstResponder(field) }
        let text = try XCTUnwrap(panel.firstResponder as? NSTextView)
        let words = "keep the shadow as it is"
        text.insertText(words, replacementRange: NSRange(location: NSNotFound, length: 0))
        text.setSelectedRange(NSRange(location: 0, length: 0))
        runTheMainQueue(within: 1) { rail.shownFrame?.height == rail.model?.naturalHeight }

        let folded = field.convert(NSPoint(x: 60, y: field.bounds.midY), to: nil)
        rail.model?.rail.changeAnswer()
        let drift = field.convert(NSPoint(x: 60, y: field.bounds.midY), to: nil).y - folded.y
        XCTAssertGreaterThan(abs(drift), 40, "the words are on their way")
        func event(_ type: NSEvent.EventType) throws -> NSEvent {
            try XCTUnwrap(NSEvent.mouseEvent(with: type, location: folded, modifierFlags: [], timestamp: ProcessInfo.processInfo.systemUptime, windowNumber: panel.windowNumber,
                                             context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        }
        NSApplication.shared.postEvent(try event(.leftMouseUp), atStart: false)
        NSApplication.shared.sendEvent(try event(.leftMouseDown))
        if let up = NSApplication.shared.nextEvent(matching: .leftMouseUp, until: Date(timeIntervalSinceNow: 0.1), inMode: .default, dequeue: true) {
            NSApplication.shared.sendEvent(up)
        }

        XCTAssertEqual(text.selectedRange(), NSRange(location: (words as NSString).length, length: 0))
        text.insertText(", please", replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(text.string, words + ", please")
    }

    @MainActor
    func testACommentsPopoverKeepsLeftOfTheRailWhileAQuestionIsOpen() {
        let controller = ThumbnailController()
        let screen = controller.screen.visibleFrame
        controller.steppedAside = true
        XCTAssertEqual(controller.framesBesideEditor, [], "with the stack aside and no rail, nothing bounds the popover")
        let rail = NSRect(x: screen.minX + 900, y: screen.minY + 100, width: DecisionRailView.width, height: 400)
        controller.decisionRailFrame = { rail }
        XCTAssertEqual(controller.framesBesideEditor, [NSRect(x: rail.minX, y: screen.minY, width: screen.maxX - rail.minX, height: screen.height)])
        controller.decisionRailFrame = { nil }
        XCTAssertEqual(controller.framesBesideEditor, [], "a hidden rail bounds nothing")
    }
}
