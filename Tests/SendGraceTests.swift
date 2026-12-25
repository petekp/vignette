import XCTest

final class SendGraceTests: XCTestCase {
    private var grace = SendGrace()

    private func send(_ request: String, line: String = "line", length: TimeInterval = 3,
                      at time: TimeInterval = 100) -> [SendGrace.Effect] {
        grace.handle(.sent(request: request, line: line, grace: length, at: time))
    }

    func testTheLineGoesOnceWhenTheDeadlineComes() {
        XCTAssertEqual(send("r", line: "the line"), [.arm(request: "r", after: 3)])
        XCTAssertEqual(grace.handle(.due(request: "r", at: 103)), [.submit(request: "r", line: "the line", waited: 3)])
        XCTAssertEqual(grace.handle(.due(request: "r", at: 103.5)), [])
        XCTAssertNil(grace.wait(of: "r"))
    }

    func testACancelledSendIsDiscardedAndItsTimerDoesNothing() {
        _ = send("r")
        XCTAssertEqual(grace.handle(.cancelled(requests: ["r"])), [.discard(request: "r")])
        XCTAssertEqual(grace.handle(.due(request: "r", at: 103)), [])
    }

    func testACancelAfterTheLineWentIsRefused() {
        _ = send("r")
        _ = grace.handle(.due(request: "r", at: 103))
        XCTAssertEqual(grace.handle(.cancelled(requests: ["r"])), [])
    }

    func testSendsAreIndependent() {
        _ = send("a", length: 3, at: 100)
        _ = send("b", length: 5, at: 101)
        XCTAssertEqual(grace.handle(.cancelled(requests: ["a"])), [.discard(request: "a")])
        XCTAssertEqual(grace.handle(.due(request: "b", at: 103)), [.arm(request: "b", after: 3)], "b waits until 106")
        XCTAssertEqual(grace.handle(.due(request: "b", at: 106)), [.submit(request: "b", line: "line", waited: 5)])
    }

    func testCancellingSeveralDiscardsThemInSendOrder() {
        _ = send("first", at: 100)
        _ = send("second", at: 101)
        _ = send("other")
        XCTAssertEqual(grace.handle(.cancelled(requests: ["second", "first"])), [.discard(request: "first"), .discard(request: "second")])
        XCTAssertNotNil(grace.wait(of: "other"))
    }

    func testNoGraceSubmitsAtOnceAndKeepsNothing() {
        XCTAssertEqual(send("r", length: 0), [.submit(request: "r", line: "line", waited: nil)])
        XCTAssertEqual(send("s", length: -1), [.submit(request: "s", line: "line", waited: nil)])
        XCTAssertTrue(grace.waiting.isEmpty)
    }

    func testATimerThatRunsEarlyArmsAgainForWhatIsLeft() {
        _ = send("r")
        XCTAssertEqual(grace.handle(.due(request: "r", at: 102.25)), [.arm(request: "r", after: 0.75)])
        XCTAssertNotNil(grace.wait(of: "r"))
    }

    func testAClearTakesAWaitingSendAndItsTimerDoesNothing() {
        _ = send("r")
        XCTAssertEqual(grace.handle(.cleared(request: "r")), [.dropped(request: "r")])
        XCTAssertEqual(grace.handle(.due(request: "r", at: 103)), [])
        XCTAssertEqual(grace.handle(.cleared(request: "r")), [])
    }

    func testQuitSubmitsEveryWaitInSendOrderOnce() {
        _ = send("a", line: "one")
        _ = send("b", line: "two")
        XCTAssertEqual(grace.handle(.quit), [.submit(request: "a", line: "one", waited: 3), .submit(request: "b", line: "two", waited: 3)])
        XCTAssertTrue(grace.waiting.isEmpty)
        XCTAssertEqual(grace.handle(.quit), [])
    }
}
