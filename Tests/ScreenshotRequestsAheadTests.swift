import XCTest

@MainActor
final class ScreenshotRequestsAheadTests: XCTestCase {
    private var root: URL!
    private var requests: ScreenshotRequests!
    private let source = ScreenshotKey(asGiven: "/tmp/Shot.png")
    private let session = AgentDestination(id: "s", name: "A session", address: .claudeSession("session-1"))
    private let picture = ScreenshotRequests.Picture.drawing(png: Data([1]))

    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("vignette-ahead-\(UUID().uuidString)/requests")
        requests = ScreenshotRequests(root: root)
    }

    override func tearDownWithError() throws {
        try? FileManager.default.removeItem(at: root.deletingLastPathComponent())
    }

    private func fill() throws -> [String] {
        try (0..<ScreenshotRequests.maxLiveRequests).map { _ in try requests.send(picture, source: source, to: session, grace: 60).id }
    }

    private func storeAhead(_ ids: [String]) -> [ScreenshotRequests.Refusal?] {
        var answers: [ScreenshotRequests.Refusal?] = []
        let done = expectation(description: "written")
        done.expectedFulfillmentCount = ids.count
        for id in ids {
            requests.storeAhead(picture, as: id, source: source, to: session, message: "Make it blue", cardTitle: "A session") {
                answers.append($0)
                done.fulfill()
            }
        }
        wait(for: [done], timeout: 10)
        return answers
    }

    private func status(_ id: String) -> ScreenshotRequests.Record.Status? {
        let record: ScreenshotRequests.Record? = requests.decode(recordFile(id))
        return record?.status
    }

    private func recordFile(_ id: String) -> URL {
        ReplyProtocol.requestDirectory(root: root, requestID: id).appendingPathComponent(ScreenshotRequests.recordFileName)
    }

    private func fileNumber(_ file: URL) throws -> Int {
        try XCTUnwrap(FileManager.default.attributesOfItem(atPath: file.path)[.systemFileNumber] as? Int)
    }

    private func send(_ id: String, from source: ScreenshotKey? = nil) throws -> ScreenshotRequests.Record {
        try requests.send(picture, as: id, source: source ?? self.source, to: session, message: "Make it blue", grace: 60, cardTitle: "A session",
                          isStored: true)
    }

    private func waitUntil(_ isDone: () -> Bool, line: UInt = #line) {
        for _ in 0..<200 where !isDone() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
        XCTAssertTrue(isDone(), line: line)
    }

    func testTheOldestRequestStaysOpenOnDiskUntilTheOneThatReplacesItIsStored() throws {
        let open = try fill(), id = ReplyProtocol.newID()
        XCTAssertEqual(storeAhead([id]).compactMap { $0 }.count, 0)
        XCTAssertEqual(status(open[0]), .prepared)
        let image = ReplyProtocol.requestDirectory(root: root, requestID: open[0]).appendingPathComponent("image.png")
        XCTAssertTrue(FileManager.default.fileExists(atPath: image.path))

        requests.discardAhead(id)
        XCTAssertEqual(status(open[0]), .prepared)
        XCTAssertNotNil(requests.grace(of: open[0]))

        _ = storeAhead([id])
        _ = try send(id)
        XCTAssertEqual(status(id), .prepared)
        XCTAssertEqual(status(open[0]), .cleared)
        XCTAssertEqual(status(open[1]), .prepared)
        waitUntil { !FileManager.default.fileExists(atPath: image.path) }
    }

    func testTwoRequestsWrittenAheadEachReplaceAnotherOneInWhicheverOrderTheyAreStored() throws {
        for reversed in [false, true] {
            try tearDownWithError()
            try setUpWithError()
            let open = try fill(), ids = [ReplyProtocol.newID(), ReplyProtocol.newID()]
            _ = storeAhead(ids)
            for id in reversed ? ids.reversed() : ids { _ = try send(id) }
            XCTAssertEqual(open.map(status).prefix(3), [.cleared, .cleared, .prepared])
            XCTAssertEqual(ids.map(status), [.prepared, .prepared])
            XCTAssertEqual(requests.openRequests.count, ScreenshotRequests.maxLiveRequests)
        }
    }

    func testTheOldestRequestIsClearedAsItIsWhenItChangedSinceTheOtherWasWritten() throws {
        let open = try fill(), id = ReplyProtocol.newID()
        _ = storeAhead([id])
        _ = requests.recordOutcome(.accepted(detail: "taken"), for: open[0])
        _ = try send(id)
        let relaunched = ScreenshotRequests(root: root)
        relaunched.load(clearingUnsent: false)
        XCTAssertEqual(relaunched.requests[open[0]]?.status, .cleared)
        XCTAssertEqual(relaunched.requests[open[0]]?.reachedClient, true)
    }

    func testTheRecordWrittenAheadIsTheOneThatClearsTheOldestRequest() throws {
        let open = try fill(), id = ReplyProtocol.newID()
        _ = requests.recordOutcome(.accepted(detail: "taken"), for: open[0])
        _ = storeAhead([id])
        let ahead = try fileNumber(root.appendingPathComponent("ahead/\(id).cleared.json"))
        _ = try send(id)
        XCTAssertEqual(status(open[0]), .cleared)
        XCTAssertEqual(try fileNumber(recordFile(open[0])), ahead)
    }

    func testTheOldestRequestsFolderDeletedByAnotherAppHoldsUpNoSend() throws {
        let open = try fill(), ids = [ReplyProtocol.newID(), ReplyProtocol.newID()]
        for (index, id) in ids.enumerated() {
            _ = storeAhead([id])
            try FileManager.default.removeItem(at: recordFile(open[index]).deletingLastPathComponent())
            _ = try send(id)
            XCTAssertEqual(status(id), .prepared)
            XCTAssertEqual(status(open[index]), .cleared)
            XCTAssertEqual(requests.openRequests.count, ScreenshotRequests.maxLiveRequests)
        }
    }

    func testARequestWhoseScreenshotWasRenamedSinceItWasWrittenNamesTheNewFile() throws {
        let id = ReplyProtocol.newID(), renamed = ScreenshotKey(asGiven: "/tmp/Renamed.png")
        _ = storeAhead([id])
        _ = try send(id, from: renamed)
        let relaunched = ScreenshotRequests(root: root)
        relaunched.load(clearingUnsent: false)
        XCTAssertEqual(relaunched.requests[id]?.sourceKey, renamed.path)
        XCTAssertEqual(relaunched.requests[id]?.message, "Make it blue")
    }

    func testARequestThatCannotBeWrittenIsRefusedAndClearsNothing() throws {
        let open = try fill(), id = ReplyProtocol.newID()
        try FileManager.default.createDirectory(at: root.appendingPathComponent("ahead"), withIntermediateDirectories: true)
        try FileManager.default.setAttributes([.posixPermissions: 0o500], ofItemAtPath: root.appendingPathComponent("ahead").path)
        XCTAssertEqual(storeAhead([id]).compactMap { $0 }.count, 1)
        try FileManager.default.setAttributes([.posixPermissions: 0o700], ofItemAtPath: root.appendingPathComponent("ahead").path)
        requests.discardAhead(id)
        XCTAssertNil(requests.requests[id])
        XCTAssertEqual(open.compactMap(status), Array(repeating: .prepared, count: open.count))
    }

    func testAFolderHalfDeletedByALaunchThatEndedIsNoRequestAtTheNext() throws {
        let id = try requests.send(picture, source: source, to: session, grace: 60).id
        let removed = root.appendingPathComponent("removed")
        try FileManager.default.createDirectory(at: removed, withIntermediateDirectories: true)
        try FileManager.default.moveItem(at: ReplyProtocol.requestDirectory(root: root, requestID: id), to: removed.appendingPathComponent(id))
        let relaunched = ScreenshotRequests(root: root)
        relaunched.load()
        XCTAssertEqual(relaunched.requests.count, 0)
        waitUntil { !FileManager.default.fileExists(atPath: removed.path) }
    }
}
