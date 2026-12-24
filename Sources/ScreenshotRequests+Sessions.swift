import Foundation

extension ScreenshotRequests {
    /// The agent session a card came from, so Reply goes back to the same conversation: the
    /// request a reply answers, else the session a push or live ink recorded on the file.
    func origin(of url: URL) -> AgentDestination? {
        replyOrigin(of: url) ?? Agent.origin(of: url)
    }

    func replyOrigin(of url: URL) -> AgentDestination? {
        let url = url.standardizedFileURL
        let named = ReplyProtocol.replyID(fromFileName: url.lastPathComponent).flatMap { replies[$0] }
            .flatMap { $0.destination == nil || $0.publishedURL == url ? $0 : nil }
        guard let reply = named ?? replies.values.first(where: { $0.stage == .published && $0.publishedURL == url }),
              let request = requests[reply.requestID] else { return nil }
        return AgentDestination(id: request.destinationID, name: request.destinationName, address: request.address)
    }

    /// The reply whose file is at `url` and was not deleted. Only a renamed reply's file has a name
    /// that does not say which reply it is.
    func keptReply(at url: URL) -> Reply? {
        let named = ReplyProtocol.replyID(fromFileName: url.lastPathComponent).flatMap { replies[$0] }
        return ([named].compactMap { $0 } + replies.values.filter { $0.renamedTo != nil })
            .first { $0.stage == .published && !$0.deleted && $0.publishedURL == url }
    }

    /// For each session, when its newest request was handed to it. A request cancelled in its grace
    /// period never was, and a request cleared afterwards still was.
    func sendHistory() -> [String: Date] {
        var history: [String: Date] = [:]
        for record in requests.values {
            guard let handedOver = record.handedOver else { continue }
            if let known = history[record.destinationID], known >= handedOver { continue }
            history[record.destinationID] = handedOver
        }
        return history
    }
}
