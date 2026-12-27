import XCTest

final class DecisionRailPanelTests: XCTestCase {
    private func card(note: String? = nil) throws -> DecisionCard {
        let options: [[String: Any]] = [["id": "pill", "title": "Pill", "recommended": true],
                                        ["id": "corner", "title": "Folded corner with a long shadow"],
                                        ["id": "none", "title": "Delete all 14", "risk": "destructive"]]
        let decision = try Decision.parse(["id": "flip-style", "prompt": "Which flip style?", "kind": "single", "options": options], marks: 0).decision
        return DecisionCard(decision: decision, say: nil, note: note, areas: [], asked: Date(timeIntervalSince1970: 0))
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
