import AppKit

/// The target menu's items answer here: AppKit calls an item's action on an object.
@MainActor
final class TargetMenuActions: NSObject {
    var onPick: ((AgentDestination, _ menuLine: String?) -> Void)?
    /// The menu open now, the rows it was built from, and its search, which must live while it is open.
    var open: (root: NSMenu, sessions: SessionMenu.Menu, search: SessionMenuSearch)?

    @objc func pick(_ item: NSMenuItem) {
        if let destination = item.representedObject as? AgentDestination { onPick?(destination, menuLine(picking: item)) }
    }

    private func menuLine(picking item: NSMenuItem) -> String? {
        guard let open, let list = item.menu, let picked = item.representedObject as? AgentDestination else { return nil }
        let rows = list.items.compactMap { $0.action == nil ? nil : $0.representedObject as? AgentDestination }
        var place = "search"
        if list !== open.root {
            let submenus = open.root.items.compactMap(\.submenu)
            place = "project submenu=\((submenus.firstIndex { $0 === list } ?? -1) + 1)"
        } else if !open.search.isSearching {
            place = "top"
        }
        return Self.menuLine(top: open.sessions.topRows.compactMap(\.destination), list: place, rows: rows, picked: picked)
    }

    /// `[send] menu top=<rows> list=top|project|search|at [submenu=<n>] [rows=<rows>] picked=<row> row=<n>`:
    /// the five rows the menu opened with, the list the pick was made in, and the picked row's place
    /// in it, counted from 1. Rows are named by `loggedName` alone, so the line holds no title or folder.
    static func menuLine(top: [AgentDestination], list: String, rows: [AgentDestination], picked: AgentDestination) -> String? {
        guard let row = rows.firstIndex(where: { $0.id == picked.id }) else { return nil }
        let names = { (rows: [AgentDestination]) in rows.map(loggedName).joined(separator: ",") }
        let listed = list == "top" ? "" : " rows=\(names(rows))"
        return "[send] menu top=\(names(top)) list=\(list)\(listed) picked=\(loggedName(picked)) row=\(row + 1)"
    }

    /// A row's name in the log: a running session's id, `resume:<id>` for a project's Continue last
    /// session, and `new` for its New session, whose row id holds its folder.
    static func loggedName(_ destination: AgentDestination) -> String {
        switch destination.start {
        case nil: return destination.id
        case .resume: return "resume:\(destination.id)"
        case .new: return "new"
        }
    }
}
