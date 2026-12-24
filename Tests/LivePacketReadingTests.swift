import os
import XCTest

final class LivePacketReadingTests: XCTestCase {
    func testReadingsRunOneAtATimeAndTheThreadPoolStaysFree() async throws {
        let running = OSAllocatedUnfairLock(initialState: (now: 0, most: 0))
        let count = ProcessInfo.processInfo.activeProcessorCount * 2
        let done = try await withThrowingTaskGroup(of: Int.self) { group in
            for index in 0..<count {
                group.addTask {
                    try await LivePacket.reading { _ in
                        running.withLock { $0.now += 1; $0.most = max($0.most, $0.now) }
                        let needsThePool = DispatchSemaphore(value: 0)
                        Task.detached { needsThePool.signal() }
                        let ran = needsThePool.wait(timeout: .now() + 5)
                        running.withLock { $0.now -= 1 }
                        return ran == .success ? index : -1
                    }
                }
            }
            return try await group.reduce(into: Set<Int>()) { $0.insert($1) }
        }
        XCTAssertEqual(done, Set(0..<count))
        XCTAssertEqual(running.withLock { $0.most }, 1)
    }

    func testACancelledReadingNeverStarts() async throws {
        let (gate, started) = (DispatchSemaphore(value: 0), expectation(description: "the first reading runs"))
        let first = Task { try await LivePacket.reading { _ in started.fulfill(); gate.wait() } }
        await fulfillment(of: [started], timeout: 5)
        let ran = OSAllocatedUnfairLock(initialState: false)
        let second = Task { try await LivePacket.reading { _ in ran.withLock { $0 = true } } }
        second.cancel()
        gate.signal()
        try await first.value
        let result = await second.result
        XCTAssertThrowsError(try result.get()) { XCTAssertTrue($0 is CancellationError) }
        XCTAssertFalse(ran.withLock { $0 })
    }
}
