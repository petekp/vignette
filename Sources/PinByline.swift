import Foundation

/// Who wrote a comment or resolved a pin, and how long ago, in words.
enum PinByline {
    /// Who wrote `comment`: "You", or the agent's name, as "Claude".
    static func writer(_ comment: Pin.Comment?, capitalized: Bool) -> String {
        guard let comment, comment.agent else { return capitalized ? "You" : "you" }
        let name = comment.agentName ?? ""
        guard !name.trimmingCharacters(in: .whitespaces).isEmpty else { return capitalized ? "An agent" : "an agent" }
        return NoteBadge.label(for: name)
    }

    /// Who resolved a pin, as the middle of a sentence names them: "you", or the agent's name, as "Claude".
    static func resolver(_ resolution: Pin.Resolution) -> String {
        writer(Pin.Comment(text: "", agent: resolution.agent, agentName: resolution.agentName), capitalized: false)
    }

    /// How long before `now` `comment` was written, as "1 min. ago". Nil for a comment from a file that
    /// kept no time.
    static func ago(_ comment: Pin.Comment, now: Date) -> String? {
        ago(comment.at, now: now)
    }

    static func ago(_ date: Date?, now: Date) -> String? {
        date.map { formatter.localizedString(for: min($0, now), relativeTo: now) }
    }

    private static let formatter: RelativeDateTimeFormatter = {
        let formatter = RelativeDateTimeFormatter()
        formatter.unitsStyle = .abbreviated
        formatter.dateTimeStyle = .named
        return formatter
    }()
}
