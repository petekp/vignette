import Foundation

/// A send whose session has the line, as the editor says it above the picture (`SentLineView`).
struct SentMessage: Equatable {
    let client: AgentClient
    /// What the card called the session at Send.
    let title: String
    /// The picture came from the session it was sent to, so the send is a reply.
    let replied: Bool
    let at: Date
    /// The message on one line, as the session read it. Nil for a send without one, and once its
    /// request's record is gone.
    var words: String?
    /// The message as it was typed.
    var typed: String?
    var comments = 0

    /// "Sent to Ledger · 3 min ago · 2 comments".
    func heading(now: Date) -> String {
        let parts = [replied ? "Replied" : "Sent to \(title)", age(now: now),
                     comments == 0 ? nil : comments == 1 ? "1 comment" : "\(comments) comments"]
        return parts.compactMap { $0 }.joined(separator: " · ")
    }

    func age(now: Date) -> String { Self.age(since: at, now: now) }

    static func age(since date: Date, now: Date) -> String {
        let age = SessionMenu.Filer.age(since: date, now: now)
        return age == "now" ? "just now" : age
    }
}
