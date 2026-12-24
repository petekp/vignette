import Foundation

/// The answers that came back from `ScreenshotRequests.releaseHeld`'s submissions, written by their queues.
final class SubmissionOutcomes: @unchecked Sendable {
    private let lock = NSLock()
    private var answers: [String: SubmissionOutcome] = [:]
    func set(_ id: String, _ outcome: SubmissionOutcome) { lock.lock(); answers[id] = outcome; lock.unlock() }
    var all: [String: SubmissionOutcome] { lock.lock(); defer { lock.unlock() }; return answers }
}
