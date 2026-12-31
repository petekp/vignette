import Foundation

/// The session an `@` in a comment tags, and the names it is tagged by.
struct TagSession: Equatable {
    /// The longest name an `@` completes to. A longer one is cut, as `CodexConnection` cuts a thread's.
    static let longestName = 80

    let address: AgentAddress
    /// What the bar calls the session, newest first. A session renamed since the image opened keeps its
    /// earlier names, so one already typed still tags it. Empty for a session not listed, which its
    /// agent's name tags.
    var names: [String] = []

    /// The name an `@` completes to.
    var name: String { names.first ?? PinLiveComments.name(of: address.client) }
    /// Every name that tags it: its own, then its agent's.
    var allNames: [String] { names + [PinLiveComments.name(of: address.client)] }

    /// `title` as a name to type in a comment: one line, no longer than `longestName`.
    static func name(from title: String) -> String? {
        let line = title.asOneLine
        guard !line.isEmpty else { return nil }
        return line.count > longestName ? line.prefix(longestName - 1).trimmingCharacters(in: .whitespaces) + "…" : line
    }

    /// It with `earlier` names after its own.
    func keeping(_ earlier: [String]) -> TagSession {
        TagSession(address: address, names: names + earlier.filter { !names.contains($0) })
    }
}

/// The tags in a comment's words that send it, and the name an `@` completes to.
extension CommentTarget {
    /// A tag in a comment's words: the `@`, with the name when it is there, and the agent it tags.
    struct Tag: Equatable {
        let range: NSRange
        let client: AgentClient
    }

    static func tagged(_ words: String, session: TagSession?) -> AgentClient? { tags(in: words, session: session).first?.client }

    /// Whether `words` tag `session` and say nothing else. With no session an agent's name is posted, to say it was not sent.
    static func isOnlyTag(_ words: String, session: TagSession?) -> Bool {
        guard session != nil else { return false }
        let tags = tags(in: words, session: session), rest = NSMutableString(string: words)
        for tag in tags.reversed() { rest.deleteCharacters(in: tag.range) }
        return !tags.isEmpty && (rest as String).allSatisfy(\.isWhitespace)
    }

    /// Each tag in `words`: a bare `@` that starts or ends them (`isBareTag`), or `@` and a name of
    /// `session`, such as `@tw-fade` or `@Claude`, in any case, at the start of a word and not followed
    /// by more of one, so `pete@claude.ai` tags no one. No other session's name counts. With no session,
    /// a bare `@` tags no one and any agent's name does, so a name still says the comment did not go.
    static func tags(in words: String, session: TagSession?) -> [Tag] {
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
        func end(of name: String, after at: String.Index) -> String.Index? {
            let word = words[at...].prefix(name.count)
            return word.lowercased() == name.lowercased() && !goesOn(word.endIndex) ? word.endIndex : nil
        }
        return words.indices.filter { words[$0] == "@" }.compactMap { at in
            let after = words.index(after: at)
            if let session, isBareTag(at, in: words) { return Tag(range: NSRange(at..<after, in: words), client: session.address.client) }
            guard startsWord(at) else { return nil }
            let named: [(client: AgentClient, names: [String])] = session.map { [($0.address.client, $0.allNames)] }
                ?? AgentClient.allCases.map { ($0, [PinLiveComments.name(of: $0)]) }
            for (client, names) in named {
                guard let longest = names.compactMap({ end(of: $0, after: after) }).max() else { continue }
                return Tag(range: NSRange(at..<longest, in: words), client: client)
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

    /// The name an `@` completes to while the person types it.
    struct Completion: Equatable {
        let name: String
        /// The part of the name typed after the `@`, in any case, up to the caret.
        let typed: NSRange
        /// The part not typed yet.
        let rest: String
        let startsComment: Bool

        /// A Space accepts the name at the start of a comment, unless the name itself goes on with one.
        var spaceAccepts: Bool { startsComment && rest.first?.isWhitespace != true }
    }

    /// What the `@` before `caret` completes to: `session`'s name, else its agent's, while nothing but
    /// the name's start is typed between the two and the `@` alone would tag `session`.
    static func completion(in words: String, at caret: Int, session: TagSession?) -> Completion? {
        guard let session, let caret = Range(NSRange(location: caret, length: 0), in: words)?.lowerBound,
              let at = words[..<caret].lastIndex(of: "@") else { return nil }
        let after = words.index(after: at), typed = words[after..<caret]
        let agentName = PinLiveComments.name(of: session.address.client)
        let isWholeName = typed.lowercased() == session.name.lowercased()
        guard !isWholeName, let name = [session.name, agentName].first(where: { typed.count < $0.count && $0.lowercased().hasPrefix(typed.lowercased()) }) else { return nil }
        let untyped = String(words[..<after] + words[caret...])
        let bareTag = Tag(range: NSRange(at..<after, in: words), client: session.address.client)
        guard tags(in: untyped, session: session).contains(bareTag) else { return nil }
        return Completion(name: name, typed: NSRange(after..<caret, in: words), rest: String(name.dropFirst(typed.count)),
                          startsComment: words[..<at].allSatisfy(\.isWhitespace))
    }
}
