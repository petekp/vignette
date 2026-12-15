import Foundation

// MARK: What a comment delivery records and shows

extension CommentDeliveries {
    /// One line that went to a session, with the comments and pins it was about.
    struct Delivery: Codable, Equatable {
        let id: String
        /// The screenshot's path, as `ScreenshotKey` holds it. A rename moves it.
        var file: String
        let client: AgentClient
        let session: String
        let sessionName: String
        /// The comments whose words it carried.
        let comments: [UUID]
        /// The words it carried, by comment. Nil in a record written before deliveries kept them.
        let words: [UUID: String]?
        let pins: [UUID]
        let at: Date
        var status: Status
        /// What the comment says under its words: why it did not go, or why Codex still holds it.
        var reason: String?
        /// The line a Codex thread's queue holds, which the next launch watches again.
        var line: QueuedLine?

        var address: AgentAddress { AgentAddress(client: client, id: session) }
    }

    /// The comments on `pins` whose words now are the words `session` last got: the newest line to it
    /// that carried the comment, a failed one aside, is `sent` and carried these words. Send and Reply
    /// leave them out. A record without words counts as not heard, so Send carries the words again.
    func heard(_ pins: [Pin], on file: ScreenshotKey, by session: AgentAddress) -> Set<UUID> {
        let lines = deliveries.filter { $0.file == file.path && $0.address == session && $0.status != .failed }
        let told = pins.flatMap(\.comments).filter { comment in
            guard let newest = lines.last(where: { $0.comments.contains(comment.id) }), newest.status == .sent else { return false }
            return newest.words?[comment.id] == comment.text
        }
        return Set(told.map(\.id))
    }

    /// Each comment's deliveries on `file`, oldest first, as the `comments` command writes them.
    func report(on file: ScreenshotKey) -> [UUID: [[String: Any]]] {
        var report: [UUID: [[String: Any]]] = [:]
        for delivery in deliveries where delivery.file == file.path {
            for comment in delivery.comments {
                report[comment, default: []].append(["agent": delivery.client.rawValue, "session": delivery.session, "to": delivery.sessionName,
                                                     "at": Pin.Comment.written(delivery.at), "status": delivery.status.rawValue])
            }
        }
        return report
    }

    enum Status: String, Codable {
        /// Handed to the client, with no answer yet.
        case sending
        case sent
        /// In a Codex thread's queue.
        case queued
        /// The client did not say whether it took the line.
        case uncertain
        case failed
    }

    /// A comment that tagged `client` while no session of it was running, which did not go.
    struct Refusal: Equatable {
        var file: String
        let client: AgentClient
    }

    /// Why such a comment did not go (`docs/voice.md`).
    static func notRunningReason(_ client: AgentClient) -> String {
        "\(PinLiveComments.name(of: client))'s session isn't running. You can send it with the rest."
    }

    /// What a comment shows about its delivery (look A, `docs/voice.md`).
    struct Shown: Equatable {
        let state: Status
        let client: AgentClient
        let reason: String?
    }
}
