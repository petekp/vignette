import XCTest

@MainActor
final class CommentDraftTests: XCTestCase {
    private let claude = AgentAddress.claudeSession("6d1f0a52-0000-4000-8000-000000000001")
    private let file = ScreenshotKey(asGiven: "Checkout.png")
    private var running: [AgentDestination] { [AgentDestination(id: claude.id, name: "vignette", address: claude)] }
    private var onBar: TagSession { TagSession(address: claude, names: ["vignette"]) }

    private func pin(_ comments: [Pin.Comment], id: UUID) -> Pin {
        Pin(id: id, number: 1, place: .point(CGPoint(x: 10, y: 20)), comments: comments)
    }

    private func drawing(_ pins: [Pin]) -> Drawing {
        Drawing(key: file.path, pixels: PixelSize(width: 100, height: 100), pointScale: 1, marks: [], pins: pins)
    }

    private func deliveries(_ connection: CommentLineCatcher) -> CommentDeliveries {
        CommentDeliveries(store: nil, connections: [.claude: connection], now: { 0 }, schedule: { _, work in work() })
    }

    func testAPinIsSharedOnceAnAgentCommentedOnItOrALineTookOneOfItsComments() {
        let id = UUID()
        XCTAssertFalse(CommentTarget.isShared(pin([Pin.Comment(text: "Too tight")], id: id), shared: []))
        XCTAssertTrue(CommentTarget.isShared(pin([Pin.Comment(text: "Too tight")], id: id), shared: [id]))
        let answered = Pin.Comment(text: "Fixed", agent: true, agentName: "claude", session: claude, at: Date())
        XCTAssertTrue(CommentTarget.isShared(pin([answered], id: id), shared: []))
    }

    func testATaggedCommentGoesAloneAndThePinsDraftsWaitForSendWhileWhatFollowsGoesAtOnce() throws {
        let connection = CommentLineCatcher()
        let deliveries = deliveries(connection)
        let id = UUID()
        let draft = Pin.Comment(text: "Too tight"), second = Pin.Comment(text: "Too dark")
        let tagged = Pin.Comment(text: "@vignette which font is this?"), later = Pin.Comment(text: "And the size")
        var reworded = draft, asked = second, resolved = pin([draft, second, tagged, later], id: id)
        reworded.text = "Far too tight"
        asked.text = "Too dark @"
        resolved.comments = [reworded, asked, tagged, later]
        resolved.resolved = Pin.Resolution(agent: false, at: Date())
        let steps = [[], [draft, second], [draft, second, tagged], [draft, second, tagged, later], [reworded, second, tagged, later],
                     [reworded, asked, tagged, later]].map { $0.isEmpty ? [] : [pin($0, id: id)] } + [[resolved]]
        for (index, step) in steps.dropFirst().enumerated() {
            deliveries.update(on: file, from: steps[index], to: drawing(step), running: running, last: claude, onBar: onBar, grace: 0)
            runTheMainQueue()
        }
        let said = connection.lines.compactMap { $0.components(separatedBy: " [From Vignette").first }
        XCTAssertEqual(said, ["@vignette which font is this?", "And the size.", "Too dark @", "resolved."].map { "From the user: Pin 1: \($0)" })
        XCTAssertNil(deliveries.shown(comment: draft.id, on: file))
        XCTAssertEqual(deliveries.heard([resolved], on: file, by: claude), [asked.id, tagged.id, later.id])
    }

    func testUndoBringsADeletedDraftBackAsADraftOnASharedPin() {
        let connection = CommentLineCatcher()
        let id = UUID()
        let old = Date(timeIntervalSinceNow: -3600)
        let draft = Pin.Comment(text: "Too tight", at: old), tagged = Pin.Comment(text: "@ which font is this?", at: old)
        let both = pin([draft, tagged], id: id), without = pin([tagged], id: id)
        let store = FileManager.default.temporaryDirectory.appendingPathComponent("comment-deliveries-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: store) }
        func launched() -> CommentDeliveries {
            CommentDeliveries(store: store, connections: [.claude: connection], now: { 0 }, schedule: { _, work in work() })
        }
        func update(_ deliveries: CommentDeliveries, _ before: [Pin], _ after: [Pin]) {
            deliveries.update(on: file, from: before, to: drawing(after), running: running, last: claude, onBar: onBar, grace: 0)
            runTheMainQueue()
        }
        let deliveries = launched()
        update(deliveries, [pin([draft], id: id)], [both])
        XCTAssertEqual(connection.lines.count, 1)
        update(deliveries, [both], [without])
        update(deliveries, [without], [both])
        update(deliveries, [both], [without])
        update(launched(), [without], [both])
        XCTAssertEqual(connection.lines.count, 1)
        XCTAssertNil(deliveries.shown(comment: draft.id, on: file))
    }

    func testACommentThatLosesItsTagInTheWaitIsADraftAgainThoughALaterTagIsHeld() {
        var timers: [@MainActor @Sendable () -> Void] = []
        let connection = CommentLineCatcher()
        let deliveries = CommentDeliveries(store: nil, connections: [.claude: connection], now: { 0 }, schedule: { _, work in timers.append(work) })
        let id = UUID()
        let first = Pin.Comment(text: "@ which font is this?"), plain = Pin.Comment(text: "And the size"), last = Pin.Comment(text: "Is it Inter? @")
        var untagged = first
        untagged.text = "Which font is this?"
        let steps = [[first], [first, plain], [first, plain, last], [untagged, plain, last]].map { [pin($0, id: id)] }
        for (index, step) in steps.enumerated() {
            deliveries.update(on: file, from: index == 0 ? [] : steps[index - 1], to: drawing(step), running: running, last: claude, onBar: onBar, grace: 3)
        }
        for fire in timers { fire() }
        runTheMainQueue()
        XCTAssertEqual(connection.lines.count, 1)
        XCTAssertTrue(connection.lines[0].hasPrefix("From the user: Pin 1: Is it Inter? @ [From Vignette"), connection.lines[0])
        XCTAssertNil(deliveries.shown(comment: first.id, on: file))
        XCTAssertNil(deliveries.shown(comment: plain.id, on: file))
    }

    func testUndoingTheEditThatAddedATagInTheWaitTakesTheCommentBack() {
        var timers: [@MainActor @Sendable () -> Void] = []
        let connection = CommentLineCatcher()
        let deliveries = CommentDeliveries(store: nil, connections: [.claude: connection], now: { 0 }, schedule: { _, work in timers.append(work) })
        let id = UUID()
        let draft = Pin.Comment(text: "Too tight"), plain = Pin.Comment(text: "And the font")
        var tagged = plain
        tagged.text = "And the font @Claude"
        let first = pin([draft, plain], id: id), second = pin([draft, tagged], id: id)
        deliveries.update(on: file, from: [], to: drawing([first]), running: running, last: claude, onBar: onBar, grace: 3)
        deliveries.update(on: file, from: [first], to: drawing([second]), running: running, last: claude, onBar: onBar, grace: 3)
        XCTAssertEqual(deliveries.shown(comment: plain.id, on: file)?.state, .sending)
        XCTAssertNil(deliveries.shown(comment: draft.id, on: file))

        deliveries.update(on: file, from: [second], to: drawing([first]), running: running, last: claude, onBar: onBar, grace: 3)
        for fire in timers { fire() }
        runTheMainQueue()
        XCTAssertTrue(connection.lines.isEmpty)
        XCTAssertNil(deliveries.shown(comment: plain.id, on: file))
        XCTAssertTrue(deliveries.isDraft(first, on: file))
    }

    func testDeletingATaggedCommentInTheWaitTakesBackAPostThatCameAfterIt() {
        var timers: [@MainActor @Sendable () -> Void] = []
        let connection = CommentLineCatcher()
        let deliveries = CommentDeliveries(store: nil, connections: [.claude: connection], now: { 0 }, schedule: { _, work in timers.append(work) })
        let id = UUID()
        let tagged = Pin.Comment(text: "@Claude which font is this?"), later = Pin.Comment(text: "And the size")
        let first = pin([tagged], id: id), second = pin([tagged, later], id: id), third = pin([later], id: id)
        deliveries.update(on: file, from: [], to: drawing([first]), running: running, last: claude, onBar: onBar, grace: 3)
        deliveries.update(on: file, from: [first], to: drawing([second]), running: running, last: claude, onBar: onBar, grace: 3)
        XCTAssertEqual(deliveries.shown(comment: later.id, on: file)?.state, .sending)

        deliveries.update(on: file, from: [second], to: drawing([third]), running: running, last: claude, onBar: onBar, grace: 3)
        for fire in timers { fire() }
        runTheMainQueue()
        XCTAssertTrue(connection.lines.isEmpty)
        XCTAssertNil(deliveries.shown(comment: later.id, on: file))
        XCTAssertTrue(deliveries.isDraft(third, on: file))
    }

    func testSendCarriesTheNewWordsOfACommentEditedWhileItsSessionWasNotRunning() {
        let connection = CommentLineCatcher()
        let deliveries = deliveries(connection)
        let id = UUID()
        let posted = Pin.Comment(text: "@Claude too tight")
        let edited = Pin.Comment(id: posted.id, text: "@Claude too tight, and the wrong font")
        deliveries.update(on: file, from: [], to: drawing([pin([posted], id: id)]), running: running, last: claude, onBar: onBar, grace: 0)
        runTheMainQueue()
        XCTAssertEqual(deliveries.heard([pin([posted], id: id)], on: file, by: claude), [posted.id])

        deliveries.update(on: file, from: [pin([posted], id: id)], to: drawing([pin([edited], id: id)]), running: [], last: claude, grace: 0)
        let heard = deliveries.heard([pin([edited], id: id)], on: file, by: claude)
        XCTAssertEqual(heard, [])
        let picture = ScreenshotRequests.Picture.drawing(png: Data(), pins: [pin([edited], id: id)], heard: heard)
        XCTAssertEqual(picture.pins.flatMap(\.comments).map(\.text), [edited.text])
    }

    func testSendCarriesTheOlderWordsAnUndoBroughtBackAfterTheSessionGotTheEdit() {
        let connection = CommentLineCatcher()
        let deliveries = deliveries(connection)
        let id = UUID()
        let posted = Pin.Comment(text: "@Claude too tight")
        let edited = Pin.Comment(id: posted.id, text: "@Claude too tight, and the wrong font")
        deliveries.update(on: file, from: [], to: drawing([pin([posted], id: id)]), running: running, last: claude, onBar: onBar, grace: 0)
        deliveries.update(on: file, from: [pin([posted], id: id)], to: drawing([pin([edited], id: id)]), running: running, last: claude, onBar: onBar, grace: 0)
        runTheMainQueue()
        XCTAssertEqual(connection.lines.count, 2)
        XCTAssertEqual(deliveries.heard([pin([edited], id: id)], on: file, by: claude), [posted.id])

        deliveries.update(on: file, from: [pin([edited], id: id)], to: drawing([pin([posted], id: id)]), running: [], last: claude, grace: 0)
        let heard = deliveries.heard([pin([posted], id: id)], on: file, by: claude)
        XCTAssertEqual(heard, [])
        let picture = ScreenshotRequests.Picture.drawing(png: Data(), pins: [pin([posted], id: id)], heard: heard)
        XCTAssertEqual(picture.pins.flatMap(\.comments).map(\.text), [posted.text])
    }

    func testSendCarriesACommentAnUndoBroughtBackAfterTheSessionWasToldItWasDeleted() {
        let connection = CommentLineCatcher()
        let deliveries = deliveries(connection)
        let id = UUID()
        let posted = Pin.Comment(text: "@Claude too tight")
        deliveries.update(on: file, from: [], to: drawing([pin([posted], id: id)]), running: running, last: claude, onBar: onBar, grace: 0)
        deliveries.update(on: file, from: [pin([posted], id: id)], to: drawing([pin([], id: id)]), running: running, last: claude, onBar: onBar, grace: 0)
        runTheMainQueue()
        XCTAssertEqual(connection.lines.count, 2)

        deliveries.update(on: file, from: [pin([], id: id)], to: drawing([pin([posted], id: id)]), running: [], last: claude, grace: 0)
        XCTAssertEqual(deliveries.heard([pin([posted], id: id)], on: file, by: claude), [])
    }

    func testSendCarriesTheWordsAnUndoBroughtBackAfterAnEarlierSendCarriedTheEdit() {
        let connection = CommentLineCatcher()
        let deliveries = deliveries(connection)
        let id = UUID()
        let posted = Pin.Comment(text: "@Claude too tight")
        let edited = Pin.Comment(id: posted.id, text: "@Claude too tight, and the wrong font")
        deliveries.update(on: file, from: [], to: drawing([pin([posted], id: id)]), running: running, last: claude, onBar: onBar, grace: 0)
        runTheMainQueue()
        deliveries.update(on: file, from: [pin([posted], id: id)], to: drawing([pin([edited], id: id)]), running: [], last: claude, grace: 0)
        deliveries.sendCarried([pin([edited], id: id)], on: file, request: "r", to: running[0])
        XCTAssertEqual(deliveries.heard([pin([edited], id: id)], on: file, by: claude), [])

        deliveries.update(on: file, from: [pin([edited], id: id)], to: drawing([pin([posted], id: id)]), running: [], last: claude, grace: 0)
        XCTAssertEqual(deliveries.heard([pin([posted], id: id)], on: file, by: claude), [])
    }

    func testUndoingTheDeleteOfACommentOrPinThatWentWithSendSendsNothing() {
        let id = UUID()
        let asked = Pin.Comment(text: "Too tight")
        let answered = Pin.Comment(text: "Loosened it", agent: true, agentName: "claude", session: claude)
        let original = pin([asked, answered], id: id)
        for deleted in [[pin([answered], id: id)], []] {
            var timers: [@MainActor @Sendable () -> Void] = []
            let connection = CommentLineCatcher()
            let deliveries = CommentDeliveries(store: nil, connections: [.claude: connection], schedule: { _, work in timers.append(work) })
            deliveries.sendCarried([original], on: file, request: "r", to: running[0])
            deliveries.update(on: file, from: [original], to: drawing(deleted), running: running, last: claude, onBar: onBar, grace: 3)
            deliveries.update(on: file, from: deleted, to: drawing([original]), running: running, last: claude, onBar: onBar, grace: 3)
            for fire in timers { fire() }
            runTheMainQueue()
            XCTAssertTrue(connection.lines.isEmpty)
            XCTAssertNil(deliveries.shown(comment: asked.id, on: file))
        }
    }

    func testAnAtTagsTheBarsSessionOnADraftPinAndThePinsOwnOnASharedOne() {
        let deliveries = deliveries(CommentLineCatcher())
        let other = TagSession(address: .claudeSession("6d1f0a52-0000-4000-8000-000000000009"), names: ["tw-fade"])
        func tagged(_ pin: Pin, onBar: TagSession?) -> TagSession? {
            deliveries.tagSession(for: pin, isDraft: deliveries.isDraft(pin, on: file), on: file, running: running, last: claude, picked: nil, onBar: onBar)
        }
        let draft = pin([Pin.Comment(text: "Too tight")], id: UUID())
        XCTAssertEqual(tagged(draft, onBar: other), other)
        XCTAssertNil(tagged(draft, onBar: nil))
        let shared = pin([Pin.Comment(text: "Fixed", agent: true, agentName: "claude", session: claude, at: Date())], id: UUID())
        XCTAssertEqual(tagged(shared, onBar: other), TagSession(address: claude))
        XCTAssertEqual(tagged(shared, onBar: onBar), onBar)
    }

    func testAddingTheTagWhileEditingADraftPostsIt() throws {
        let connection = CommentLineCatcher()
        let deliveries = deliveries(connection)
        let id = UUID()
        let draft = Pin.Comment(text: "Too tight")
        var edited = draft
        edited.text = "Too tight @claude"
        deliveries.update(on: file, from: [], to: drawing([pin([draft], id: id)]), running: running, last: claude, onBar: onBar, grace: 0)
        deliveries.update(on: file, from: [pin([draft], id: id)], to: drawing([pin([edited], id: id)]), running: running, last: claude, onBar: onBar, grace: 0)
        runTheMainQueue()
        let line = try XCTUnwrap(connection.lines.first)
        XCTAssertTrue(line.hasPrefix("From the user: Pin 1: Too tight @claude. [From Vignette"), line)
        XCTAssertEqual(deliveries.shown(comment: draft.id, on: file)?.state, .sent)
    }

    func testATaggedCommentWithNoSessionRunningSaysItWasNotSentAndLeavesThePinADraft() {
        let connection = CommentLineCatcher()
        let deliveries = deliveries(connection)
        let id = UUID()
        let tagged = Pin.Comment(text: "@Claude is this right?"), later = Pin.Comment(text: "And here")
        let first = pin([tagged], id: id), second = pin([tagged, later], id: id)
        deliveries.update(on: file, from: [], to: drawing([first]), running: [], last: claude, grace: 0)
        XCTAssertEqual(deliveries.shown(comment: tagged.id, on: file),
                       CommentDeliveries.Shown(state: .failed, client: .claude, reason: CommentDeliveries.notRunningReason(.claude)))
        deliveries.update(on: file, from: [first], to: drawing([second]), running: running, last: claude, onBar: onBar, grace: 0)
        runTheMainQueue()
        XCTAssertTrue(connection.lines.isEmpty)
        XCTAssertNil(deliveries.shown(comment: later.id, on: file))

        deliveries.sendCarried([second], on: file, request: "r", to: running[0])
        XCTAssertNil(deliveries.shown(comment: tagged.id, on: file))
    }

    func testTakingTheTagOutOfACommentThatWasNotSentMakesItADraftAgain() {
        let deliveries = deliveries(CommentLineCatcher())
        let id = UUID()
        let tagged = Pin.Comment(text: "@Claude is this right?")
        var untagged = tagged
        untagged.text = "Is this right?"
        deliveries.update(on: file, from: [], to: drawing([pin([tagged], id: id)]), running: [], last: claude, grace: 0)
        XCTAssertEqual(deliveries.shown(comment: tagged.id, on: file)?.state, .failed)
        deliveries.update(on: file, from: [pin([tagged], id: id)], to: drawing([pin([untagged], id: id)]), running: [], last: claude, grace: 0)
        XCTAssertNil(deliveries.shown(comment: tagged.id, on: file))
    }

    func testANameOfAnotherAgentIsNoTag() {
        let connection = CommentLineCatcher()
        let deliveries = deliveries(connection)
        let mention = Pin.Comment(text: "@Codex wrote this part")
        deliveries.update(on: file, from: [], to: drawing([pin([mention], id: UUID())]), running: running, last: claude, onBar: onBar, grace: 0)
        runTheMainQueue()
        XCTAssertTrue(connection.lines.isEmpty)
        XCTAssertNil(deliveries.shown(comment: mention.id, on: file))
    }
}
