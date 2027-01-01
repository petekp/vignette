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
        /// The words it carried, by comment, and nil for a comment it said was deleted. Nil in a record
        /// written before deliveries kept words.
        let words: [UUID: String?]?
        let pins: [UUID]
        let at: Date
        var status: Status
        /// What the comment says under its words: why it did not go, or why Codex still holds it.
        var reason: String?
        /// The line a Codex thread's queue holds, which the next launch watches again.
        var line: QueuedLine?
        /// The Send or Reply request whose line carried these words. Nil for a live line.
        var request: String?
        /// The pins on which a comment tagged this session as the one on the bar, or the hand pick, and
        /// when. Nil in a Send's record, and in a line's written before a tag followed the pick.
        var picks: [Pin.ID: Date]?
        /// The names that tagged the session as the line went (`TagSession.names`), so its comments keep
        /// their highlight once it is renamed. Nil in a Send's record, and in one written before names.
        var names: [String]?

        var address: AgentAddress { AgentAddress(client: client, id: session) }
        var tagSession: TagSession { TagSession(address: address, names: names ?? []) }

        /// Whether it carried `comment`'s words, or said it was deleted.
        func carries(_ comment: UUID) -> Bool { comments.contains(comment) || words?[comment] != nil }

        /// Whether it carried `text` as `comment`'s words.
        func carried(_ text: String, for comment: UUID) -> Bool { words?[comment] == .some(.some(text)) }
    }

    /// The comments on `pins` whose words now are the words `session` last got: the newest live line to
    /// it about the comment, a failed one aside, is `sent` or going on its own now, and carried these words, and no kept Send or
    /// Reply to it carried other words, whenever it reached the session. Send and Reply leave them out. A
    /// record without words counts as not heard, and so do a Send's own words (ADR 0038).
    func heard(_ pins: [Pin], on file: ScreenshotKey, by session: AgentAddress) -> Set<UUID> {
        let lines = unfailedLines(on: file).filter { $0.address == session }
        let failed = Set(deliveries.filter { $0.status == .failed }.map(\.id))
        let sent = sends.filter { $0.file == file.path && $0.address == session && !failed.contains($0.id) }
        let told = pins.flatMap(\.comments).filter { comment in
            guard let newest = lines.last(where: { $0.carries(comment.id) }) else { return false }
            let ownLineIsGoing = newest.status == .sending && !joinedSend(newest)
            guard newest.status == .sent || ownLineIsGoing, newest.carried(comment.text, for: comment.id) else { return false }
            return !sent.contains { $0.carries(comment.id) && !$0.carried(comment.text, for: comment.id) }
        }
        return Set(told.map(\.id))
    }

    /// Whether `session` already has `text` as `comment`'s words: the newest record to it about the
    /// comment, a live line that did not fail or a Send or Reply, carried these words. An undo that
    /// brings back such a comment, deleted with no line saying so, is no new post. A Send that failed
    /// after its request was stored still counts, so the comment waits for the next Send.
    func sessionHas(_ text: String, for comment: UUID, on file: ScreenshotKey, session: AgentAddress) -> Bool {
        let records = (unfailedLines(on: file) + sends.filter { $0.file == file.path })
            .filter { $0.address == session && $0.carries(comment) }
        return records.max { $0.at < $1.at }?.carried(text, for: comment) == true
    }

    /// Keeps the words the line of Send's `request` carried in `pins`. Whether that line
    /// reached the session is Send's to track, so the record says `uncertain`.
    func remember(_ pins: [Pin], on file: ScreenshotKey, request: String, to destination: AgentDestination, savesLater: Bool) {
        let comments = pins.flatMap(\.comments)
        guard !comments.isEmpty else { return }
        sends.append(Delivery(id: request, file: file.path, client: destination.address.client, session: destination.address.id,
                              sessionName: destination.name, comments: comments.map(\.id),
                              words: Dictionary(comments.map { ($0.id, Optional($0.text)) }, uniquingKeysWith: { _, last in last }),
                              pins: pins.map(\.id), at: Date(), status: .uncertain, request: request))
        save(later: savesLater)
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

        init(_ outcome: SubmissionOutcome) {
            switch outcome {
            case .accepted: self = .sent
            case .queued: self = .queued
            case .uncertain: self = .uncertain
            case .notSubmitted, .destinationChanged: self = .failed
            }
        }
    }

    /// A comment that tagged `client` while no session it could go to was running, which did not go.
    struct Refusal: Equatable {
        var file: String
        let client: AgentClient
    }

    /// Why such a comment did not go (`docs/voice-live-comments.md`).
    static func notRunningReason(_ client: AgentClient) -> String {
        "\(PinLiveComments.name(of: client))'s session isn't running. You can send it with the rest."
    }

    /// What a comment shows about its delivery (`docs/voice-live-comments.md`).
    struct Shown: Equatable {
        let state: Status
        let client: AgentClient
        let reason: String?
        /// The session it went to, whose tags in its words are highlighted. Nil for one that did not go.
        var session: TagSession?
    }
}
