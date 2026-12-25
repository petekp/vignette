import XCTest

final class AppServerTests: XCTestCase {
    private let answer = #"""
    {"id":2,"result":{"data":[{"id":"01a0c28f-7c24-7a93-82e4-a7906de82cf4","name":"Open drawing","cwd":"/tmp/loop-test","recencyAt":1789970783,"preview":"Vignette request 08e8b73a: open the drawing","status":{"type":"notLoaded"}},{"id":"01a0c14e-e536-7580-866c-c50622cecd9b","name":"Explore agent screenshot loop","cwd":"/Users/p/Code/vignette","status":{"type":"idle"}}],"nextCursor":null}}
    """#

    func testTheThreadsInAnAnswerCarryTheirNameAndProject() {
        let threads = AppServer.threads(in: ["{\"method\":\"remoteControl/status/changed\"}", answer])
        XCTAssertEqual(threads.map(\.id), ["01a0c28f-7c24-7a93-82e4-a7906de82cf4",
                                          "01a0c14e-e536-7580-866c-c50622cecd9b"])
        XCTAssertEqual(threads[0].name, "Open drawing")
        XCTAssertEqual(threads[0].cwd, "/tmp/loop-test")
        XCTAssertEqual(threads[0].recencyAt, Date(timeIntervalSince1970: 1789970783))
        XCTAssertEqual(threads[0].preview, "Vignette request 08e8b73a: open the drawing")
    }

    func testEphemeralAndSubAgentThreadsAreLeftOut() {
        let listing = #"{"id":2,"result":{"data":[{"id":"a","cwd":"/x","ephemeral":true},{"id":"b","cwd":"/x","parentThreadId":"a"},{"id":"c","cwd":"/x","ephemeral":false,"parentThreadId":null}]}}"#
        XCTAssertEqual(AppServer.threads(in: [listing]).map(\.id), ["c"])
    }

    func testARepeatedThreadIsKeptOnceAndAnUnnamedOneSurvives() {
        let repeated = #"{"id":2,"result":{"data":[{"id":"a","name":null,"cwd":"/x","status":{"type":"idle"}},{"id":"a","name":null,"cwd":"/x","status":{"type":"idle"}}]}}"#
        let threads = AppServer.threads(in: [repeated])
        XCTAssertEqual(threads.map(\.id), ["a"])
        XCTAssertNil(threads[0].name)
    }

    func testNoisePassesThroughWithoutProducingThreads() {
        XCTAssertEqual(AppServer.threads(in: ["", "not json", #"{"id":1,"result":{"userAgent":"x"}}"#]), [])
    }

    func testTheDiscoveryRequestsAreTheHandshakeThenTheListing() {
        let requests = AppServer.discoveryRequests(limit: 7)
        XCTAssertEqual(requests.count, 3)
        XCTAssertTrue(requests[0].contains("\"method\":\"initialize\""))
        XCTAssertFalse(requests[1].contains("\"id\""), "initialized is a notification and is not waited for")
        XCTAssertTrue(requests[2].contains("\"limit\":7"))
        XCTAssertTrue(requests[2].contains("\"sortKey\":\"recency_at\""), "the threads asked for are the ones used last")
        XCTAssertTrue(requests[2].contains("\"useStateDbOnly\":true"), "a scan of every rollout took 3 s for a search")

        let reading = AppServer.discoveryRequests(limit: 7, reading: ["01a0f064-1706-76e2-8312-bebefa67f004", "01a1c6ad-0000-7000-8000-000000000001"])
        XCTAssertEqual(reading.count, 5)
        let reads = reading[3...].map { try? JSONSerialization.jsonObject(with: Data($0.utf8)) as? [String: Any] }
        XCTAssertEqual(reads.map { $0?["id"] as? Int }, [AppServer.readID, AppServer.readID + 1], "each read is answered under its own id")
        XCTAssertEqual(reads.map { $0?["method"] as? String }, ["thread/read", "thread/read"])
        XCTAssertEqual(reads.map { ($0?["params"] as? [String: Any])?["threadId"] as? String },
                       ["01a0f064-1706-76e2-8312-bebefa67f004", "01a1c6ad-0000-7000-8000-000000000001"])
    }

    func testTheReadIsApartFromTheListing() {
        let listing = #"{"id":2,"result":{"data":[{"id":"a","cwd":"/x","recencyAt":300}]}}"#
        let read = #"{"id":3,"result":{"thread":{"id":"old","name":"Investigate","cwd":"/y","recencyAt":1,"status":{"type":"notLoaded"}}}}"#
        XCTAssertEqual(AppServer.threads(in: [read, listing]).map(\.id), ["a"])
        XCTAssertEqual(AppServer.reads(of: ["old"], in: [read, listing]).map(\.id), ["old"])
        XCTAssertEqual(AppServer.reads(of: ["old"], in: [read]).first?.cwd, "/y")
        XCTAssertEqual(AppServer.reads(of: ["x"], in: [listing, #"{"id":3,"error":{"code":-32600,"message":"thread not loaded: x"}}"#]).count, 0)
        XCTAssertEqual(AppServer.reads(of: ["other"], in: [read]).count, 0, "a read that answered another thread finds none")
        XCTAssertEqual(AppServer.reads(of: ["s"], in: [#"{"id":3,"result":{"thread":{"id":"s","cwd":"/y","parentThreadId":"old"}}}"#]).count, 0,
                       "a sub-agent's thread is nobody's conversation")
    }

    func testAConversationEndsOnAnErrorAnswer() {
        let responder = """
        read line
        echo '{"id":1,"result":{}}'
        read line; read line; read line
        echo '{"id":2,"result":{"data":[]}}'
        echo '{"id":3,"error":{"code":-32602,"message":"unknown field"}}'
        exec sleep 30
        """
        let started = Date()
        let lines = AppServer.converse("/bin/sh", ["-c", responder],
                                       AppServer.discoveryRequests(reading: ["x"]), timeout: 20)
        XCTAssertLessThan(Date().timeIntervalSince(started), 15)
        XCTAssertEqual(lines.count, 3)
    }

    func testAConversationReturnsWhenItsAnswersHaveArrivedAndNotBefore() throws {
        let responder = """
        read line
        echo '{"id":1,"result":{}}'
        read line; read line
        echo '{"method":"notification/noise"}'
        echo '{"id":2,"result":{"data":[]}}'
        exec sleep 30
        """
        let started = Date()
        let lines = AppServer.converse("/bin/sh", ["-c", responder],
                                       AppServer.discoveryRequests(), timeout: 20)
        XCTAssertLessThan(Date().timeIntervalSince(started), 15, "it must not wait out the sleeping process")
        XCTAssertEqual(lines.count, 3, "every line is kept, notifications included")
        XCTAssertTrue(lines.last!.contains("\"id\":2"))
    }

    func testAConversationWithNoProcessIsEmpty() {
        XCTAssertEqual(AppServer.converse("/nonexistent/codex", [], AppServer.discoveryRequests()), [])
    }
}
