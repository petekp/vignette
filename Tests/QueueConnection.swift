import Foundation
import XCTest

final class Answers: @unchecked Sendable {
    private let lock = NSLock()
    private var outcomes: [SubmissionOutcome] = []
    func add(_ outcome: SubmissionOutcome) { lock.lock(); outcomes.append(outcome); lock.unlock() }
    var count: Int { lock.lock(); defer { lock.unlock() }; return outcomes.count }
    var last: SubmissionOutcome? { lock.lock(); defer { lock.unlock() }; return outcomes.last }

    func wait(for count: Int) async throws {
        for _ in 0..<300 where self.count < count { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertGreaterThanOrEqual(self.count, count, "no answer arrived")
    }
}

extension GraceEvents {
    func wait(for event: String) async throws {
        for _ in 0..<300 where !all.contains(event) { try await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertTrue(all.contains(event), "\(event) never happened: \(all)")
    }
}

final class QueueConnection: AgentConnection, @unchecked Sendable {
    let client = AgentClient.claude
    private let events: GraceEvents
    private let lock = NSLock()
    private var answer: SubmissionOutcome = .accepted(detail: "")
    private var queueState: QueuedLine.State = .held(.turnRunning)
    private var withdrawal: QueuedLine.Withdrawal = .removed

    init(events: GraceEvents) { self.events = events }

    var outcome: SubmissionOutcome {
        get { lock.lock(); defer { lock.unlock() }; return answer }
        set { lock.lock(); answer = newValue; lock.unlock() }
    }

    var state: QueuedLine.State {
        get { lock.lock(); defer { lock.unlock() }; return queueState }
        set { lock.lock(); queueState = newValue; lock.unlock() }
    }

    var withdrawn: QueuedLine.Withdrawal {
        get { lock.lock(); defer { lock.unlock() }; return withdrawal }
        set { lock.lock(); withdrawal = newValue; lock.unlock() }
    }

    func destinations() -> [AgentDestination] { [] }

    func submit(_ line: String, to destination: AgentDestination) -> SubmissionOutcome {
        events.add("submit")
        return outcome
    }

    func look(at line: QueuedLine, carrying text: String?) -> QueuedLine.State? {
        events.add("look \(line.id)")
        return state
    }

    func withdraw(_ line: QueuedLine) -> QueuedLine.Withdrawal {
        events.add("withdraw \(line.id)")
        return withdrawn
    }
}
