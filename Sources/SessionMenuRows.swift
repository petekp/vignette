import AppKit

/// The rows of a session menu under its search field. Each session, header and project keeps one item while
/// the menu is open, and new words add, move and remove only the items that differ, since an item taken out
/// of the menu loses its highlight and is drawn again when it comes back.
@MainActor
final class SessionMenuRows {
    /// Where the rows start: after the search row and whatever the menu held before it.
    var start = 0
    private let sessions: SessionMenu.Menu
    private let menu: NSMenu
    private let make: (SessionMenu.Row) -> NSMenuItem
    private var made: [String: NSMenuItem] = [:]
    private var headers: [String: NSMenuItem] = [:]
    private lazy var projects = SessionMenu.projectItems(of: sessions, make: make)
    private lazy var noMatch = SessionMenu.noMatchItem()

    init(_ sessions: SessionMenu.Menu, in menu: NSMenu, make: @escaping (SessionMenu.Row) -> NSMenuItem) {
        self.sessions = sessions
        self.menu = menu
        self.make = make
    }

    var first: NSMenuItem? { menu.items.dropFirst(start).first { $0.action != nil } }

    func item(for row: SessionMenu.Row) -> NSMenuItem {
        let item = made[row.id] ?? make(row)
        made[row.id] = item
        return item
    }

    /// Lists `matches`, or the menu's usual rows while no word is typed. `highlighted` has the highlight before
    /// any row goes, so the highlight passes from one row to the next. With nil no row has it, since a row the pointer
    /// was on need not be the one Return picks for the new words.
    func show(_ matches: SessionMenu.Matches, highlighting highlighted: NSMenuItem?) {
        let next = items(for: matches)
        if let highlighted {
            if highlighted.menu == nil { menu.insertItem(highlighted, at: place(for: highlighted, in: next)) }
            highlight(highlighted)
        } else if let item = menu.highlightedItem, item.view == nil {
            // An item taken out of the menu loses its highlight.
            let index = menu.index(of: item)
            menu.removeItem(item)
            menu.insertItem(item, at: index)
            (item as? SessionMenu.IndicatorItem)?.drawHighlighted(false)
        }
        for item in leaving(for: next, keeping: highlighted) {
            menu.removeItem(item)
            // AppKit tells only the items in the menu that the highlight left them.
            (item as? SessionMenu.IndicatorItem)?.drawHighlighted(false)
        }
        for (index, item) in zip(start..., next) {
            let isInPlace = index < menu.numberOfItems && menu.item(at: index) === item
            if !isInPlace { menu.insertItem(item, at: index) }
        }
        if let highlighted { highlight(highlighted) }
    }

    private func highlight(_ item: NSMenuItem) {
        if menu.highlightedItem !== item { menu.highlight(item) }
    }

    private func items(for matches: SessionMenu.Matches) -> [NSMenuItem] {
        guard matches.hasWords else { return items(of: sessions.top) + projects }
        return matches.rows.isEmpty ? [noMatch] : items(of: matches.groups)
    }

    private func items(of groups: [SessionMenu.Group]) -> [NSMenuItem] {
        groups.flatMap { group in
            let header = headers[group.key] ?? SessionMenu.header(group.header)
            headers[group.key] = header
            return [header] + group.rows.map(item(for:))
        }
    }

    /// Where `item` goes in among the rows of the last words: before the first that comes after it in `next`.
    private func place(for item: NSMenuItem, in next: [NSMenuItem]) -> Int {
        let after = Set(next.drop { $0 !== item }.dropFirst())
        return menu.items.firstIndex { after.contains($0) } ?? menu.numberOfItems
    }

    /// The fewest items to take out so that the rest are in `next`'s order, with `kept` staying when `next` has it.
    private func leaving(for next: [NSMenuItem], keeping kept: NSMenuItem?) -> [NSMenuItem] {
        let shown = Array(menu.items[start...])
        guard let kept, let from = shown.firstIndex(of: kept), let to = next.firstIndex(of: kept) else { return Self.taken(from: shown[...], for: next[...]) }
        return Self.taken(from: shown[..<from], for: next[..<to]) + Self.taken(from: shown[(from + 1)...], for: next[(to + 1)...])
    }

    private static func taken(from shown: ArraySlice<NSMenuItem>, for next: ArraySlice<NSMenuItem>) -> [NSMenuItem] {
        next.difference(from: shown).removals.map { change in
            switch change { case .remove(_, let item, _), .insert(_, let item, _): item }
        }
    }
}
