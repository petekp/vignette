import XCTest

final class DecisionRailTests: XCTestCase {
    private func card(_ options: [[String: Any]] = [
        ["id": "pill", "title": "Pill", "recommended": true],
        ["id": "corner", "title": "Folded corner with a long shadow"],
        ["id": "none", "title": "Delete all 14", "risk": "destructive"],
    ], kind: String = "single") throws -> DecisionCard {
        let decision = try Decision.parse(["id": "flip-style", "prompt": "Which flip style?", "kind": kind, "options": options],
                                          marks: 0).decision
        return DecisionCard(decision: decision, say: nil, note: nil, areas: [], asked: Date(timeIntervalSince1970: 0))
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
        rail.clear()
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
        var after = DecisionRail(card: try card(), sent: [.init(options: ["none"], destructive: true, at: sentAt)])
        let none = try XCTUnwrap(after.question.options.last)
        XCTAssertTrue(after.isLocked(none))
        XCTAssertEqual(after.sentAt(none), sentAt)
        XCTAssertFalse(after.stage("none"))
        XCTAssertTrue(after.move(by: -1))
        XCTAssertEqual(after.staged, ["corner"], "the arrows pass over a locked option")
    }

    func testAPickAfterAnEarlierSendIsANewAnswerThatSaysWhatItReplaces() throws {
        let first = Date(timeIntervalSince1970: 600)
        var rail = DecisionRail(card: try card(), sent: [.init(options: ["corner"], destructive: false, at: first)])
        rail.stage("pill")
        XCTAssertEqual(rail.sendTitle, "Send Pill as a new answer")
        let picked = try XCTUnwrap(rail.picked)
        XCTAssertEqual(picked.options, ["pill"])
        XCTAssertEqual(picked.replaces, ["corner"])
        XCTAssertEqual(picked.replacesSent, first)
        rail.stage("corner")
        XCTAssertEqual(rail.sendTitle, "Send as a new answer")
    }

    func testAPickSentBeforeTheQuestionWasAskedAnsweredAnotherQuestion() throws {
        var asked = try card()
        asked.asked = Date(timeIntervalSince1970: 1000)
        var rail = DecisionRail(card: asked, sent: [.init(options: ["none"], destructive: true, at: Date(timeIntervalSince1970: 600))])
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
}
