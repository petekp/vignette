import Foundation

/// The tags in a comment's words that send it, and the name an `@` completes to.
extension CommentTarget {
    /// A tag in a comment's words: the `@`, with the agent's name when it is there, and the agent it tags.
    struct Tag: Equatable {
        let range: NSRange
        let client: AgentClient
    }

    /// The agent `words` tag, if any (`tags`).
    static func tagged(_ words: String, agent: AgentClient?) -> AgentClient? { tags(in: words, agent: agent).first?.client }

    /// Each tag in `words`: a bare `@` that starts or ends them (`isBareTag`), or `@` and the agent's
    /// name, such as `@Claude`, in any case, at the start of a word and not followed by more of one, so
    /// `pete@claude.ai` tags no one. Only `agent` counts, the agent of the session the comment goes to.
    /// With no such session, a bare `@` tags no one and any agent's name does, so a name still says the
    /// comment did not go. The popover highlights these ranges.
    static func tags(in words: String, agent: AgentClient?) -> [Tag] {
        func joins(_ index: String.Index) -> Bool {
            guard index < words.endIndex else { return false }
            return words[index].isLetter || words[index].isNumber || "_-+%".contains(words[index])
        }
        func startsWord(_ at: String.Index) -> Bool {
            guard at > words.startIndex else { return true }
            let before = words.index(before: at)
            return !joins(before) && words[before] != "."
        }
        func goesOn(_ end: String.Index) -> Bool {
            guard end < words.endIndex else { return false }
            return joins(end) || (words[end] == "." && joins(words.index(after: end)))
        }
        return words.indices.filter { words[$0] == "@" }.compactMap { at in
            let after = words.index(after: at)
            if let agent, isBareTag(at, in: words) { return Tag(range: NSRange(at..<after, in: words), client: agent) }
            guard startsWord(at) else { return nil }
            for client in agent.map({ [$0] }) ?? AgentClient.allCases {
                let name = PinLiveComments.name(of: client)
                let word = words[after...].prefix(name.count)
                guard word.lowercased() == name.lowercased(), !goesOn(word.endIndex) else { continue }
                return Tag(range: NSRange(at..<word.endIndex, in: words), client: client)
            }
            return nil
        }
    }

    /// Whether the `@` at `at` has nothing against it and is the first or last thing in `words`. One in
    /// the middle is the person's own word, as in "wraps @ 390px".
    private static func isBareTag(_ at: String.Index, in words: String) -> Bool {
        let before = words[..<at], after = words[words.index(after: at)...]
        let standsAlone = before.last?.isWhitespace != false && after.first?.isWhitespace != false
        return standsAlone && (before.allSatisfy(\.isWhitespace) || after.allSatisfy(\.isWhitespace))
    }

    /// The agent's name an `@` completes to while the person types it.
    struct Completion: Equatable {
        let name: String
        /// The part of the name typed after the `@`, in any case, up to the caret.
        let typed: NSRange
        /// The part not typed yet.
        let rest: String
        /// The `@` is the first thing in the comment.
        let startsComment: Bool
    }

    /// What the `@` before `caret` completes to: `agent`'s name, while nothing but its start is typed
    /// between the two and the `@` alone would tag `agent`.
    static func completion(in words: String, at caret: Int, agent: AgentClient?) -> Completion? {
        guard let agent, let caret = Range(NSRange(location: caret, length: 0), in: words)?.lowerBound,
              let at = words[..<caret].lastIndex(of: "@") else { return nil }
        let name = PinLiveComments.name(of: agent)
        let after = words.index(after: at), typed = words[after..<caret]
        guard typed.count < name.count, name.lowercased().hasPrefix(typed.lowercased()) else { return nil }
        let untyped = String(words[..<after] + words[caret...])
        let bareTag = Tag(range: NSRange(at..<after, in: words), client: agent)
        guard tags(in: untyped, agent: agent).contains(bareTag) else { return nil }
        return Completion(name: name, typed: NSRange(after..<caret, in: words), rest: String(name.dropFirst(typed.count)),
                          startsComment: words[..<at].allSatisfy(\.isWhitespace))
    }
}
