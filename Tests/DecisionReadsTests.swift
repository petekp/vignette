import XCTest

final class DecisionReadsTests: XCTestCase {
    private final class TurnConnection: AgentConnection, @unchecked Sendable {
        let client: AgentClient
        let reportsTurns: Bool
        private let lock = NSLock()
        private var turns: [SessionTurn]

        init(_ client: AgentClient, turns: [SessionTurn], reportsTurns: Bool = true) {
            self.client = client
            self.turns = turns
            self.reportsTurns = reportsTurns
        }

        func destinations() -> [AgentDestination] { [] }
        func submit(_ line: String, to destination: AgentDestination) -> SubmissionOutcome { .accepted(detail: "") }
        func turn(of destination: AgentDestination) -> SessionTurn? {
            lock.withLock { turns.count > 1 ? turns.removeFirst() : turns.first }
        }
    }

    private let session = AgentDestination(id: "6d1f0a52-0000-4000-8000-000000000001", name: "vignette",
                                           address: .claudeSession("6d1f0a52-0000-4000-8000-000000000001"))

    @MainActor
    func testAnAnswerIsWorkedOnFromItsTurnsStartToItsEnd() async {
        let turns = DecisionTurns(connections: [.claude: TurnConnection(.claude, turns: [.waiting, .busy, .busy, .idle])], now: { 0 },
                                  schedule: { _, work in work() })
        var said: [Bool] = []
        let ended = expectation(description: "the turn ended")
        turns.onChange = { request in
            said.append(turns.isWorking(request))
            if said.count == 2 { ended.fulfill() }
        }
        turns.watch("one", in: session)
        XCTAssertFalse(turns.isWorking("one"))
        await fulfillment(of: [ended], timeout: 5)
        XCTAssertEqual(said, [true, false])
    }

    @MainActor
    func testARouteThatCannotTellIsNeverSaidToWork() {
        var looks = 0
        let turns = DecisionTurns(connections: [.claude: TurnConnection(.claude, turns: [.busy], reportsTurns: false)], now: { 0 },
                                  schedule: { _, _ in looks += 1 })
        turns.watch("one", in: session)
        XCTAssertEqual(looks, 0)
        XCTAssertFalse(turns.isWorking("one"))
    }

    @MainActor
    func testTheAnswerKeepsThePersonsWordsAsTypedAndAFollowUpIsNoAnswer() async throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString)
        defer { try? FileManager.default.removeItem(at: root) }
        let file = ScreenshotKey(asGiven: "Lifecycle.png")
        let requests = ScreenshotRequests(root: root, connections: [.claude: TurnConnection(.claude, turns: [.idle])])
        let decision = try Decision.parse(["id": "start", "prompt": "Where?", "kind": "single",
                                           "options": [["id": "map", "title": "Map"], ["id": "library", "title": "Library"]]], marks: 0).decision
        let picked = Decision.Picked([decision.questions[0].options[0]], of: decision.questions[0], in: decision)
        let answer = try requests.send(.drawing(png: Data([1])), source: file, to: session, message: "keep the row on top", instructions: "",
                                       picked: picked, typed: "keep the row\non top")
        let followUp = try requests.send(.drawing(png: Data([1])), source: file, to: session, message: "and make it blue", instructions: "")
        let reached = XCTNSPredicateExpectation(predicate: NSPredicate { _, _ in
            MainActor.assumeIsolated { [answer.id, followUp.id].allSatisfy { requests.requests[$0]?.reachedClient == true } }
        }, object: nil)
        await fulfillment(of: [reached], timeout: 3)
        let picks = requests.picks(of: file)
        XCTAssertEqual(picks.map(\.options), [["map"]])
        XCTAssertEqual(picks.first?.words, "keep the row\non top")
        XCTAssertEqual(requests.progress(of: file, since: answer.created) { $0 == answer.id }, .working(agent: "Claude Code"))
        XCTAssertNil(requests.progress(of: file, since: answer.created) { _ in false })
    }

    func testAnAgentsAnswerOnAPinIsNothingNewOfThePersons() {
        func drawing(_ comments: [Pin.Comment], x: CGFloat = 10) -> DecisionDrawing {
            DecisionDrawing(Drawing(key: "a.png", pixels: PixelSize(width: 100, height: 100), pointScale: 1, marks: [],
                                    pins: [Pin(id: pin, number: 1, place: .point(CGPoint(x: x, y: 20)), comments: comments)]))
        }
        let pin = UUID(), mine = Pin.Comment(text: "too much padding")
        XCTAssertEqual(drawing([mine]), drawing([mine, Pin.Comment(text: "fixed", agent: true, agentName: "Claude")]))
        XCTAssertNotEqual(drawing([mine]), drawing([mine, Pin.Comment(text: "here too")]))
        XCTAssertNotEqual(drawing([mine]), drawing([mine], x: 30))
    }
}
