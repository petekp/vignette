import Foundation

extension ScreenshotRequests {
    /// The agent answered `request` with a reply Vignette kept, whether or not its card is up yet.
    func hasReply(to request: String) -> Bool {
        replies.values.contains { $0.requestID == request && $0.stage != .failed && $0.stage != .cancelled }
    }

    /// The session a reply card's request went to, and when Vignette accepted the reply: one of the
    /// screenshot's exchanges (`CommentTarget.last`).
    func replyExchange(of url: URL) -> CommentTarget.Exchange? {
        guard let origin = replyOrigin(of: url) else { return nil }
        let url = url.standardizedFileURL
        let reply = replies.values.filter { $0.stage == .published && $0.publishedURL == url }.max { ($0.accepted ?? .distantPast) < ($1.accepted ?? .distantPast) }
        return CommentTarget.Exchange(session: origin.address, at: reply?.accepted)
    }
}
