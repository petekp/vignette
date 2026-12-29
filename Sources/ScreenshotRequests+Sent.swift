import Foundation

// MARK: What the editor says was sent

extension ScreenshotRequests {
    /// Whether the session has `record`'s line and it can no longer be taken back. False for one that may
    /// not have arrived, and while the session's queue holds it.
    func hasLine(_ record: Record) -> Bool {
        record.arrived && record.detail.isEmpty && queueWatches[record.id] == nil
    }

    /// Whether `file` has a send to tell of, or one still on its way to being one. The editor asks as it
    /// opens a picture, so this reads one attribute and no record from disk.
    func hasSent(_ file: ScreenshotKey) -> Bool {
        Agent.sent(of: file.url) != nil || isOnItsWay(file)
    }

    private func isOnItsWay(_ file: ScreenshotKey) -> Bool {
        let going = Set(requestsInGrace).union(awaitingAnswer).union(queueWatches.keys)
        return going.contains { requests[$0].map(sourceKey(of:)) == file }
    }

    /// The sends of `file` whose sessions have them, newest first. None once an agent has pushed another
    /// picture over the file, which forgets its sends. When the records are gone, the file's own note of
    /// its last send is all there is.
    func sentMessages(of file: ScreenshotKey) -> [SentMessage] {
        guard let last = Agent.sent(of: file.url) else { return [] }
        let agent = Agent.of(file.url), origin = origin(of: file.url)?.address
        func replied(to address: AgentAddress) -> Bool { agent != nil && origin == address }
        let arrived = sends(of: file).reversed().filter(hasLine)
        guard !arrived.isEmpty || isOnItsWay(file) else {
            return [SentMessage(client: last.client, title: last.title, replied: replied(to: last.address), at: last.at)]
        }
        return arrived.map { record in
            SentMessage(client: record.address.client, title: record.cardTitle ?? record.destinationName, replied: replied(to: record.address),
                        at: record.created, words: record.message, typed: record.typed ?? record.message, comments: record.pins?.count ?? 0)
        }
    }

    /// Whether the message field's `words` are the ones the newest send of `file` carried, so they leave
    /// the field. Answers true once for a send: words put back in the field afterwards are a new message.
    /// `keepSettledFields` writes that down.
    func settleField(of file: ScreenshotKey, holding words: String) -> Bool {
        guard Agent.sent(of: file.url) != nil, let newest = sends(of: file).last, hasLine(newest),
              newest.fieldSettled != true, !settledFields.contains(newest.id) else { return false }
        settledFields.insert(newest.id)
        return newest.message != nil && newest.message == words.asOneLine
    }

    /// The field's words are stored, so the records can say which sends they no longer wait for.
    func keepSettledFields() {
        for id in settledFields {
            guard var record = requests[id] else { continue }
            record.fieldSettled = true
            store(record, orLog: "field-not-recorded")
        }
        settledFields = []
    }
}
