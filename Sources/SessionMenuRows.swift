import AppKit

/// The rows of a session menu under its search field. No row changes its place while the menu is open: with new
/// words it shows the session that is there now, and rows are added and taken out only at the end. macOS 15 draws a
/// changed title at its row's old place while rows above it come or go, on top of another session's row.
@MainActor
final class SessionMenuRows {
    /// Where the rows start: after the search row and whatever the menu held before it.
    private(set) var start = 0
    private weak var searchRow: NSMenuItem?
    private let sessions: SessionMenu.Menu
    private let menu: NSMenu
    private let make: (SessionMenu.Row) -> NSMenuItem
    /// Each session's item as `make` built it, never in the menu: rows copy what it shows.
    private var made: [String: NSMenuItem] = [:]
    /// What each row shows, from `start` to the menu's end.
    private var shown: [Entry] = []
    private lazy var projects = SessionMenu.projectItems(of: sessions, make: make)
    private lazy var noMatch = SessionMenu.noMatchItem()

    private enum Entry {
        case header(String)
        case session(SessionMenu.Row)
        /// An item that is always the same: the separator, a project, or the row that says no session matches.
        case fixed(NSMenuItem)

        /// Whether the row that shows this can show `next`.
        func canShow(_ next: Entry) -> Bool {
            switch (self, next) {
            case (.header(let old), .header(let new)): old == new
            case (.session(let old), .session(let new)): (old.activity == nil) == (new.activity == nil)
            case (.fixed(let old), .fixed(let new)): old === new
            default: false
            }
        }
    }

    init(_ sessions: SessionMenu.Menu, in menu: NSMenu, make: @escaping (SessionMenu.Row) -> NSMenuItem) {
        self.sessions = sessions
        self.menu = menu
        self.make = make
    }

    /// Adds the rows after `searchRow` and what the menu holds already. With a session that has a tick, the search row
    /// has one too, which a row that is a view does not draw. So the tick's column stays while the ticked session moves
    /// or matches nothing, and no title moves sideways.
    func start(after searchRow: NSMenuItem, showing matches: SessionMenu.Matches) {
        self.searchRow = searchRow
        start = menu.numberOfItems
        show(matches)
        let items = menu.items.flatMap { [$0] + ($0.submenu?.items ?? []) }
        if items.contains(where: { $0.state == .on }) { searchRow.state = .on }
    }

    var first: NSMenuItem? { menu.items.dropFirst(start).first { $0.action != nil } }

    /// The item that shows `row` now.
    func item(for row: SessionMenu.Row) -> NSMenuItem? {
        let index = shown.firstIndex { if case .session(let shown) = $0 { shown.id == row.id } else { false } }
        return index.flatMap { menu.item(at: start + $0) }
    }

    /// Lists `matches`, or the menu's usual rows while no word is typed. A highlight stays at its place, on the
    /// session that is there now, or goes to the search row before its own row is taken out.
    func show(_ matches: SessionMenu.Matches) {
        let next = entries(for: matches)
        let kept = zip(shown, next).prefix { $0.canShow($1) }.count
        for index in 0..<kept {
            guard case .session(let old) = shown[index], case .session(let new) = next[index], old.id != new.id else { continue }
            menu.item(at: start + index)?.show(made(new))
        }
        if let highlighted = menu.highlightedItem, menu.index(of: highlighted) >= start + kept, let searchRow {
            menu.highlight(searchRow)
        }
        while menu.numberOfItems > start + kept, let last = menu.items.last {
            menu.removeItem(at: menu.numberOfItems - 1)
            // AppKit tells only the items in the menu that the highlight left them.
            (last as? SessionMenu.IndicatorItem)?.drawHighlighted(false)
        }
        for entry in next.dropFirst(kept) { menu.addItem(item(showing: entry)) }
        shown = next
    }

    private func entries(for matches: SessionMenu.Matches) -> [Entry] {
        guard matches.hasWords else { return entries(of: sessions.top) + projects.map(Entry.fixed) }
        return matches.rows.isEmpty ? [.fixed(noMatch)] : entries(of: matches.groups)
    }

    private func entries(of groups: [SessionMenu.Group]) -> [Entry] {
        groups.flatMap { [.header($0.header)] + $0.rows.map(Entry.session) }
    }

    private func made(_ row: SessionMenu.Row) -> NSMenuItem {
        let item = made[row.id] ?? make(row)
        made[row.id] = item
        return item
    }

    private func item(showing entry: Entry) -> NSMenuItem {
        switch entry {
        case .header(let text): SessionMenu.header(text)
        case .session(let row): make(row)
        case .fixed(let item): item
        }
    }
}

@MainActor
private extension NSMenuItem {
    /// Shows the session `item` shows, and picks it. Both have words at their right, or neither has.
    func show(_ item: NSMenuItem) {
        if let row = self as? SessionMenu.IndicatorItem, let other = item as? SessionMenu.IndicatorItem {
            row.show(other.text, indicator: other.indicator)
        } else {
            title = item.title
        }
        image = item.image
        state = item.state
        toolTip = item.toolTip
        representedObject = item.representedObject
        target = item.target
        action = item.action
    }
}
