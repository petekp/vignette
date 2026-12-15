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
        let pins: [UUID]
        let at: Date
        var status: Status
        /// What the comment says under its words: why it did not go, or why Codex still holds it.
        var reason: String?
        /// The line a Codex thread's queue holds, which the next launch watches again.
        var line: QueuedLine?

        var address: AgentAddress { AgentAddress(client: client, id: session) }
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
