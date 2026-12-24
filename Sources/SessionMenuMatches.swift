import AppKit

extension SessionMenu {
    /// The sessions that typed words find, and the highlighted one, which Return picks. The `@` in a
    /// message and the target's menu both search with it (`docs/rules/session-menu.md`).
    struct Matches {
        /// The words, as typed.
        private(set) var query = ""
        private(set) var groups: [Group] = []
        /// The highlighted row, by its place among `rows`. Nil with no word typed, when no session
        /// matches, or when the highlighted one closed.
        private(set) var highlighted: Int?
        /// The row Up or Down chose since the last letter, or before it when the words start with its title.
        private(set) var arrowRow: Row?
        /// The highlighted session closed since the last letter.
        private(set) var highlightedClosed = false
        /// Whether the words at a row's right, such as "working", are searched too.
        private let stateToo: Bool
        /// The session on the bar, which is highlighted ahead of others with its title.
        private let target: String?

        var rows: [Row] { groups.flatMap(\.rows) }
        var highlightedRow: Row? { highlighted.map { rows[$0] } }
        var hasWords: Bool { !SessionMenu.searchWords(in: query).isEmpty }

        init(in menu: Menu, stateToo: Bool, target: String?) {
            self.stateToo = stateToo
            self.target = target
            search("", in: menu)
        }

        /// The words changed: the best match is highlighted, or the row an arrow chose while the words
        /// start with its title.
        mutating func search(_ words: String, in menu: Menu) {
            query = words
            groups = Self.groups(for: words, in: menu, stateToo: stateToo)
            if let chosen = arrowRow, SessionMenu.leadingTitle(of: words, in: menu)?.rows.contains(where: { $0.id == chosen.id }) != true {
                arrowRow = nil
            }
            highlighted = arrowRow.flatMap { chosen in rows.firstIndex { $0.id == chosen.id } } ?? bestMatch
            highlightedClosed = false
        }

        /// With no word typed no row is a match. When the words are the title of several sessions, the
        /// one on the bar is the match.
        private var bestMatch: Int? {
            guard !rows.isEmpty, hasWords else { return nil }
            guard SessionMenu.isTitled(rows[0], query) else { return 0 }
            return rows.firstIndex { $0.id == target && SessionMenu.isTitled($0, query) } ?? 0
        }

        /// The sessions on offer changed under the same words. The highlight stays on its session, since
        /// Return may already be on its way: a fresher match does not take it, and nothing does when that
        /// session closed. Only a session whose title is the words takes it, from one that is not and that
        /// no arrow chose.
        mutating func sessionsChanged(to menu: Menu) {
            let old = highlightedRow
            groups = Self.groups(for: query, in: menu, stateToo: stateToo)
            if let old {
                highlighted = rows.firstIndex { $0.id == old.id }
                highlightedClosed = highlighted == nil
                let named = rows.first.map { SessionMenu.names($0, query) } == true && !SessionMenu.names(old, query)
                if named, highlighted != nil, arrowRow?.id != old.id { highlighted = bestMatch }
            } else if !highlightedClosed {
                highlighted = bestMatch
            }
        }

        mutating func moveHighlight(by step: Int) {
            guard !rows.isEmpty else { return }
            arrowChose(highlighted.map { min(max($0 + step, 0), rows.count - 1) } ?? (step > 0 ? 0 : rows.count - 1))
        }

        /// An arrow key put the highlight on `row`.
        mutating func arrowChose(_ row: Int) {
            highlighted = row
            arrowRow = highlightedRow
            highlightedClosed = false
        }

        /// A click on a row.
        mutating func highlight(_ row: Int) {
            highlighted = row
        }

        static func groups(for query: String, in menu: Menu, stateToo: Bool) -> [Group] {
            SessionMenu.searchWords(in: query).isEmpty ? menu.top : SessionMenu.matching(query, in: menu, stateToo: stateToo)
        }
    }
}

extension NSMenu {
    /// Runs `open`, which shows a menu, once the event under way is handled. Not on the main queue: `popUp`
    /// returns only when the menu closes, and until then that queue would run nothing else, the menu's own work included.
    static func openATurnLater(_ open: @escaping @MainActor () -> Void) {
        RunLoop.main.perform(inModes: [.default]) { MainActor.assumeIsolated(open) }
    }

    /// AppKit's own object behind the menu, or nil when this macOS has none.
    var implementation: NSObject? {
        let implementation = NSSelectorFromString("_menuImpl")
        guard responds(to: implementation) else { return nil }
        return perform(implementation)?.takeUnretainedValue() as? NSObject
    }

    /// Highlights `item` while the menu is open, and leaves the keyboard with the field in its search row.
    /// No public call highlights an item, so this makes two of AppKit's own, undocumented. `highlightItem:`
    /// alone takes the keyboard from the search row when that row was the highlighted one. On a macOS
    /// without both nothing is highlighted.
    func highlight(_ item: NSMenuItem) {
        let highlight = NSSelectorFromString("highlightItem:")
        let unhighlight = NSSelectorFromString("unhighlightItemIfNeededWithoutResigningFirstResponder")
        guard responds(to: highlight), let implementation, implementation.responds(to: unhighlight) else { return }
        implementation.perform(unhighlight)
        perform(highlight, with: item)
    }
}
