import XCTest
import os

final class CodexConnectionTests: XCTestCase {
    private func temporaryFolder() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("codex-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    func testAThreadIsNamedAsTheCodexAppNamesIt() {
        func name(_ name: String?, _ preview: String) -> String {
            CodexConnection.name(of: AppServer.Thread(id: "01a0ab02-0000", name: name, cwd: "/x", preview: preview))
        }
        XCTAssertEqual(name("Implement Plan: <task>Add a toolbar</task>", ""), "Implement Plan: Add a toolbar",
                       "a tag is taken out of a name")
        XCTAssertEqual(name(nil, "Review [notes.md](docs/notes.md).\n\n---\n\n### Then\n\n- fix **the** `outline`"),
                       "Review notes.md. Then fix the outline")
        XCTAssertEqual(name(nil, "# Context from my IDE setup:\n\n## Active file: a.swift\n\n## My request for Codex:\nMake it faster"),
                       "Make it faster")
        XCTAssertEqual(name(nil, "<environment_context>\n  <cwd>/Users/p/x</cwd>\n</environment_context>"),
                       "<environment_context> /Users/p/x </environment_context>",
                       "a tag's name has no underscore, so this one is text")
        let long = String(repeating: "word ", count: 30)
        XCTAssertEqual(name(nil, long), String(String(repeating: "word ", count: 16).dropLast()) + "…",
                       "cut to 79 characters and an ellipsis, without the space before it")
        XCTAssertEqual(name("", " \n "), "Codex 01a0ab02")
    }

    func testSendReadsTheKeptCodexThreadAndTheShownOneByIdEachOnce() {
        let kept = AgentDestination(id: "k", name: "k", address: .codexThread(uuid: "k"))
        XCTAssertEqual(SessionListing.readByID(kept: kept, cameFrom: (.codex, "s")), [.codex: ["k", "s"]])
        XCTAssertEqual(SessionListing.readByID(kept: kept, cameFrom: (.codex, "k")), [.codex: ["k"]])
        XCTAssertEqual(SessionListing.readByID(kept: kept, cameFrom: nil), [.codex: ["k"]])
        let claude = AgentDestination(id: "c", name: "c", address: .claudeSession("c"))
        XCTAssertEqual(SessionListing.readByID(kept: claude, cameFrom: (.codex, "s")), [.codex: ["s"]],
                       "Claude Code lists every session it runs")
        XCTAssertEqual(SessionListing.readByID(kept: nil, cameFrom: nil), [:])
        XCTAssertEqual(SessionListing.readByID(kept: nil, cameFrom: nil, last: .codexThread(uuid: "l"), unsentPick: .codexThread(uuid: "p")), [.codex: ["p", "l"]])
    }

    func testThreadsReadByIdJoinTheListingWhateverTheirAgeOnlyWhenTheStoreHasThem() {
        let listing = #"{"id":2,"result":{"data":[{"id":"a","name":"Recent","cwd":"/x","recencyAt":300}]}}"#
        let kept = #"{"id":3,"result":{"thread":{"id":"kept","name":"Older","cwd":"/z","recencyAt":2}}}"#
        let shown = #"{"id":4,"result":{"thread":{"id":"old","name":"Investigate appointments","cwd":"/y","recencyAt":1}}}"#
        var connection = CodexConnection()
        connection.binary = { "/bin/codex" }
        connection.converse = { _, _, _ in [listing, shown, kept] }
        XCTAssertEqual(connection.destinations(including: ["kept", "old"]).map(\.id), ["a", "kept", "old"])
        XCTAssertEqual(connection.destinations().map(\.id), ["a"], "without an id, no read is used")
        let refused = #"{"id":3,"error":{"code":-32600,"message":"thread not loaded: kept"}}"#
        connection.converse = { _, _, _ in [listing, refused, shown] }
        XCTAssertEqual(connection.destinations(including: ["kept", "old"]).map(\.id), ["a", "old"], "a refused read leaves the other")
        connection.converse = { _, _, _ in [listing, #"{"id":3,"result":{"thread":{"id":"a","cwd":"/x"}}}"#] }
        XCTAssertEqual(connection.destinations(including: ["a"]).map(\.id), ["a"], "a listed thread is listed once")
    }

    func testTheQueueCallIsOneArgvElementPerPart() {
        let thread = "01a0c176-bfab-7662-9ffb-a30cc3490835"
        XCTAssertEqual(CodexConnection.arguments(thread: thread, message: "look at \"a b.png\""),
                       ["queue", "--thread", thread, "--message", "look at \"a b.png\""])
    }

    func testAThreadTheServerDoesNotHaveIsTheDestinationHavingChanged() {
        let deleted = "Error: failed to queue session message: thread/queue/add failed: failed to read thread: invalid thread-store request: no rollout found for thread id 01a0fa10-0000-7000-8000-00000000dead (code -32603)"
        guard case .destinationChanged(_, let reason) = CodexConnection.failure(output: deleted, thread: "t") else {
            return XCTFail("a missing thread is not a retryable failure")
        }
        XCTAssertEqual(reason, "Codex can't find this thread. You can send it to another one.")
        guard case .destinationChanged = CodexConnection.failure(output: "failed to connect to ws://127.0.0.1:9", thread: "t") else {
            return XCTFail("an engine that cannot be reached is not a retryable failure")
        }
        let archived = "Error: failed to queue session message: thread/queue/add failed: session 01a1e7ce-4d16-77c1-9d80-f88df63cfeac is archived. Run `codex unarchive 01a1e7ce-4d16-77c1-9d80-f88df63cfeac` to unarchive it first. (code -32600)"
        guard case .destinationChanged(_, let unarchive) = CodexConnection.failure(output: archived, thread: "t") else {
            return XCTFail("an archived thread takes nothing until it is unarchived")
        }
        XCTAssertEqual(unarchive, "This thread is archived. You can unarchive it in Codex or send to another one.")
        guard case .notSubmitted = CodexConnection.failure(output: "Error: invalid message", thread: "t") else {
            return XCTFail("anything else definitely did not arrive")
        }
    }

    func testASendToAThreadNoEngineHasLoadedIsQueued() throws {
        let thread = "01a0c176-bfab-7662-9ffb-a30cc3490835"
        var connection = CodexConnection()
        connection.binary = { "/bin/codex" }
        connection.run = { _, _, _ in (0, "Queued message 7 for thread \(thread).", false) }
        connection.converse = { _, _, _ in [] }
        let destination = AgentDestination(id: thread, name: "t", address: .codexThread(uuid: thread))
        connection.isLoaded = { _ in false }
        guard case .queued(_, let reason, _) = connection.submit("look", to: destination) else {
            return XCTFail("a thread no engine has loaded only stores the message")
        }
        XCTAssertEqual(reason, "Codex reads this once you open the thread in Codex.")
        connection.isLoaded = { _ in true }
        guard case .accepted = connection.submit("look", to: destination) else { return XCTFail("a loaded thread takes it") }

        let home = temporaryFolder()
        XCTAssertFalse(CodexConnection.isLoaded(thread, codexHome: home))
        let locks = home.appendingPathComponent("thread-writer-locks")
        try FileManager.default.createDirectory(at: locks, withIntermediateDirectories: true)
        try Data().write(to: locks.appendingPathComponent("\(thread).lock"))
        XCTAssertTrue(CodexConnection.isLoaded(thread, codexHome: home))
    }

    func testAWatchedSendFindsTheThreadsRolloutBeforeTheLineGoesAndAFailedSendTakesTheLineBack() throws {
        let thread = "01a18b9f-6a44-7ad0-94b5-5e381edcb089"
        let rollout = temporaryFolder().appendingPathComponent("rollout-\(thread).jsonl")
        try FileManager.default.createDirectory(at: rollout.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((#"{"type":"session_meta","payload":{"id":"x"}}"# + "\n").utf8).write(to: rollout)
        let order = OSAllocatedUnfairLock(initialState: [String]())
        var connection = CodexConnection()
        connection.binary = { "/bin/codex" }
        connection.isLoaded = { _ in true }
        connection.converse = { _, arguments, requests in
            order.withLock { $0.append("\(arguments.joined(separator: " ")) \(requests.last ?? "")") }
            return [#"{"id":3,"result":{"thread":{"id":"\#(thread)","cwd":"/x","path":"\#(rollout.path)"}}}"#]
        }
        connection.run = { _, arguments, _ in
            order.withLock { $0.append(arguments[0]) }
            return (0, "Queued message 7 for thread \(thread).", false)
        }
        let destination = AgentDestination(id: thread, name: "t", address: .codexThread(uuid: thread))
        XCTAssertTrue(connection.reportsTurns)
        XCTAssertNil(connection.turn(of: destination), "no line has gone to the thread")

        guard case .accepted = connection.submit("unwatched", to: destination) else { return XCTFail("a loaded thread takes it") }
        XCTAssertEqual(order.withLock { $0 }, ["queue", #"app-server {"id":3,"method":"thread\/read","params":{"threadId":"\#(thread)"}}"#],
                       "a send nobody's note watches looks at the queue once the line is in it")
        XCTAssertNil(connection.turn(of: destination))

        order.withLock { $0 = [] }
        guard case .accepted = connection.submit("look", to: destination, watching: .turn) else { return XCTFail("a loaded thread takes it") }
        XCTAssertEqual(order.withLock { $0 },
                       [#"app-server {"id":3,"method":"thread\/read","params":{"threadId":"\#(thread)"}}"#, "queue"])
        XCTAssertEqual(connection.turn(of: destination), .waiting)

        connection.run = { _, _, _ in (1, "Error: invalid message", false) }
        guard case .notSubmitted = connection.submit("again", to: destination, watching: .turn) else { return XCTFail("the queue refused it") }
        XCTAssertEqual(connection.turn(of: destination), .waiting)
        let handle = try FileHandle(forWritingTo: rollout)
        try handle.seekToEnd()
        try handle.write(contentsOf: Data((#"{"type":"event_msg","payload":{"type":"task_started","turn_id":"b"}}"# + "\n"
            + #"{"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"look"}]}}"# + "\n").utf8))
        try handle.close()
        XCTAssertEqual(connection.turn(of: destination), .busy, "the refused line does not wait")
    }

    func testAPicksSendWatchesTheQueueAndTheTurnUntilItsLineIsTakenBack() throws {
        let thread = "01a18b9f-6a44-7ad0-94b5-5e381edcb089"
        let file = try rollout([RolloutLines.started])
        let destination = AgentDestination(id: thread, name: "t", address: .codexThread(uuid: thread))
        var connection = CodexConnection()
        connection.binary = { "/bin/codex" }
        connection.isLoaded = { _ in true }
        connection.run = { _, _, _ in (0, "Queued message 7 for thread \(thread).", false) }
        connection.converse = { _, _, _ in
            [#"{"id":2,"result":{"data":[{"id":"7","input":[]}],"nextCursor":null}}"#,
             #"{"id":3,"result":{"thread":{"id":"\#(thread)","cwd":"/x","path":"\#(file.path)"}}}"#]
        }
        guard case .queued(_, _, let line?) = connection.submit("look", to: destination, watching: .queueAndTurn) else {
            return XCTFail("a running turn holds the line, and its queue is watched")
        }
        XCTAssertEqual(connection.turn(of: destination), .waiting)
        connection.turns.removed(line)
        XCTAssertEqual(connection.turn(of: destination), .idle, "a line taken back starts no turn")
    }

    private func rollout(_ events: [String]) throws -> URL {
        let file = temporaryFolder().appendingPathComponent("rollout.jsonl")
        try FileManager.default.createDirectory(at: file.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data((events.joined(separator: "\n") + "\n").utf8).write(to: file)
        return file
    }

    func testASendCodexHoldsSaysWhyAndNamesItsLine() throws {
        let thread = "01a1e7b5-5855-7441-80ab-7a49ae2b5b8b"
        let line = QueuedLine(id: "01a1e7c0-000a", thread: thread)
        let destination = AgentDestination(id: thread, name: "t", address: .codexThread(uuid: thread))
        let asks = OSAllocatedUnfairLock(initialState: [[String]]())
        let answers = OSAllocatedUnfairLock(initialState: [String]())
        var connection = CodexConnection()
        connection.binary = { "/bin/codex" }
        connection.isLoaded = { _ in true }
        connection.run = { _, _, _ in (0, "Queued message \(line.id) for thread \(thread).", false) }
        connection.converse = { _, _, requests in
            asks.withLock { $0.append(requests) }
            return answers.withLock { $0 }
        }
        func answer(queue ids: [String], rollout: URL?) {
            let listed = ids.map { #"{"id":"\#($0)","input":[]}"# }.joined(separator: ",")
            var lines = [#"{"id":2,"result":{"data":[\#(listed)],"nextCursor":null}}"#]
            if let rollout { lines.append(#"{"id":3,"result":{"thread":{"id":"\#(thread)","cwd":"/x","path":"\#(rollout.path)"}}}"#) }
            answers.withLock { $0 = lines }
        }

        answer(queue: ["other", line.id], rollout: try rollout([RolloutLines.started]))
        guard case .queued(_, let running, let held) = connection.submit("look", to: destination) else { return XCTFail("a turn is running") }
        XCTAssertEqual(running, "Codex reads this when its current turn ends.")
        XCTAssertEqual(held, line)
        let look = try XCTUnwrap(asks.withLock { $0.last })
        XCTAssertTrue(look[0].contains(#""capabilities":{"experimentalApi":true}"#), look[0])
        XCTAssertEqual(look[2], #"{"id":2,"method":"thread\/queue\/list","params":{"limit":200,"threadId":"\#(thread)"}}"#)

        answer(queue: [line.id], rollout: try rollout([RolloutLines.started, RolloutLines.asked]))
        guard case .queued(_, let question, _) = connection.submit("look", to: destination) else { return XCTFail("a question is open") }
        XCTAssertEqual(question, "Codex reads this after you answer its question in Codex.")

        answer(queue: [line.id], rollout: try rollout([RolloutLines.started, RolloutLines.aborted]))
        guard case .queued(_, let stopped, _) = connection.submit("look", to: destination) else { return XCTFail("the turn was stopped") }
        XCTAssertEqual(stopped, "Codex stopped its last turn. You can resume the thread in Codex.")

        answer(queue: [line.id], rollout: try rollout([RolloutLines.started, RolloutLines.completed]))
        guard case .accepted(_, let idle) = connection.submit("look", to: destination) else { return XCTFail("an idle thread takes it") }
        XCTAssertEqual(idle, line, "an idle thread's line is still watched until the engine takes it")

        answer(queue: [], rollout: nil)
        guard case .accepted(_, let gone) = connection.submit("look", to: destination) else { return XCTFail("the engine took it") }
        XCTAssertNil(gone)

        let request = "6b1f0c2e-3c4d-4e5f-8a9b-0c1d2e3f4a5b"
        let history = try rollout([RolloutLines.started, #"{"type":"response_item","payload":{"type":"message","role":"user","content":[{"type":"input_text","text":"From Vignette: \"/requests/\#(request)/image.png\"."}]}}"#])
        answer(queue: ["other"], rollout: history)
        XCTAssertEqual(connection.look(at: line, carrying: request), .taken)
        XCTAssertEqual(connection.look(at: line, carrying: "0d9e8f7a-0000-4000-8000-000000000000"), .removed)
        XCTAssertEqual(connection.look(at: line, carrying: nil), .taken)

        answers.withLock { $0 = [#"{"id":2,"error":{"code":-32600,"message":"thread/queue/list requires experimentalApi capability"}}"#] }
        guard case .accepted(_, let unread) = connection.submit("look", to: destination) else { return XCTFail("a loaded thread takes it") }
        XCTAssertEqual(unread, line)
        connection.isLoaded = { _ in false }
        guard case .queued(_, let closed, let stillWatched) = connection.submit("look", to: destination) else { return XCTFail("nobody has it open") }
        XCTAssertEqual(closed, "Codex reads this once you open the thread in Codex.")
        XCTAssertEqual(stillWatched, line)

        let before = asks.withLock { $0.count }
        connection.run = { _, _, _ in (0, "", false) }
        guard case .queued(_, _, let unnamed) = connection.submit("look", to: destination) else { return XCTFail("nobody has it open") }
        XCTAssertNil(unnamed, "a CLI that names no line leaves nothing to watch")
        XCTAssertEqual(asks.withLock { $0.count }, before)
    }

    func testEveryListedThreadBecomesADestinationWithItsProject() {
        let answer = """
        {"id":2,"result":{"data":[\
        {"id":"01a0c14e-e536-7580-866c-c50622cecd9b","name":"Explore agent screenshot loop","cwd":"/Users/p/Code/vignette","status":{"type":"idle"}},\
        {"id":"01a0c28f-7c24-7a93-82e4-a7906de82cf4","name":"Open drawing","cwd":"/tmp/loop-test","recencyAt":1789970783,"status":{"type":"idle"}},\
        {"id":"01a0ab02-91c0-7000-8000-000000000000","name":null,"cwd":"/tmp/x","preview":"## Look at this\\nthe rest","status":{"type":"idle"}}]}}
        """
        var connection = CodexConnection()
        connection.binary = { "/bin/codex" }
        connection.converse = { _, _, _ in [answer] }

        let found = connection.destinations()
        XCTAssertEqual(found.map(\.name), ["Explore agent screenshot loop", "Open drawing", "Look at this the rest"],
                       "a thread with no name reads as its first message, its lines joined")
        XCTAssertEqual(found[1].detail, "loop-test", "the project is the session's own folder")
        XCTAssertEqual(found[1].address, .codexThread(uuid: "01a0c28f-7c24-7a93-82e4-a7906de82cf4"))
        XCTAssertEqual(found[1].lastUsed, Date(timeIntervalSince1970: 1789970783))
    }

    func testDiscoveryAsksAnAppServerItStarts() {
        var argv: [String] = []
        var connection = CodexConnection()
        connection.binary = { "/bin/codex" }
        connection.converse = { _, arguments, _ in argv = arguments; return [] }
        _ = connection.destinations()
        XCTAssertEqual(argv, ["app-server"])
    }

    func testWithNoCodexThereAreNoDestinationsAndNothingIsSpawned() {
        var asked = false
        var connection = CodexConnection()
        connection.binary = { nil }
        connection.converse = { _, _, _ in asked = true; return [] }

        XCTAssertTrue(connection.destinations().isEmpty)
        XCTAssertFalse(asked, "nothing is spawned when there is no binary to spawn")
    }
}
