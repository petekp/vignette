import Foundation

extension Decision {
    /// What the person picked, as a send carries it: in the line the session gets, and in the
    /// send's record, where the card reads what was sent.
    struct Picked: Codable, Equatable {
        /// The decision's id and the question's, as the session gave them.
        let decision: String
        let question: String
        let prompt: String
        /// The options picked, in the order the card lists them.
        let options: [String]
        let titles: [String]
        /// True when an option picked can't be undone (ADR 0041).
        var destructive = false
        /// The options an earlier send from this card picked, and when it went, when this one replaces it.
        var replaces: [String]? = nil
        var replacesSent: Date? = nil

        init(_ options: [Option], of question: Question, in decision: Decision) {
            let picked = question.options.filter { option in options.contains { $0.id == option.id } }
            self.decision = decision.id
            self.question = question.id
            prompt = question.prompt
            self.options = picked.map(\.id)
            titles = picked.map(\.title)
            destructive = picked.contains(where: \.isDestructive)
        }

        /// The person's answer in their words, first in the line: `Picked "Pill with an arrow" for
        /// "Which flip style should the card use?".`
        var lineWords: String {
            let names = titles.map { "\"\($0)\"" }
            let listed = names.count > 1 ? names.dropLast().joined(separator: ", ") + " and " + (names.last ?? "") : names.first ?? ""
            return "Picked \(listed) for \"\(prompt)\"."
        }

        /// The ids the session asked with, in Vignette's note: `Decision "flip-style": picked "pill".`
        /// A new answer says what it replaces and when that one went, measured at `now`.
        func noteWords(now: Date) -> String {
            let question = self.question == decision ? "" : ", question \"\(self.question)\""
            var words = "Decision \"\(decision)\"\(question): picked \(options.map { "\"\($0)\"" }.joined(separator: ", "))."
            if let replaces, !replaces.isEmpty {
                let ago = replacesSent.map { " sent " + Self.ago($0, now: now) } ?? ""
                words += " This replaces the answer \(replaces.map { "\"\($0)\"" }.joined(separator: ", "))\(ago)."
            }
            return words
        }

        /// "2 minutes ago", "3 hours ago", "4 days ago": how long ago an earlier answer went.
        static func ago(_ date: Date, now: Date) -> String {
            let minutes = max(0, Int(now.timeIntervalSince(date) / 60))
            func count(_ n: Int, _ unit: String) -> String { "\(n) \(unit)\(n == 1 ? "" : "s") ago" }
            if minutes < 60 { return minutes == 0 ? "moments ago" : count(minutes, "minute") }
            if minutes < 60 * 24 { return count(minutes / 60, "hour") }
            return count(minutes / (60 * 24), "day")
        }
    }
}
