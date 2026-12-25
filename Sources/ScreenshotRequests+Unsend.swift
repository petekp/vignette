import Foundation

// MARK: Don't send

extension ScreenshotRequests {
    /// Don't send, on `file`'s card or by URL: takes back the send the card shows. Every send of
    /// `file` still in its grace is cancelled, since the card shows only the newest and an older one
    /// would go out unseen. A line a session's queue holds is taken out only when it is the send the
    /// card's tab names (`queuedSend(of:)`) and no send in its grace is newer, so the line of an
    /// earlier send, to this session or another, stays. Answers the requests it cancelled or is taking
    /// back, and nothing when none was waiting: the session has the line already, or there was no send.
    @discardableResult
    func unsend(file: ScreenshotKey) -> [Record] {
        let waiting = sends(of: file).filter { grace(of: $0.id) != nil }
        let cancelled = cancelInGrace(waiting.map(\.id))
        guard let queued = queuedRequest(of: file), waiting.allSatisfy({ $0.created < queued.created }),
              let withdrawing = withdraw(queued.id) else { return cancelled }
        return cancelled + [withdrawing]
    }

    /// Don't send on one send, a live ink note's: cancels it in its grace, or takes its line out of
    /// the session's queue.
    @discardableResult
    func unsend(request id: String) -> Record? {
        cancelInGrace([id]).first ?? withdraw(id)
    }

    /// Cancels every send of `file` still in its grace, and leaves the lines a session's queue holds.
    @discardableResult
    func cancelSendsInGrace(of file: ScreenshotKey) -> [Record] {
        cancelInGrace(requestsInGrace.filter { requests[$0].map(sourceKey) == file })
    }

    /// The session the person picked by hand for words of `file` that have not arrived: a send taken
    /// back, failed or still in its grace, or one that may not have arrived. Nil once a send arrives.
    func unsentPick(of file: ScreenshotKey) -> AgentAddress? {
        pickRecord(of: file).flatMap { $0.status == .submitted ? nil : $0.handPick }
    }

    /// The person picked another session on `file`'s card, which replaces the pick of its last send. A
    /// card without one keeps none: a pick is kept from its first Send.
    func repick(_ file: ScreenshotKey, to pick: AgentAddress) {
        guard var record = pickRecord(of: file), record.handPick != pick else { return }
        record.handPick = pick
        store(record, orLog: "pick-not-recorded")
    }

    /// The deadline, in `now`'s clock, and length of a send still in its grace; nil once it was
    /// handed over, cancelled, or had none.
    func grace(of request: String) -> SendNotice.Grace? {
        sendGrace.wait(of: request).map { SendNotice.Grace(deadline: $0.deadline, length: $0.length) }
    }

    var requestsInGrace: [String] { Array(sendGrace.waiting.keys) }

    /// `arrived` reached its session, so the picks of the sends of its screenshot before it are over, and
    /// its own when it was cleared meanwhile. A later send's pick stays.
    func endPicks(before arrived: Record) {
        for var record in sends(of: sourceKey(of: arrived)) where record.handPick != nil && record.created <= arrived.created {
            guard record.id != arrived.id || record.status == .cleared else { continue }
            record.handPick = nil
            store(record, orLog: "pick-not-ended")
        }
    }

    private func pickRecord(of file: ScreenshotKey) -> Record? { sends(of: file).last { $0.handPick != nil } }

    /// Every request sent of `file`, oldest first.
    private func sends(of file: ScreenshotKey) -> [Record] {
        requests.values.filter { sourceKey(of: $0) == file }.sorted { $0.created < $1.created }
    }
}

extension ScreenshotRequests {
    /// The options each send of `file` picked on its card's question, oldest first, counting only
    /// the sends that reached their client: not one taken back, failed, or cleared before its client
    /// answered.
    func picks(of file: ScreenshotKey) -> [DecisionRail.Sent] {
        sends(of: file).compactMap { record in
            guard record.reachedClient == true, let picked = record.picked else { return nil }
            return DecisionRail.Sent(options: picked.options, at: record.created)
        }
    }
}
