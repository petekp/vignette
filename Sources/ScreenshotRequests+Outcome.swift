import Foundation

extension ScreenshotRequests {
    /// A send refused before the client was invoked, with what the person reads about it.
    struct Refusal: Error { let reason: String }

    /// Writes what the client answered into the request's record, and a send that reached the client
    /// on the screenshot, cleared since or not, and logs it. Answers the record.
    func recordOutcome(_ outcome: SubmissionOutcome, for id: String) -> Record? {
        awaitingAnswer.remove(id)
        guard var record = requests[id] else { return nil }
        if record.status != .cleared {
            switch outcome {
            case .accepted, .queued: record.status = .submitted
            case .uncertain: record.status = .uncertain
            case .notSubmitted, .destinationChanged: record.status = .failed
            }
            record.reachedClient = record.status == .failed ? nil : true
            record.detail = outcome.isAccepted ? "" : outcome.detail
            store(record, orLog: "submission-not-stored")
        }
        if outcome.isAccepted {
            Agent.record(sent: record.sent, on: sourceKey(of: record).url)
            endPicks(before: record)
        }
        switch outcome {
        case .accepted(let detail, _):
            Log.write("[send] ok \(id) \(record.destinationName) \(detail)")
        case .queued(let detail, _, _):
            Log.write("[send] queued \(id) \(record.destinationName) \(detail)")
        case .uncertain(let detail, _):
            Log.write("[send] uncertain \(id) \(record.destinationName) \(detail)")
        case .destinationChanged(let detail, _):
            Log.write("[send] error \(CommandError.noAgent.rawValue) \(id) \(detail)")
        case .notSubmitted(let code, let detail, _):
            Log.write("[send] error \(code.rawValue) \(id) \(detail)")
        }
        return record
    }
}
