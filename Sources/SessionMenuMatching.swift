import Foundation

extension SessionMenu {
    /// The groups of `menu.everyone` whose rows match `query`. A row matches when every word of the
    /// query is found, ignoring case and accents, in its title, its details, the words at its right or
    /// its group's header, which finds no agent that answers on the screen. Hyphens, underscores and colons part the query's words as spaces do, so
    /// "lead-assignment" finds "Lead Assignment". A query with no words matches every row.
    ///
    /// The first row is the best match, the one Return picks. Running sessions come before rows that
    /// start one, so Return never starts one while a running session matches. A session whose
    /// title is the query comes before one that only mentions it, and otherwise the freshest leads. A
    /// group is placed by its best row, whatever its project, Other folders included, and keeps its
    /// other rows in the menu's order.
    /// `stateToo` matches the words at a row's right as well, such as "working" or "5 min ago".
    static func matching(_ query: String, in menu: Menu, stateToo: Bool = true) -> [Group] {
        let words = searchWords(in: query)
        let found = menu.everyone.compactMap { group -> Group? in
            let rows = group.rows.filter { row in
                let text = menu.folded.text(of: row, under: group.header, stateToo: stateToo)
                return words.allSatisfy { text.contains($0) }
            }
            guard !rows.isEmpty else { return nil }
            let bestFirst = rows.enumerated().sorted { (match($0.element), $0.offset) < (match($1.element), $1.offset) }.map(\.element)
            return Group(header: group.header, key: group.key, rows: bestFirst)
        }
        /// How far down a row belongs: whether it starts a session, then whether the query names it.
        func match(_ row: Row) -> Int {
            (row.startsSession ? 2 : 0) + (menu.folded.titles(of: row).first == words ? 0 : 1)
        }
        func order(_ group: Group) -> (Int, Int) {
            group.rows.map { (match($0), menu.rank[$0.id] ?? .max) }.min { $0 < $1 } ?? (.max, .max)
        }
        return found.sorted { order($0) < order($1) }
    }

    /// Whether the query is the row's title.
    static func names(_ row: Row, _ query: String) -> Bool { searchWords(in: row.title) == searchWords(in: query) }

    /// Whether the query is the row's title, with or without the suffix that tells equal titles apart.
    static func isTitled(_ row: Row, _ query: String) -> Bool { titles(of: row).contains(searchWords(in: query)) }

    /// The words search looks for in `query`, folded: hyphens, underscores and colons part them as spaces do.
    /// None means the query searches for nothing, and the menu shows its usual rows.
    static func searchWords(in query: String) -> [String] { wordsAsTyped(in: query).map { fold(String($0)) } }

    private static func wordsAsTyped(in query: String) -> [Substring] {
        query.split { $0.isWhitespace || "-_:".contains($0) }
    }

    /// A whole session title that a query starts with.
    struct LeadingTitle {
        /// The running sessions with that title, the one Return picks for it first.
        let rows: [Row]
        /// Where the title ends in the query.
        let end: String.Index
        /// The query is still the start of a longer title.
        let mayGoOn: Bool
    }

    /// The longest title that `query` starts with at its first character, or nil when it starts with
    /// none. A space or a line break follows the title, or nothing does. A row that starts a session has no title of its own.
    static func leadingTitle(of query: String, in menu: Menu) -> LeadingTitle? {
        menu.folded.leadingTitle(of: query) { findLeadingTitle(of: query, in: menu) }
    }

    private static func findLeadingTitle(of query: String, in menu: Menu) -> LeadingTitle? {
        let typed = wordsAsTyped(in: query), folded = typed.map { fold(String($0)) }
        guard typed.first?.startIndex == query.startIndex else { return nil }
        let everyone = menu.everyone.flatMap(\.rows)
        let whole = everyone.filter { !$0.startsSession }.flatMap(menu.folded.titles).filter { title in
            guard !title.isEmpty, folded.starts(with: title) else { return false }
            let end = typed[title.count - 1].endIndex
            return end == query.endIndex || query[end].isWhitespace
        }
        guard let title = whole.max(by: { $0.count < $1.count }) else { return nil }
        let rows = matching(title.joined(separator: " "), in: menu, stateToo: false).flatMap(\.rows)
            .filter { !$0.startsSession && menu.folded.titles(of: $0).contains(title) }
        let mayGoOn = everyone.flatMap(menu.folded.titles).contains { longer in
            longer.count > title.count && longer.count >= folded.count && longer.starts(with: folded.dropLast())
                && longer[folded.count - 1].hasPrefix(folded[folded.count - 1])
        }
        return LeadingTitle(rows: rows, end: typed[title.count - 1].endIndex, mayGoOn: mayGoOn)
    }

    /// The words of a row's title, and of its title without the suffix that tells equal titles apart.
    private static func titles(of row: Row) -> [[String]] {
        [row.title, row.destination.map { Filer.titleParts(of: $0).title }].compactMap { $0 }.map(searchWords)
    }

    /// The words a row shows at its right edge, or nil when it shows none.
    private static func badge(of row: Row) -> String? {
        switch row.activity {
        case .working: working
        case .lastActive(let ago): ago
        case nil: nil
        }
    }

    private static func fold(_ text: String) -> String {
        text.folding(options: [.caseInsensitive, .diacriticInsensitive], locale: nil)
    }

    /// The words of a menu's rows as search compares them, folded when first searched and kept with the menu: every
    /// letter typed compares them all.
    final class FoldedWords: Equatable {
        private struct TextKey: Hashable {
            let id: String
            let stateToo: Bool
        }
        private var titles: [String: [[String]]] = [:]
        private var texts: [TextKey: String] = [:]
        private var leading: (query: String, title: LeadingTitle?)?

        /// It says nothing that the menu's rows do not.
        static func == (_: FoldedWords, _: FoldedWords) -> Bool { true }

        func titles(of row: Row) -> [[String]] {
            if let kept = titles[row.id] { return kept }
            let found = SessionMenu.titles(of: row)
            titles[row.id] = found
            return found
        }

        func text(of row: Row, under header: String, stateToo: Bool) -> String {
            let key = TextKey(id: row.id, stateToo: stateToo)
            if let kept = texts[key] { return kept }
            let words = [row.title, row.details, stateToo ? badge(of: row) : nil, row.destination == nil ? nil : header]
            let text = fold(words.compactMap { $0 }.joined(separator: " "))
            texts[key] = text
            return text
        }

        /// The answer for the last query is kept, since one key asks more than once.
        func leadingTitle(of query: String, find: () -> LeadingTitle?) -> LeadingTitle? {
            if let leading, leading.query == query { return leading.title }
            let title = find()
            leading = (query, title)
            return title
        }
    }
}
