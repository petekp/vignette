import XCTest
import os

final class AntigravityConnectionTests: XCTestCase {
    private let hub = AntigravityServer.Hub(pid: 4242, port: 49849, token: "token-1")

    private func temporaryFolder() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("antigravity-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func write(_ text: String, to url: URL, modified: Date? = nil) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try text.write(to: url, atomically: true, encoding: .utf8)
        if let modified { try FileManager.default.setAttributes([.modificationDate: modified], ofItemAtPath: url.path) }
    }

    private func hubFile(_ gemini: URL, port: Int) -> URL {
        AntigravityServer.hubFolder(in: gemini).appendingPathComponent("hub_\(port).json")
    }

    private static func conversation(_ id: String, title: String? = nil, summary: String? = nil, project: String? = nil,
                              parent: String? = nil, archived: Bool = false, runState: String = "RUN_STATE_IDLE") -> String {
        var metadata: [String: Any] = ["createTime": "2026-11-27T10:00:00.123456789Z"]
        if let project { metadata["projectId"] = project }
        if let parent { metadata["parentConversationId"] = parent }
        var annotations: [String: Any] = ["archived": archived]
        if let title { annotations["title"] = title }
        var state: [String: Any] = ["runState": runState, "updateTime": "2026-11-27T11:30:00Z"]
        if let summary { state["summary"] = summary }
        let object: [String: Any] = ["id": id, "metadata": metadata, "annotations": annotations, "state": state]
        return String(decoding: try! JSONSerialization.data(withJSONObject: object), as: UTF8.self)
    }

    private func connection(gemini: URL, appRuns: Bool = true,
                            answer: @escaping @Sendable (String, Data) -> AntigravityServer.Answer) -> AntigravityConnection {
        var connection = AntigravityConnection()
        connection.gemini = gemini
        connection.isRunning = { $0 == 4242 }
        connection.appIsRunning = { appRuns }
        connection.call = { _, method, body in answer(method, body) }
        connection.agentapi = { _ in AntigravityServer.Command(binary: "/bin/agentapi") }
        connection.run = { _, _, _, _ in (0, "", false) }
        return connection
    }

    private func runningHub() throws -> URL {
        let gemini = temporaryFolder()
        try write(#"{"pid":4242,"httpPort":49849,"httpsPort":49848,"lsVersion":"2.36","csrfToken":"token-1"}"#, to: hubFile(gemini, port: 49849))
        return gemini
    }

    private let destination = AgentDestination(id: "c1", name: "Fix the toolbar", address: .antigravityConversation("c1"))

    func testTheHubOfTheRunningServerIsFoundAndALeftoverOneIsSkipped() throws {
        let gemini = temporaryFolder()
        XCTAssertEqual(AntigravityServer.find(in: gemini, isRunning: { _ in true }), .none)
        try write(#"{"pid":1111,"httpPort":50001,"csrfToken":"old"}"#, to: hubFile(gemini, port: 50001), modified: Date())
        try write(#"{"pid":4242,"httpPort":49849,"csrfToken":"token-1"}"#, to: hubFile(gemini, port: 49849),
                  modified: Date(timeIntervalSinceNow: -60))
        XCTAssertEqual(AntigravityServer.find(in: gemini, isRunning: { $0 == 4242 }), .hub(hub))
        XCTAssertEqual(AntigravityServer.find(in: gemini, isRunning: { _ in false }), .none)
        XCTAssertEqual(AntigravityServer.find(in: gemini, isRunning: { _ in true }),
                       .hub(AntigravityServer.Hub(pid: 1111, port: 50001, token: "old")))
        XCTAssertEqual(AntigravityServer.find(in: nil, isRunning: { _ in true }), .none)
        let zero = temporaryFolder()
        try write(#"{"pid":0,"httpPort":50002,"csrfToken":"t"}"#, to: hubFile(zero, port: 50002))
        XCTAssertEqual(AntigravityServer.find(in: zero, isRunning: { _ in true }), .none)
    }

    func testAHubFileWhoseKeysChangedIsUnreadableAndNamesTheKeysNotTheirValues() throws {
        let gemini = temporaryFolder()
        try write(#"{"pid":4242,"port":49849,"token":"secret-value"}"#, to: hubFile(gemini, port: 49849))
        guard case .unreadable(let why) = AntigravityServer.find(in: gemini, isRunning: { _ in true }) else {
            return XCTFail("a running server's hub with renamed keys is not a closed app")
        }
        XCTAssertTrue(why.contains("pid,port,token"), why)
        XCTAssertFalse(why.contains("secret-value"), why)
    }

    func testATestLaunchReadsOnlyTheAntigravityFolderAndAgentapiItNames() throws {
        let home = URL(fileURLWithPath: "/Users/someone")
        let test = ["VIGNETTE_SETTINGS": "/tmp/s.json"]
        XCTAssertEqual(AntigravityServer.geminiHome(environment: [:], home: home), home.appendingPathComponent(".gemini"))
        XCTAssertNil(AntigravityServer.geminiHome(environment: test, home: home))
        XCTAssertEqual(AntigravityServer.geminiHome(environment: test.merging(["VIGNETTE_ANTIGRAVITY_HOME": "/tmp/ag"]) { $1 }, home: home),
                       URL(fileURLWithPath: "/tmp/ag"))
        let gemini = home.appendingPathComponent(".gemini")
        XCTAssertEqual(AntigravityServer.agentapi(gemini: gemini, environment: [:], exists: { _ in true }),
                       AntigravityServer.Command(binary: gemini.appendingPathComponent("antigravity/bin/agentapi").path))
        XCTAssertNil(AntigravityServer.agentapi(gemini: gemini, environment: test, exists: { _ in true }))
        XCTAssertEqual(AntigravityServer.agentapi(gemini: gemini, environment: test.merging(["VIGNETTE_AGENTAPI": "/tmp/fake"]) { $1 },
                                                  exists: { _ in true }),
                       AntigravityServer.Command(binary: "/tmp/fake"))
    }

    func testTheListHoldsTopLevelConversationsNamedAndPlacedAsTheAppShowsThem() throws {
        let gemini = try runningHub()
        try write(#"{"id":"p1","name":"Vignette","projectResources":{"resources":[{"gitFolder":{"folderUri":"file:///Users/someone/Code/vignette","defaultBranch":"main"}}]}}"#,
                  to: AntigravityServer.projectsFolder(in: gemini).appendingPathComponent("p1.json"))
        let list = "{\"conversations\":[" + [
            Self.conversation("a", title: "Fix the toolbar", summary: "Toolbar work", project: "p1", runState: "RUN_STATE_RUNNING"),
            Self.conversation("b", summary: "Explain the zoom"),
            Self.conversation("c"),
            Self.conversation("old", title: "Archived", archived: true),
            Self.conversation("child", title: "Subagent", parent: "a"),
        ].joined(separator: ",") + "]}"
        let kept = Self.conversation("kept", title: "Older one", runState: "RUN_STATE_CANCELLING")
        let gets = OSAllocatedUnfairLock(initialState: [String]())
        let listed = connection(gemini: gemini) { method, body in
            if method == "ListConversations" { return .ok(Data(list.utf8)) }
            let id = (try? JSONSerialization.jsonObject(with: body) as? [String: Any])?["conversationId"] as? String ?? ""
            gets.withLock { $0.append(id) }
            return id == "kept" ? .ok(Data(kept.utf8)) : .refused(status: 404, body: "{}")
        }.destinations(including: ["a", "kept", "gone"])
        XCTAssertEqual(gets.withLock { $0 }, ["kept", "gone"])
        XCTAssertEqual(listed.map(\.id), ["a", "b", "c", "kept"])
        XCTAssertEqual(listed.map(\.name), ["Fix the toolbar", "Explain the zoom", "Antigravity c", "Older one"])
        XCTAssertEqual(listed.map(\.hasOwnName), [true, true, false, true])
        XCTAssertEqual(listed[0].detail, "Vignette")
        XCTAssertEqual(listed.map(\.turn), [.busy, .idle, .idle, .busy])
        XCTAssertEqual(listed[0].lastUsed, try Date.ISO8601FormatStyle().parse("2026-11-27T11:30:00Z"))
        XCTAssertEqual(listed[0].address, .antigravityConversation("a"))
    }

    func testNoRunningServerListsNothingAndAFailedListIsEmpty() throws {
        XCTAssertEqual(connection(gemini: temporaryFolder()) { _, _ in XCTFail("no hub, no call"); return .unreachable("") }
            .destinations().count, 0)
        XCTAssertEqual(connection(gemini: try runningHub()) { _, _ in .refused(status: 500, body: "") }.destinations().count, 0)
    }

    func testAListingTheServerDoesNotAnswerKeepsTheConversationsItLastRead() throws {
        let gemini = try runningHub()
        let list = "{\"conversations\":[" + Self.conversation("a", title: "Fix the toolbar", runState: "RUN_STATE_RUNNING") + "]}"
        let older = Self.conversation("older", title: "Older one")
        let listAnswer = OSAllocatedUnfairLock(initialState: AntigravityServer.Answer.ok(Data(list.utf8)))
        let getAnswer = OSAllocatedUnfairLock(initialState: AntigravityServer.Answer.ok(Data(older.utf8)))
        let gets = OSAllocatedUnfairLock(initialState: 0)
        let connection = connection(gemini: gemini) { method, _ in
            if method == "ListConversations" { return listAnswer.withLock { $0 } }
            gets.withLock { $0 += 1 }
            return getAnswer.withLock { $0 }
        }
        XCTAssertEqual(connection.destinations(including: ["older"]).map(\.id), ["a", "older"])

        getAnswer.withLock { $0 = .unreachable("no answer in 5 s") }
        XCTAssertEqual(connection.destinations(including: ["older"]).map(\.id), ["a", "older"], "a slow read by id")

        for failure in [AntigravityServer.Answer.unreachable("no answer in 5 s"), .refused(status: 503, body: "")] {
            listAnswer.withLock { $0 = failure }
            let before = gets.withLock { $0 }
            let copy = connection
            XCTAssertEqual(copy.destinations().map(\.id), ["a"])
            let kept = copy.destinations(including: ["older", "never read"])
            XCTAssertEqual(kept.map(\.id), ["a", "older"])
            XCTAssertEqual(kept.map(\.turn), [nil, nil], "an old run state is not shown")
            XCTAssertEqual(gets.withLock { $0 }, before, "a failed listing waits on no further call")
        }

        let newer = "{\"conversations\":[" + Self.conversation("b") + "]}"
        listAnswer.withLock { $0 = .ok(Data(newer.utf8)) }
        XCTAssertEqual(connection.destinations().map(\.id), ["b"])
        listAnswer.withLock { $0 = .unreachable("no answer in 5 s") }
        XCTAssertEqual(connection.destinations(including: ["a"]).map(\.id), ["b", "a"], "listed before, no longer among the last")

        listAnswer.withLock { $0 = .refused(status: 401, body: "bad token") }
        XCTAssertEqual(connection.destinations().count, 0, "a refusal asking again would repeat")

        listAnswer.withLock { $0 = .unreachable("no answer in 5 s") }
        var closed = connection
        closed.isRunning = { _ in false }
        XCTAssertEqual(closed.destinations().count, 0)
        XCTAssertEqual(connection.destinations().count, 0, "a closed app's conversations are not kept")
    }

    func testASendChecksTheConversationThenRunsAgentapiWithTheLineAsOneArgument() throws {
        let gemini = try runningHub()
        let calls = OSAllocatedUnfairLock(initialState: [String]())
        let ran = OSAllocatedUnfairLock(initialState: (binary: "", arguments: [String](), environment: [String: String]()))
        var sender = connection(gemini: gemini) { method, _ in
            calls.withLock { $0.append(method) }
            return .ok(Data(Self.conversation("c1", title: "Fix the toolbar").utf8))
        }
        sender.agentapi = { _ in AntigravityServer.Command(binary: "/Applications/Antigravity.app/ls", prefix: ["agentapi"]) }
        sender.run = { binary, arguments, _, environment in
            ran.withLock { $0 = (binary, arguments, environment) }
            return (0, "", false)
        }
        let line = ScreenshotRequests.userLine("Make it bigger", note: "From Vignette: \"a b.png\".")
        guard case .accepted(let detail, _) = sender.submit(line, to: destination) else { return XCTFail("a known conversation takes it") }
        XCTAssertEqual(detail, "conversation=c1")
        XCTAssertEqual(calls.withLock { $0 }, ["GetConversation"])
        let call = ran.withLock { $0 }
        XCTAssertEqual(call.binary, "/Applications/Antigravity.app/ls")
        XCTAssertEqual(call.arguments, ["agentapi", "send-message", "--title=From the user, through Vignette", "c1", line])
        XCTAssertEqual(call.environment, ["ANTIGRAVITY_LS_ADDRESS": "127.0.0.1:49849", "ANTIGRAVITY_CSRF_TOKEN": "token-1"])
    }

    func testASendSaysWhyOnTheCardWhenItCannotReachTheConversation() throws {
        let empty = temporaryFolder()
        let closedOutcome = connection(gemini: empty, appRuns: false) { _, _ in .unreachable("") }.submit("x", to: destination)
        guard case .destinationChanged(_, let closed) = closedOutcome else { return XCTFail("a closed app") }
        XCTAssertEqual(closed, AntigravityConnection.notRunning)
        let movedOutcome = connection(gemini: empty, appRuns: true) { _, _ in .unreachable("") }.submit("x", to: destination)
        guard case .notSubmitted(_, _, let moved) = movedOutcome else { return XCTFail("a running app with no hub file") }
        XCTAssertEqual(moved, AntigravityConnection.unreachable)
        let halfWritten = temporaryFolder()
        try write("{", to: hubFile(halfWritten, port: 50003))
        let leftoverOutcome = connection(gemini: halfWritten, appRuns: false) { _, _ in .unreachable("") }.submit("x", to: destination)
        guard case .destinationChanged(_, let leftover) = leftoverOutcome else {
            return XCTFail("a leftover hub file that is not JSON, with the app closed")
        }
        XCTAssertEqual(leftover, AntigravityConnection.notRunning)
        let brokenOutcome = connection(gemini: halfWritten, appRuns: true) { _, _ in .unreachable("") }.submit("x", to: destination)
        guard case .notSubmitted(_, _, let broken) = brokenOutcome else { return XCTFail("a hub file that is not JSON, with the app running") }
        XCTAssertEqual(broken, AntigravityConnection.unreachable)

        let gemini = try runningHub()
        let ran = OSAllocatedUnfairLock(initialState: false)
        func send(_ answer: AntigravityServer.Answer) -> SubmissionOutcome {
            var sender = connection(gemini: gemini) { _, _ in answer }
            sender.run = { _, _, _, _ in ran.withLock { $0 = true }; return (0, "", false) }
            return sender.submit("x", to: destination)
        }
        guard case .destinationChanged(_, let missing) = send(.refused(status: 404, body: #"{"code":"not_found"}"#)) else {
            return XCTFail("a conversation the server does not have")
        }
        XCTAssertEqual(missing, AntigravityConnection.notFound)
        guard case .destinationChanged(_, let archived) = send(.ok(Data(Self.conversation("c1", archived: true).utf8))) else {
            return XCTFail("an archived conversation")
        }
        XCTAssertEqual(archived, AntigravityConnection.archived)
        guard case .notSubmitted(_, _, let refused) = send(.refused(status: 401, body: "bad token")) else { return XCTFail("a refused check") }
        XCTAssertEqual(refused, AntigravityConnection.unreachable)
        guard case .notSubmitted(_, _, let moved404) = send(.refused(status: 404, body: "404 page not found")) else {
            return XCTFail("a route the server does not serve")
        }
        XCTAssertEqual(moved404, AntigravityConnection.unreachable)
        guard case .notSubmitted(_, _, let busy) = send(.refused(status: 503, body: "")) else { return XCTFail("a server error") }
        XCTAssertEqual(busy, AntigravityConnection.noAnswer)
        guard case .notSubmitted(_, _, let silent) = send(.unreachable("connection refused")) else { return XCTFail("a silent server") }
        XCTAssertEqual(silent, AntigravityConnection.noAnswer)
        XCTAssertFalse(ran.withLock { $0 }, "agentapi never runs for a conversation the check did not find")
    }

    func testAgentapiFailingOrTakingTooLongIsSaidOnTheCard() throws {
        let gemini = try runningHub()
        func send(_ result: (Int32, String, Bool)?) -> SubmissionOutcome {
            var sender = connection(gemini: gemini) { _, _ in .ok(Data(Self.conversation("c1").utf8)) }
            sender.run = { _, _, _, _ in result }
            return sender.submit("x", to: destination)
        }
        guard case .uncertain(_, let reason) = send((0, "", true)) else { return XCTFail("a send that timed out may have arrived") }
        XCTAssertEqual(reason, AntigravityConnection.unconfirmed)
        guard case .notSubmitted(_, let detail, _) = send((1, "error: invalid argument", false)) else { return XCTFail("a failed send") }
        XCTAssertTrue(detail.contains("invalid argument"), detail)
        guard case .notSubmitted(_, _, let none) = send(nil) else { return XCTFail("agentapi that did not run") }
        XCTAssertEqual(none, AntigravityConnection.notStarted)
        var noCommand = connection(gemini: gemini) { _, _ in .ok(Data(Self.conversation("c1").utf8)) }
        noCommand.agentapi = { _ in nil }
        guard case .notSubmitted(_, _, let missing) = noCommand.submit("x", to: destination) else { return XCTFail("no agentapi") }
        XCTAssertEqual(missing, AntigravityConnection.noCommand)
    }

    func testTheTurnIsTheConversationsRunState() throws {
        let gemini = try runningHub()
        XCTAssertEqual(connection(gemini: gemini) { _, _ in .ok(Data(Self.conversation("c1", runState: "RUN_STATE_RUNNING").utf8)) }
            .turn(of: destination), .busy)
        XCTAssertEqual(connection(gemini: gemini) { _, _ in .ok(Data(Self.conversation("c1").utf8)) }.turn(of: destination), .idle)
        XCTAssertNil(connection(gemini: gemini) { _, _ in .unreachable("") }.turn(of: destination))
    }

    func testSendReadsTheKeptConversationAndTheShownOneByIdEachOnce() {
        let kept = AgentDestination(id: "k", name: "k", address: .antigravityConversation("k"))
        XCTAssertEqual(SessionListing.readByID(kept: kept, cameFrom: (.antigravity, "s")), [.antigravity: ["k", "s"]])
        XCTAssertEqual(SessionListing.readByID(kept: kept, cameFrom: (.codex, "t")), [.antigravity: ["k"], .codex: ["t"]])
    }
}
