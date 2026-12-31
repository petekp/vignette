import XCTest

@MainActor
final class CommentDeliveryTests: XCTestCase {
    private let claude = AgentAddress.claudeSession("6d1f0a52-0000-4000-8000-000000000001")
    private let other = AgentAddress.claudeSession("6d1f0a52-0000-4000-8000-000000000002")

    private func pin(_ number: Int, _ comments: [Pin.Comment], resolved: Pin.Resolution? = nil, id: UUID = UUID()) -> Pin {
        Pin(id: id, number: number, place: .point(CGPoint(x: 10, y: 20)), comments: comments, resolved: resolved)
    }

    private func answer(_ text: String, from session: AgentAddress, at: Date = Date()) -> Pin.Comment {
        Pin.Comment(text: text, agent: true, agentName: "claude", session: session, at: at)
    }

    func testChangesInTheWaitMergeIntoTheWordsThatGo() {
        let pinID = UUID(), first = UUID(), second = UUID()
        var held = HeldChanges()
        held.add(.init(change: .posted(pin: pinID, comment: first, text: "Move it", reopens: false), number: 3, x: 0.42, y: 0.18))
        held.add(.init(change: .posted(pin: pinID, comment: second, text: "Typo", reopens: false), number: 3, x: 0.42, y: 0.18))
        held.add(.init(change: .edited(pin: pinID, comment: first, text: "Move it left"), number: 3, x: 0.42, y: 0.18))
        held.add(.init(change: .deleted(pin: pinID, comment: second, text: "Typo"), number: 3, x: 0.42, y: 0.18))
        XCTAssertEqual(held.comments, [first])
        let line = held.line(file: "/shots/Checkout.png")
        XCTAssertTrue(line.hasPrefix("From the user: Pin 3: Move it left. [From Vignette: comments on \"/shots/Checkout.png\". Pin 3 (id \(pinID.uuidString), comment \(first.uuidString)) at 42% across and 18% down."), line)

        var undone = HeldChanges()
        undone.add(.init(change: .resolved(pin: pinID), number: 3, x: 0, y: 0))
        undone.add(.init(change: .reopened(pin: pinID), number: 3, x: 0, y: 0))
        XCTAssertTrue(undone.isEmpty)

        var deletedTwice = HeldChanges()
        deletedTwice.add(.init(change: .deleted(pin: pinID, comment: first, text: "Move it"), number: 3, x: 0, y: 0))
        deletedTwice.add(.init(change: .posted(pin: pinID, comment: first, text: "Move it", reopens: false), number: 3, x: 0, y: 0))
        deletedTwice.add(.init(change: .deleted(pin: pinID, comment: first, text: "Move it"), number: 3, x: 0, y: 0))
        XCTAssertEqual(deletedTwice.items.map(\.change), [.deleted(pin: pinID, comment: first, text: "Move it")])
    }

    func testTheWorkingRowShowsForTheTurnThatStartsAfterTheLineWentIn() {
        var watch = CommentTurnWatch(since: 0)
        XCTAssertEqual(watch.look(.waiting, at: 1), .wait)
        XCTAssertEqual(watch.look(.idle, at: 2), .wait)
        XCTAssertEqual(watch.look(.busy, at: 3), .started)
        XCTAssertEqual(watch.look(.busy, at: 4), .wait)
        XCTAssertEqual(watch.look(.idle, at: 5), .ended)

        var quiet = CommentTurnWatch(since: 0)
        XCTAssertEqual(quiet.look(.idle, at: CommentTurnWatch.startWithin), .ended)
        XCTAssertFalse(quiet.working)
    }

    private func drawing(_ file: ScreenshotKey, pins: [Pin]) -> Drawing {
        Drawing(key: file.path, pixels: PixelSize(width: 100, height: 100), pointScale: 1, marks: [], pins: pins)
    }

    func testCommentsPostedInTheWaitGoAsOneLineAndADeletedOneNeverGoes() throws {
        var timers: [@MainActor @Sendable () -> Void] = []
        let connection = CommentLineCatcher()
        let deliveries = CommentDeliveries(store: nil, connections: [.claude: connection], now: { 0 }, schedule: { _, work in timers.append(work) })
        let file = ScreenshotKey(asGiven: "Checkout.png")
        let running = [AgentDestination(id: claude.id, name: "vignette", address: claude)]
        let asked = answer("Which one?", from: claude), kept = Pin.Comment(text: "Move it"), dropped = Pin.Comment(text: "Oops")
        let opened = pin(1, [asked])
        let first = pin(1, [asked, kept], id: opened.id)
        let both = pin(1, [asked, kept, dropped], id: opened.id)
        deliveries.update(on: file, from: [opened], to: drawing(file, pins: [first]), running: running, last: claude, grace: 3)
        deliveries.update(on: file, from: [first], to: drawing(file, pins: [both]), running: running, last: claude, grace: 3)
        deliveries.update(on: file, from: [both], to: drawing(file, pins: [first]), running: running, last: claude, grace: 3)
        XCTAssertEqual(deliveries.shown(comment: kept.id, on: file)?.state, .sending)
        XCTAssertNil(deliveries.shown(comment: dropped.id, on: file))
        XCTAssertEqual(timers.count, 1)
        try XCTUnwrap(timers.first)()
        runTheMainQueue()
        XCTAssertEqual(connection.lines.count, 1)
        XCTAssertTrue(try XCTUnwrap(connection.lines.first).hasPrefix("From the user: Pin 1: Move it. [From Vignette"))
        XCTAssertEqual(deliveries.shown(comment: kept.id, on: file), CommentDeliveries.Shown(state: .sent, client: .claude, reason: nil, session: TagSession(address: claude)))
    }

    func testAnAnswerFromAnotherSessionDoesNotRedirectAnEditOrLeaveADeletedPostPending() throws {
        let file = ScreenshotKey(asGiven: "Checkout.png")
        let running = [claude, other].map { AgentDestination(id: $0.id, name: "vignette", address: $0) }
        let original = pin(1, [answer("Where?", from: claude)])
        var posted = original
        let post = Pin.Comment(text: "To the left")
        posted.comments.append(post)
        var answered = posted
        answered.comments.append(answer("Which edge?", from: other))
        for deleting in [true, false] {
            var timers: [@MainActor @Sendable () -> Void] = []
            let connection = CommentLineCatcher()
            let deliveries = CommentDeliveries(store: nil, connections: [.claude: connection], schedule: { _, work in timers.append(work) })
            deliveries.update(on: file, from: [original], to: drawing(file, pins: [posted]), running: running, last: claude, grace: 3)
            deliveries.update(on: file, from: [posted], to: drawing(file, pins: [answered]), running: running, last: other, grace: 3)
            var final = answered
            if deleting { final.comments.remove(at: 1) } else { final.comments[1].text = "Inside the box" }
            deliveries.update(on: file, from: [answered], to: drawing(file, pins: [final]), running: running, last: other, grace: 3)
            XCTAssertEqual(timers.count, 1)
            for fire in timers { fire() }
            runTheMainQueue()
            if deleting {
                XCTAssertTrue(connection.lines.isEmpty)
                XCTAssertNil(deliveries.shown(comment: post.id, on: file))
            } else {
                XCTAssertEqual(connection.recipients, [claude])
                let line = try XCTUnwrap(connection.lines.first)
                XCTAssertTrue(line.hasPrefix("From the user: Pin 1: Inside the box. [From Vignette"))
                XCTAssertFalse(line.contains(post.text))
            }
        }
    }

    func testUndoingTheDeleteOfAnAgentsCommentOrItsPinInTheWaitSendsNothing() {
        let file = ScreenshotKey(asGiven: "Checkout.png")
        let running = [AgentDestination(id: claude.id, name: "vignette", address: claude)]
        let answered = answer("Moved it", from: claude)
        let original = pin(1, [answered])
        for deleted in [[pin(1, [], id: original.id)], []] {
            var timers: [@MainActor @Sendable () -> Void] = []
            let connection = CommentLineCatcher()
            let deliveries = CommentDeliveries(store: nil, connections: [.claude: connection], schedule: { _, work in timers.append(work) })
            deliveries.update(on: file, from: [original], to: drawing(file, pins: deleted), running: running, last: claude, grace: 3)
            deliveries.update(on: file, from: deleted, to: drawing(file, pins: [original]), running: running, last: claude, grace: 3)
            XCTAssertEqual(timers.count, 1)
            for fire in timers { fire() }
            runTheMainQueue()
            XCTAssertTrue(connection.lines.isEmpty)
            XCTAssertNil(deliveries.shown(comment: answered.id, on: file))
        }
    }

    func testAnUndoneDeletionTellsTheSessionOnlyWhatItDoesNotHave() {
        let file = ScreenshotKey(asGiven: "Checkout.png")
        let running = [AgentDestination(id: claude.id, name: "vignette", address: claude)]
        let answered = answer("Moved it", from: claude)
        let posted = Pin.Comment(text: "Too tight")
        let changed = Pin.Comment(id: posted.id, text: "Too loose")
        let start = pin(1, [answered])
        let had = pin(1, [answered, posted], id: start.id), edited = pin(1, [answered, changed], id: start.id)
        let cases: [(name: String, steps: [(pins: [Pin], waits: Bool)], lines: [String])] = [
            ("undone in the wait", [([start], false), ([had], true)], []),
            ("the pin's deletion undone in the wait", [([], false), ([had], true)], []),
            ("undone after it went", [([start], true), ([had], true)], ["Pin 1: deleted the comment \"Too tight\".", "Pin 1: Too tight."]),
            ("an edit in the wait, deleted and undone", [([edited], false), ([start], false), ([edited], true)], ["Pin 1's comment now reads: Too loose."]),
            ("an edit that went, deleted and undone", [([edited], true), ([start], false), ([edited], true)], ["Pin 1's comment now reads: Too loose."])
        ]
        for undo in cases {
            var timers: [@MainActor @Sendable () -> Void] = []
            let connection = CommentLineCatcher()
            let deliveries = CommentDeliveries(store: nil, connections: [.claude: connection], schedule: { _, work in timers.append(work) })
            var before = [start]
            for step in [([had], true)] + undo.steps {
                deliveries.update(on: file, from: before, to: drawing(file, pins: step.0), running: running, last: claude, grace: 3)
                before = step.0
                guard step.1 else { continue }
                for fire in timers { fire() }
                timers = []
                runTheMainQueue()
            }
            let said = connection.lines.compactMap { $0.components(separatedBy: " [From Vignette").first }
            XCTAssertEqual(said, (["Pin 1: Too tight."] + undo.lines).map { "From the user: " + $0 }, undo.name)
            XCTAssertEqual(deliveries.shown(comment: posted.id, on: file)?.state, .sent, undo.name)
        }
    }

    func testUndoingAnEditOfAnAgentsCommentInTheWaitSendsNothing() {
        let file = ScreenshotKey(asGiven: "Checkout.png")
        let running = [AgentDestination(id: claude.id, name: "vignette", address: claude)]
        let answered = answer("Moved it", from: claude)
        let original = pin(1, [answered])
        let edited = pin(1, [Pin.Comment(id: answered.id, text: "Moved it, but not far enough")], id: original.id)
        var timers: [@MainActor @Sendable () -> Void] = []
        let connection = CommentLineCatcher()
        let deliveries = CommentDeliveries(store: nil, connections: [.claude: connection], schedule: { _, work in timers.append(work) })
        deliveries.update(on: file, from: [original], to: drawing(file, pins: [edited]), running: running, last: claude, grace: 3)
        XCTAssertEqual(deliveries.shown(comment: answered.id, on: file)?.state, .sending)
        deliveries.update(on: file, from: [edited], to: drawing(file, pins: [original]), running: running, last: claude, grace: 3)
        XCTAssertEqual(timers.count, 1)
        for fire in timers { fire() }
        runTheMainQueue()
        XCTAssertTrue(connection.lines.isEmpty)
        XCTAssertNil(deliveries.shown(comment: answered.id, on: file))
    }

    func testALineTheSessionRefusedSaysWhyOnTheComment() {
        let connection = CommentLineCatcher(answer: .destinationChanged(detail: "gone", reason: ClaudeCodeConnection.closed))
        let deliveries = CommentDeliveries(store: nil, connections: [.claude: connection], now: { 0 }, schedule: { _, work in work() })
        let file = ScreenshotKey(asGiven: "Checkout.png")
        let comment = Pin.Comment(text: "Move it")
        let asked = pin(1, [answer("Which one?", from: claude)])
        let posted = pin(1, asked.comments + [comment], id: asked.id)
        let running = [AgentDestination(id: claude.id, name: "vignette", address: claude)]
        deliveries.update(on: file, from: [asked], to: drawing(file, pins: [posted]), running: running, last: claude, grace: 0)
        runTheMainQueue()
        XCTAssertEqual(deliveries.shown(comment: comment.id, on: file),
                       CommentDeliveries.Shown(state: .failed, client: .claude, reason: ClaudeCodeConnection.closed, session: TagSession(address: claude)))
        deliveries.update(on: file, from: [posted], to: drawing(file, pins: [asked]), running: running, last: claude, grace: 0)
        XCTAssertEqual(connection.lines.count, 1)
    }

    func testDeliveriesAreReadBackAfterARelaunchFollowARenameAndGoWithTheFile() throws {
        let store = FileManager.default.temporaryDirectory.appendingPathComponent("comment-deliveries-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: store) }
        let file = ScreenshotKey(asGiven: "Checkout.png")
        let comment = UUID()
        let going = CommentDeliveries.Delivery(id: "a", file: file.path, client: .claude, session: claude.id, sessionName: "vignette",
                                               comments: [comment], words: [comment: "Too tight"], pins: [UUID()], at: Date(), status: .sending)
        let told = Pin.Comment(text: "Move the date")
        let olderThanWords = CommentDeliveries.Delivery(id: "b", file: file.path, client: .claude, session: claude.id, sessionName: "vignette",
                                                        comments: [told.id], words: nil, pins: [UUID()], at: Date(), status: .sent)
        let kept = Pin.Comment(text: "Too loud")
        let withWords = CommentDeliveries.Delivery(id: "c", file: file.path, client: .claude, session: claude.id, sessionName: "vignette",
                                                   comments: [kept.id], words: [kept.id: kept.text], pins: [UUID()], at: Date(), status: .sent)
        let carried = UUID()
        let bySend = CommentDeliveries.Delivery(id: "r", file: file.path, client: .claude, session: claude.id, sessionName: "vignette",
                                                comments: [carried], words: [carried: "Too dark"], pins: [UUID()], at: Date(), status: .uncertain,
                                                request: "r")
        try JSONEncoder().encode([going, olderThanWords, withWords, bySend]).write(to: store)
        let deliveries = CommentDeliveries(store: store, connections: [:])
        XCTAssertNil(deliveries.shown(comment: carried, on: file))
        XCTAssertEqual(deliveries.sends.map(\.id), ["r"])
        XCTAssertEqual(deliveries.shown(comment: comment, on: file)?.state, .uncertain)
        XCTAssertEqual(deliveries.shown(comment: told.id, on: file)?.state, .sent)
        XCTAssertEqual(deliveries.heard([pin(1, [told, kept])], on: file, by: claude), [kept.id])
        deliveries.renamed([(from: file, to: ScreenshotKey(asGiven: "Total.png"))])
        XCTAssertEqual(CommentDeliveries(store: store, connections: [:]).shown(comment: comment, on: ScreenshotKey(asGiven: "Total.png"))?.state, .uncertain)
        XCTAssertEqual(CommentDeliveries(store: store, connections: [:]).sends.map(\.file), [ScreenshotKey(asGiven: "Total.png").path])
        deliveries.filesRemoved([ScreenshotKey(asGiven: "Total.png")])
        XCTAssertNil(CommentDeliveries(store: store, connections: [:]).shown(comment: comment, on: ScreenshotKey(asGiven: "Total.png")))
        XCTAssertEqual(CommentDeliveries(store: store, connections: [:]).sends, [])
    }

    func testALineCodexStillHeldIsWatchedAgainAfterARelaunchUntilTheThreadTakesIt() throws {
        let store = FileManager.default.temporaryDirectory.appendingPathComponent("comment-deliveries-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: store) }
        let file = ScreenshotKey(asGiven: "Checkout.png")
        let comment = UUID()
        let queued = CommentDeliveries.Delivery(id: "q", file: file.path, client: .codex, session: "thread", sessionName: "vignette",
                                                comments: [comment], words: [comment: "Too tight"], pins: [UUID()], at: Date(), status: .queued,
                                                reason: QueuedLine.Hold.stopped.reason, line: QueuedLine(id: "line-1", thread: "thread"))
        try JSONEncoder().encode([queued]).write(to: store)
        let thread = Taker()
        let deliveries = CommentDeliveries(store: store, connections: [.codex: thread], now: { 0 }, schedule: { _, work in work() })
        let settled = expectation(description: "the queue's answer reached the delivery")
        deliveries.changed = { _ in settled.fulfill() }
        wait(for: [settled], timeout: 10)
        XCTAssertEqual(thread.looked, ["line-1"])
        XCTAssertEqual(deliveries.shown(comment: comment, on: file), CommentDeliveries.Shown(state: .sent, client: .codex, reason: nil, session: queued.tagSession))
        XCTAssertEqual(CommentDeliveries(store: store, connections: [:]).shown(comment: comment, on: file)?.state, .sent)
    }
}

private final class Taker: AgentConnection, @unchecked Sendable {
    let client = AgentClient.codex
    private let lock = NSLock()
    private var lines: [String] = []

    var looked: [String] { lock.lock(); defer { lock.unlock() }; return lines }
    func destinations() -> [AgentDestination] { [] }
    func submit(_ line: String, to destination: AgentDestination) -> SubmissionOutcome { .accepted(detail: "") }

    func look(at line: QueuedLine, carrying text: String?) -> QueuedLine.State? {
        lock.lock(); lines.append(line.id); lock.unlock()
        return .taken
    }
}

final class CommentLineCatcher: AgentConnection, @unchecked Sendable {
    let client: AgentClient
    private let lock = NSLock()
    private var sent: [(recipient: AgentAddress, line: String)] = []
    private let answer: SubmissionOutcome

    init(_ client: AgentClient = .claude, answer: SubmissionOutcome = .accepted(detail: "")) {
        self.client = client
        self.answer = answer
    }

    var lines: [String] { lock.withLock { sent.map(\.line) } }
    var recipients: [AgentAddress] { lock.withLock { sent.map(\.recipient) } }
    func destinations() -> [AgentDestination] { [] }
    func submit(_ line: String, to destination: AgentDestination) -> SubmissionOutcome {
        lock.withLock { sent.append((destination.address, line)) }
        return answer
    }

    func submit(_ line: String, to destination: AgentDestination, watching: LineWatch,
                completion: @escaping @Sendable (SubmissionOutcome) -> Void) {
        completion(submit(line, to: destination))
    }
}
