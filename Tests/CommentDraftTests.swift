import XCTest

@MainActor
final class CommentDraftTests: XCTestCase {
    private let claude = AgentAddress.claudeSession("6d1f0a52-0000-4000-8000-000000000001")
    private let file = ScreenshotKey(asGiven: "Checkout.png")
    private var running: [AgentDestination] { [AgentDestination(id: claude.id, name: "vignette", address: claude)] }

    private func pin(_ comments: [Pin.Comment], id: UUID) -> Pin {
        Pin(id: id, number: 1, place: .point(CGPoint(x: 10, y: 20)), comments: comments)
    }

    private func drawing(_ pins: [Pin]) -> Drawing {
        Drawing(key: file.path, pixels: PixelSize(width: 100, height: 100), pointScale: 1, marks: [], pins: pins)
    }

    private func deliveries(_ connection: CommentLineCatcher) -> CommentDeliveries {
        CommentDeliveries(store: nil, connections: [.claude: connection], now: { 0 }, schedule: { _, work in work() })
    }

    func testATagIsTheAgentsNameAfterAnAtAtTheStartOfAWord() {
        XCTAssertEqual(CommentTarget.tagged("@Claude is this right?", agent: .claude), .claude)
        XCTAssertEqual(CommentTarget.tagged("Thanks (@CLAUDE).", agent: .claude), .claude)
        XCTAssertEqual(CommentTarget.tagged("ask @claude", agent: .claude), .claude)
        XCTAssertNil(CommentTarget.tagged("mail pete@claude.ai", agent: .claude))
        XCTAssertNil(CommentTarget.tagged("see @claude.ai", agent: .claude))
        XCTAssertNil(CommentTarget.tagged("@Claudette", agent: .claude))
        XCTAssertNil(CommentTarget.tagged("@Codex look", agent: .claude))
        XCTAssertEqual(CommentTarget.tagged("@Codex look", agent: nil), .codex)
        XCTAssertNil(CommentTarget.tagged("no one", agent: nil))
    }

    func testABareAtTagsTheAgentAtTheStartOrTheEndOfAComment() {
        XCTAssertEqual(CommentTarget.tagged("@ make this wider", agent: .claude), .claude)
        XCTAssertEqual(CommentTarget.tagged("make this wider @\n", agent: .codex), .codex)
        XCTAssertEqual(CommentTarget.tagged("@", agent: .claude), .claude)
        XCTAssertNil(CommentTarget.tagged("wraps @ 390px", agent: .claude))
        XCTAssertNil(CommentTarget.tagged("blurry at @2x", agent: .claude))
        XCTAssertNil(CommentTarget.tagged("@2x is blurry", agent: .claude))
        XCTAssertNil(CommentTarget.tagged("@ make this wider", agent: nil))
    }

    func testEveryTagInACommentIsFoundWhereItStands() {
        func tagged(_ words: String, _ agent: AgentClient? = .claude) -> [String] {
            CommentTarget.tags(in: words, agent: agent).map { (words as NSString).substring(with: $0.range) + " at \($0.range.location)" }
        }
        XCTAssertEqual(tagged("👍🏽 ask @claude, then @"), ["@claude at 9", "@ at 23"])
        XCTAssertEqual(tagged("@ wraps @ 390px"), ["@ at 0"])
        XCTAssertEqual(tagged("@Claude or @Codex", nil), ["@Claude at 0", "@Codex at 11"])
    }

    func testAnAtThatTagsTheAgentCompletesToItsNameWhileOnlyItsStartIsTyped() {
        func rest(_ words: String, at caret: Int? = nil, _ agent: AgentClient? = .claude) -> String? {
            CommentTarget.completion(in: words, at: caret ?? (words as NSString).length, agent: agent)?.rest
        }
        XCTAssertEqual(rest("@"), "Claude")
        XCTAssertEqual(rest("@CL"), "aude")
        XCTAssertEqual(rest("fix this @", .codex), "Codex")
        XCTAssertEqual(rest("@ fix this", at: 1), "Claude")
        XCTAssertNil(rest("@claude"))
        XCTAssertNil(rest("@2"))
        XCTAssertNil(rest("pete@"))
        XCTAssertNil(rest("@ "))
        XCTAssertNil(rest("wraps @ 390px", at: 7))
        XCTAssertNil(rest("@", nil))
    }

    func testAPinIsSharedOnceAnAgentCommentedOnItOrALineTookOneOfItsComments() {
        let id = UUID()
        XCTAssertFalse(CommentTarget.isShared(pin([Pin.Comment(text: "Too tight")], id: id), shared: []))
        XCTAssertTrue(CommentTarget.isShared(pin([Pin.Comment(text: "Too tight")], id: id), shared: [id]))
        let answered = Pin.Comment(text: "Fixed", agent: true, agentName: "claude", session: claude, at: Date())
        XCTAssertTrue(CommentTarget.isShared(pin([answered], id: id), shared: []))
    }

    func testACommentOnADraftPinWaitsATaggedOneTakesItAlongAndThePinThenStaysShared() throws {
        let connection = CommentLineCatcher()
        let deliveries = deliveries(connection)
        let id = UUID()
        let draft = Pin.Comment(text: "Too tight"), tagged = Pin.Comment(text: "@Claude which font is this?"), later = Pin.Comment(text: "And the size")
        let first = pin([draft], id: id), second = pin([draft, tagged], id: id), third = pin([draft, tagged, later], id: id)
        deliveries.update(on: file, from: [], to: drawing([first]), running: running, last: claude, grace: 0)
        XCTAssertNil(deliveries.shown(comment: draft.id, on: file))
        XCTAssertTrue(connection.lines.isEmpty)

        deliveries.update(on: file, from: [first], to: drawing([second]), running: running, last: claude, grace: 0)
        runTheMainQueue()
        XCTAssertEqual(connection.lines.count, 1)
        let line = try XCTUnwrap(connection.lines.first)
        XCTAssertTrue(line.hasPrefix("From the user: Pin 1: Too tight. Pin 1: @Claude which font is this? [From Vignette"), line)

        deliveries.update(on: file, from: [second], to: drawing([third]), running: running, last: claude, grace: 0)
        runTheMainQueue()
        XCTAssertEqual(connection.lines.count, 2)
        XCTAssertEqual(deliveries.heard([third], on: file, by: claude), [draft.id, tagged.id, later.id])
    }

    func testDeletingATaggedCommentInTheWaitTakesBackTheDraftsItTookAlong() {
        var timers: [@MainActor @Sendable () -> Void] = []
        let connection = CommentLineCatcher()
        let deliveries = CommentDeliveries(store: nil, connections: [.claude: connection], now: { 0 }, schedule: { _, work in timers.append(work) })
        let id = UUID()
        let draft = Pin.Comment(text: "Too tight"), tagged = Pin.Comment(text: "@Claude which font is this?")
        let first = pin([draft], id: id), second = pin([draft, tagged], id: id)
        deliveries.update(on: file, from: [], to: drawing([first]), running: running, last: claude, grace: 3)
        deliveries.update(on: file, from: [first], to: drawing([second]), running: running, last: claude, grace: 3)
        XCTAssertEqual(deliveries.shown(comment: draft.id, on: file)?.state, .sending)

        deliveries.update(on: file, from: [second], to: drawing([first]), running: running, last: claude, grace: 3)
        for fire in timers { fire() }
        runTheMainQueue()
        XCTAssertTrue(connection.lines.isEmpty)
        XCTAssertNil(deliveries.shown(comment: draft.id, on: file))
        XCTAssertEqual(deliveries.tag(for: first, on: file, running: running, last: claude), .claude)
    }

    func testUndoingTheEditThatAddedATagInTheWaitTakesTheCommentAndItsDraftsBack() {
        var timers: [@MainActor @Sendable () -> Void] = []
        let connection = CommentLineCatcher()
        let deliveries = CommentDeliveries(store: nil, connections: [.claude: connection], now: { 0 }, schedule: { _, work in timers.append(work) })
        let id = UUID()
        let draft = Pin.Comment(text: "Too tight"), plain = Pin.Comment(text: "And the font")
        var tagged = plain
        tagged.text = "And the font @Claude"
        let first = pin([draft, plain], id: id), second = pin([draft, tagged], id: id)
        deliveries.update(on: file, from: [], to: drawing([first]), running: running, last: claude, grace: 3)
        deliveries.update(on: file, from: [first], to: drawing([second]), running: running, last: claude, grace: 3)
        XCTAssertEqual(deliveries.shown(comment: draft.id, on: file)?.state, .sending)

        deliveries.update(on: file, from: [second], to: drawing([first]), running: running, last: claude, grace: 3)
        for fire in timers { fire() }
        runTheMainQueue()
        XCTAssertTrue(connection.lines.isEmpty)
        XCTAssertNil(deliveries.shown(comment: draft.id, on: file))
        XCTAssertNil(deliveries.shown(comment: plain.id, on: file))
        XCTAssertEqual(deliveries.tag(for: first, on: file, running: running, last: claude), .claude)
    }

    func testDeletingATaggedCommentInTheWaitTakesBackAPostThatCameAfterIt() {
        var timers: [@MainActor @Sendable () -> Void] = []
        let connection = CommentLineCatcher()
        let deliveries = CommentDeliveries(store: nil, connections: [.claude: connection], now: { 0 }, schedule: { _, work in timers.append(work) })
        let id = UUID()
        let tagged = Pin.Comment(text: "@Claude which font is this?"), later = Pin.Comment(text: "And the size")
        let first = pin([tagged], id: id), second = pin([tagged, later], id: id), third = pin([later], id: id)
        deliveries.update(on: file, from: [], to: drawing([first]), running: running, last: claude, grace: 3)
        deliveries.update(on: file, from: [first], to: drawing([second]), running: running, last: claude, grace: 3)
        XCTAssertEqual(deliveries.shown(comment: later.id, on: file)?.state, .sending)

        deliveries.update(on: file, from: [second], to: drawing([third]), running: running, last: claude, grace: 3)
        for fire in timers { fire() }
        runTheMainQueue()
        XCTAssertTrue(connection.lines.isEmpty)
        XCTAssertNil(deliveries.shown(comment: later.id, on: file))
        XCTAssertEqual(deliveries.tag(for: third, on: file, running: running, last: claude), .claude)
    }

    func testSendCarriesTheNewWordsOfACommentEditedWhileItsSessionWasNotRunning() {
        let connection = CommentLineCatcher()
        let deliveries = deliveries(connection)
        let id = UUID()
        let posted = Pin.Comment(text: "@Claude too tight")
        let edited = Pin.Comment(id: posted.id, text: "@Claude too tight, and the wrong font")
        deliveries.update(on: file, from: [], to: drawing([pin([posted], id: id)]), running: running, last: claude, grace: 0)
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
        deliveries.update(on: file, from: [], to: drawing([pin([posted], id: id)]), running: running, last: claude, grace: 0)
        deliveries.update(on: file, from: [pin([posted], id: id)], to: drawing([pin([edited], id: id)]), running: running, last: claude, grace: 0)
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
        deliveries.update(on: file, from: [], to: drawing([pin([posted], id: id)]), running: running, last: claude, grace: 0)
        deliveries.update(on: file, from: [pin([posted], id: id)], to: drawing([pin([], id: id)]), running: running, last: claude, grace: 0)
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
        deliveries.update(on: file, from: [], to: drawing([pin([posted], id: id)]), running: running, last: claude, grace: 0)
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
            deliveries.update(on: file, from: [original], to: drawing(deleted), running: running, last: claude, grace: 3)
            deliveries.update(on: file, from: deleted, to: drawing([original]), running: running, last: claude, grace: 3)
            for fire in timers { fire() }
            runTheMainQueue()
            XCTAssertTrue(connection.lines.isEmpty)
            XCTAssertNil(deliveries.shown(comment: asked.id, on: file))
        }
    }

    func testThePlaceholderOffersTheTagOnlyOnADraftPin() {
        let deliveries = deliveries(CommentLineCatcher())
        let draft = pin([Pin.Comment(text: "Too tight")], id: UUID())
        XCTAssertEqual(deliveries.tag(for: draft, on: file, running: running, last: claude), .claude)
        XCTAssertEqual(deliveries.tag(for: draft, on: file, running: [], last: claude), .claude)
        XCTAssertNil(deliveries.tag(for: draft, on: file, running: running, last: nil))
        let answered = Pin.Comment(text: "Fixed", agent: true, agentName: "claude", session: claude, at: Date())
        let shared = pin([answered], id: UUID())
        XCTAssertNil(deliveries.tag(for: shared, on: file, running: running, last: claude))
        XCTAssertEqual(deliveries.agent(for: shared, on: file, running: running, last: claude), .claude, "though an @ still tags the agent there")
        XCTAssertNil(deliveries.agent(for: draft, on: file, running: running, last: nil))
    }

    func testAddingTheTagWhileEditingADraftPostsIt() throws {
        let connection = CommentLineCatcher()
        let deliveries = deliveries(connection)
        let id = UUID()
        let draft = Pin.Comment(text: "Too tight")
        var edited = draft
        edited.text = "Too tight @claude"
        deliveries.update(on: file, from: [], to: drawing([pin([draft], id: id)]), running: running, last: claude, grace: 0)
        deliveries.update(on: file, from: [pin([draft], id: id)], to: drawing([pin([edited], id: id)]), running: running, last: claude, grace: 0)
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
        deliveries.update(on: file, from: [first], to: drawing([second]), running: running, last: claude, grace: 0)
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
        deliveries.update(on: file, from: [], to: drawing([pin([mention], id: UUID())]), running: running, last: claude, grace: 0)
        runTheMainQueue()
        XCTAssertTrue(connection.lines.isEmpty)
        XCTAssertNil(deliveries.shown(comment: mention.id, on: file))
    }
}
