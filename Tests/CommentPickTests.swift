import XCTest

@MainActor
final class CommentPickTests: XCTestCase {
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

    private let picked = AgentAddress.claudeSession("6d1f0a52-0000-4000-8000-000000000002")
    private var claudeOnBar: TagSession { TagSession(address: claude, names: ["vignette"]) }
    private var pickedOnBar: TagSession { TagSession(address: picked, names: ["checkout"]) }
    private var both: [AgentDestination] { running + [AgentDestination(id: picked.id, name: "checkout", address: picked)] }

    func testATagOnADraftPinGoesToTheSessionOnTheBarAndNowhereWithNone() {
        for (words, onBar, expected) in [("@checkout which font is this?", pickedOnBar, [picked]), ("@ which font is this?", claudeOnBar, [claude]),
                                         ("@Claude which font is this?", nil, [])] as [(String, TagSession?, [AgentAddress])] {
            let connection = CommentLineCatcher()
            let deliveries = deliveries(connection)
            let tagged = pin([Pin.Comment(text: words)], id: UUID())
            deliveries.update(on: file, from: [], to: drawing([tagged]), running: both, last: claude, onBar: onBar, grace: 0)
            runTheMainQueue()
            XCTAssertEqual(connection.recipients, expected, words)
            XCTAssertEqual(deliveries.shown(comment: tagged.comments[0].id, on: file)?.state, expected.isEmpty ? .failed : .sent)
            XCTAssertEqual(deliveries.shown(comment: tagged.comments[0].id, on: file)?.session, onBar)
        }
    }

    func testAPickOfAnotherKindOfAgentMakesItsNameTheTagAndLeavesTheOldNameToThePinsOwnAgent() {
        let codex = AgentAddress.codexThread(uuid: "6d1f0a52-0000-4000-8000-000000000003")
        let sessions = running + [AgentDestination(id: codex.id, name: "checkout", address: codex)]
        let toClaude = CommentLineCatcher(), toCodex = CommentLineCatcher(.codex)
        let deliveries = CommentDeliveries(store: nil, connections: [.claude: toClaude, .codex: toCodex], now: { 0 }, schedule: { _, work in work() })
        let draft = pin([Pin.Comment(text: "Too tight")], id: UUID())
        let answered = pin([Pin.Comment(text: "Fixed", agent: true, agentName: "claude", session: claude, at: Date())], id: UUID())
        let onBar = TagSession(address: codex, names: ["checkout"])
        XCTAssertEqual(deliveries.tagSession(for: answered, isDraft: false, on: file, running: sessions, last: claude, picked: codex, onBar: onBar), onBar)

        func post(_ words: String, on pin: Pin) {
            let posted = self.pin(pin.comments + [Pin.Comment(text: words)], id: pin.id)
            deliveries.update(on: file, from: [pin], to: drawing([posted]), running: sessions, last: claude, picked: codex, onBar: onBar, grace: 0)
            runTheMainQueue()
        }
        post("@Claude and here", on: draft)
        XCTAssertTrue(toClaude.lines.isEmpty)
        XCTAssertTrue(toCodex.lines.isEmpty)
        post("@Claude and here", on: answered)
        XCTAssertEqual(toClaude.recipients, [claude])
        XCTAssertTrue(toCodex.lines.isEmpty)
        post("@Codex and here", on: answered)
        post("@Codex and here", on: draft)
        XCTAssertEqual(toClaude.lines.count, 1)
        XCTAssertEqual(toCodex.recipients, [codex, codex])
    }

    func testWhatFollowsATaggedCommentStaysWithItsSessionWhenTheBarMovesUntilTheScreenshotIsSentElsewhere() {
        let connection = CommentLineCatcher()
        let deliveries = deliveries(connection)
        let id = UUID()
        let tagged = Pin.Comment(text: "@Claude which font is this?"), later = Pin.Comment(text: "And the size")
        var edited = tagged
        edited.text = "Which font is this?"
        var resolved = pin([edited, later], id: id)
        resolved.resolved = Pin.Resolution(agent: false, at: Date())
        let steps = [[], [pin([tagged], id: id)], [pin([tagged, later], id: id)], [pin([edited, later], id: id)], [resolved]]
        for (index, step) in steps.dropFirst().enumerated() {
            deliveries.update(on: file, from: steps[index], to: drawing(step), running: both, last: claude, onBar: index == 0 ? pickedOnBar : claudeOnBar, grace: 0)
            runTheMainQueue()
        }
        XCTAssertEqual(connection.recipients, [picked, picked, picked, picked])

        let more = pin([edited, later, Pin.Comment(text: "And the weight")], id: id)
        deliveries.update(on: file, from: [resolved], to: drawing([more]), running: running, last: claude, grace: 0)
        runTheMainQueue()
        XCTAssertEqual(connection.lines.count, 4, "the tagged session ended, and the one on the bar was not tagged")

        deliveries.sendCarried([more], on: file, request: "r", to: running[0])
        let after = pin(more.comments + [Pin.Comment(text: "And the color")], id: id)
        deliveries.update(on: file, from: [more], to: drawing([after]), running: both, last: claude, grace: 0)
        runTheMainQueue()
        XCTAssertEqual(connection.recipients.last, claude)
        XCTAssertEqual(connection.lines.count, 5)
    }

    func testASendThatNeverArrivedLeavesAPinWithItsPickedSessionAndIsNoSendOfItsComments() {
        let connection = CommentLineCatcher()
        let deliveries = deliveries(connection)
        deliveries.sendArrived = { _ in false }
        let id = UUID()
        let tagged = Pin.Comment(text: "@Claude which font is this?"), later = Pin.Comment(text: "And the size")
        let start = pin([tagged], id: id), more = pin([tagged, later], id: id)
        deliveries.update(on: file, from: [], to: drawing([start]), running: both, last: claude, onBar: pickedOnBar, grace: 0)
        runTheMainQueue()
        deliveries.sendCarried([start], on: file, request: "r", to: running[0])
        deliveries.update(on: file, from: [start], to: drawing([more]), running: both, last: claude, grace: 0)
        runTheMainQueue()
        XCTAssertEqual(connection.recipients, [picked, picked])

        let refused = pin([Pin.Comment(text: "@Claude and here")], id: UUID())
        deliveries.sendCarried([refused], on: file, request: "s", to: running[0])
        deliveries.update(on: file, from: [], to: drawing([refused]), running: both, last: claude, onBar: pickedOnBar, grace: 0)
        runTheMainQueue()
        XCTAssertEqual(connection.recipients, [picked, picked, picked])
    }

    func testOnAnAgentsPinOnlyTheTaggedCommentGoesToThePickedSession() {
        let connection = CommentLineCatcher()
        let deliveries = deliveries(connection)
        let id = UUID()
        let answered = Pin.Comment(text: "Fixed", agent: true, agentName: "claude", session: claude, at: Date())
        let tagged = Pin.Comment(text: "@Claude is it?"), plain = Pin.Comment(text: "Thanks")
        var edited = tagged
        edited.text = "Is it?"
        let steps = [[pin([answered], id: id)], [pin([answered, tagged], id: id)], [pin([answered, tagged, plain], id: id)],
                     [pin([answered, edited, plain], id: id)], [pin([answered, plain], id: id)], [pin([answered, tagged, plain], id: id)]]
        for (index, step) in steps.dropFirst().enumerated() {
            deliveries.update(on: file, from: steps[index], to: drawing(step), running: both, last: claude, picked: picked, grace: 0)
            runTheMainQueue()
        }
        XCTAssertEqual(connection.recipients, [picked, claude, picked, picked, picked])
    }

    func testATaggedCommentWhosePickedSessionIsNotRunningIsNotSentToAnother() {
        let connection = CommentLineCatcher()
        let deliveries = deliveries(connection)
        let tagged = pin([Pin.Comment(text: "@Claude which font is this?")], id: UUID())
        let startable = AgentDestination(id: picked.id, name: "checkout", address: picked, start: .new(folder: "/tmp"))
        for sessions in [running, running + [startable]] {
            deliveries.update(on: file, from: [], to: drawing([tagged]), running: sessions, last: claude, picked: picked, grace: 0)
            runTheMainQueue()
            XCTAssertTrue(connection.lines.isEmpty)
            XCTAssertEqual(deliveries.shown(comment: tagged.comments[0].id, on: file)?.reason, CommentDeliveries.notRunningReason(.claude))
        }
    }

    func testACommentWaitingToGoKeepsItsSessionWhenAnotherIsPicked() {
        var timers: [@MainActor @Sendable () -> Void] = []
        let connection = CommentLineCatcher()
        let deliveries = CommentDeliveries(store: nil, connections: [.claude: connection], now: { 0 }, schedule: { _, work in timers.append(work) })
        let id = UUID()
        let first = Pin.Comment(text: "@Claude which font is this?"), second = Pin.Comment(text: "@Claude and the size?")
        var edited = first
        edited.text = "@Claude which typeface is this?"
        deliveries.update(on: file, from: [], to: drawing([pin([first], id: id)]), running: both, last: claude, onBar: claudeOnBar, grace: 3)
        deliveries.update(on: file, from: [pin([first], id: id)], to: drawing([pin([edited], id: id)]), running: both, last: claude, picked: picked, onBar: pickedOnBar, grace: 3)
        deliveries.update(on: file, from: [pin([edited], id: id)], to: drawing([pin([edited, second], id: id)]), running: both, last: claude, picked: picked, onBar: pickedOnBar, grace: 3)
        for fire in timers { fire() }
        runTheMainQueue()
        XCTAssertEqual(connection.recipients, [claude, picked])
        XCTAssertTrue(connection.lines[0].hasPrefix("From the user: Pin 1: @Claude which typeface is this? [From Vignette"), connection.lines[0])
        XCTAssertTrue(connection.lines[1].hasPrefix("From the user: Pin 1: @Claude and the size? [From Vignette"), connection.lines[1])
    }

    func testTakingBackATagOnACommentAnotherSessionHasSendsThePickedSessionNothing() {
        var timers: [@MainActor @Sendable () -> Void] = []
        let connection = CommentLineCatcher()
        let deliveries = CommentDeliveries(store: nil, connections: [.claude: connection], now: { 0 }, schedule: { _, work in timers.append(work) })
        func settle() {
            for fire in timers { fire() }
            timers = []
            runTheMainQueue()
        }
        let id = UUID()
        let answered = Pin.Comment(text: "Fixed", agent: true, agentName: "claude", session: claude, at: Date())
        let plain = Pin.Comment(text: "Not quite")
        var tagged = plain
        tagged.text = "Not quite @claude"
        let start = pin([answered], id: id), had = pin([answered, plain], id: id), edited = pin([answered, tagged], id: id)
        deliveries.update(on: file, from: [start], to: drawing([had]), running: both, last: claude, grace: 3)
        settle()
        deliveries.update(on: file, from: [had], to: drawing([edited]), running: both, last: claude, picked: picked, grace: 3)
        deliveries.update(on: file, from: [edited], to: drawing([had]), running: both, last: claude, picked: picked, grace: 3)
        settle()
        XCTAssertEqual(connection.recipients, [claude])

        deliveries.update(on: file, from: [had], to: drawing([edited]), running: both, last: claude, picked: picked, grace: 3)
        settle()
        XCTAssertEqual(connection.recipients, [claude, picked])
        XCTAssertTrue(connection.lines[1].hasPrefix("From the user: Pin 1: Not quite @claude. [From Vignette"), connection.lines[1])
    }

    func testAnEditInTheWaitThatNamesThePickedSessionGoesThereInstead() {
        var timers: [@MainActor @Sendable () -> Void] = []
        let connection = CommentLineCatcher()
        let deliveries = CommentDeliveries(store: nil, connections: [.claude: connection], now: { 0 }, schedule: { _, work in timers.append(work) })
        let id = UUID()
        let first = Pin.Comment(text: "@vignette which font is this?")
        var edited = first
        edited.text = "@checkout which font is this?"
        deliveries.update(on: file, from: [], to: drawing([pin([first], id: id)]), running: both, last: claude, onBar: claudeOnBar, grace: 3)
        deliveries.update(on: file, from: [pin([first], id: id)], to: drawing([pin([edited], id: id)]), running: both, last: claude,
                          picked: picked, onBar: pickedOnBar, grace: 3)
        for fire in timers { fire() }
        runTheMainQueue()
        XCTAssertEqual(connection.recipients, [picked])
        XCTAssertEqual(deliveries.shown(comment: first.id, on: file)?.session, pickedOnBar)
    }

    private func lines(_ steps: [[Pin]], onBar: [TagSession?], wait: TimeInterval) -> [String] {
        var timers: [@MainActor @Sendable () -> Void] = []
        let connection = CommentLineCatcher()
        let deliveries = CommentDeliveries(store: nil, connections: [.claude: connection], now: { 0 }, schedule: { _, work in timers.append(work) })
        for index in steps.indices.dropFirst() {
            deliveries.update(on: file, from: steps[index - 1], to: drawing(steps[index]), running: both, last: nil,
                              onBar: onBar[index - 1], grace: wait)
            runTheMainQueue()
        }
        for fire in timers { fire() }
        runTheMainQueue()
        return connection.lines.compactMap { $0.components(separatedBy: " [From Vignette").first }
    }

    func testADraftOnASharedPinWhoseNewTagIsTakenBackInTheWaitIsADraftAgain() {
        var timers: [@MainActor @Sendable () -> Void] = []
        let connection = CommentLineCatcher()
        let deliveries = CommentDeliveries(store: nil, connections: [.claude: connection], now: { 0 }, schedule: { _, work in timers.append(work) })
        let id = UUID()
        let draft = Pin.Comment(text: "Too tight"), other = Pin.Comment(text: "Too dark"), asked = Pin.Comment(text: "@ which font is this?")
        var tagged = draft, otherTagged = other
        tagged.text = "Too tight @"
        otherTagged.text = "Too dark @"
        let steps = [[draft, other], [draft, other, asked], [draft, otherTagged, asked], [tagged, otherTagged, asked], [draft, otherTagged, asked]]
            .map { [pin($0, id: id)] }
        for index in steps.indices.dropFirst() {
            deliveries.update(on: file, from: steps[index - 1], to: drawing(steps[index]), running: both, last: nil, onBar: claudeOnBar,
                              grace: index == 1 ? 0 : 3)
            runTheMainQueue()
        }
        for fire in timers { fire() }
        runTheMainQueue()
        XCTAssertEqual(connection.lines.count, 2)
        XCTAssertTrue(connection.lines[1].hasPrefix("From the user: Pin 1: Too dark @ [From Vignette"), connection.lines[1])
        XCTAssertNil(deliveries.shown(comment: draft.id, on: file))
    }

    func testAResolvePostedWithTheFirstTaggedCommentGoesWithIt() {
        let id = UUID()
        let draft = Pin.Comment(text: "Too tight")
        var resolved = pin([draft, Pin.Comment(text: "@ is this done?")], id: id)
        resolved.resolved = Pin.Resolution(agent: false, at: Date())
        XCTAssertEqual(lines([[pin([draft], id: id)], [resolved]], onBar: [claudeOnBar], wait: 3),
                       ["From the user: Pin 1: @ is this done? Pin 1: resolved."])
    }

    func testUndoBringsBackADeletedDraftAsADraftThoughItsWordsTagTheSessionNowOnTheBar() {
        let id = UUID()
        let written = [pin([Pin.Comment(text: "@ which font is this?")], id: id)]
        XCTAssertEqual(lines([[], written, [], written], onBar: [nil, nil, claudeOnBar], wait: 0), [])
    }

    func testOnlyTheTaggedCommentOfAPinPastedWithSeveralGoes() {
        let pasted = pin([Pin.Comment(text: "@ which font is this?"), Pin.Comment(text: "And the size")], id: UUID())
        XCTAssertEqual(lines([[], [pasted]], onBar: [claudeOnBar], wait: 3), ["From the user: Pin 1: @ which font is this?"])
    }
}
