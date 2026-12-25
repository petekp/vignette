import AppKit
import XCTest

@MainActor
final class SessionMenuTypingTests: XCTestCase {
    func testNoRowMovesWhileTypingAndTheHighlightAndTheTicksColumnStay() throws {
        final class OpenMenu: NSMenu {
            var highlighted: NSMenuItem?
            var changesAboveTheEnd = 0, highlightedRowsTakenOut = 0, changesWithNoTick = 0
            private func changed() { if !items.contains(where: { $0.state == .on }) { changesWithNoTick += 1 } }
            override func itemChanged(_ item: NSMenuItem) {
                super.itemChanged(item)
                changed()
            }
            override var highlightedItem: NSMenuItem? { highlighted }
            @objc(highlightItem:) func record(_ item: NSMenuItem?) {
                highlighted = item
                MainActor.assumeIsolated { delegate?.menu?(self, willHighlight: item) }
            }
            override func insertItem(_ item: NSMenuItem, at index: Int) {
                if index != numberOfItems { changesAboveTheEnd += 1 }
                super.insertItem(item, at: index)
                changed()
            }
            override func removeItem(_ item: NSMenuItem) { removeItem(at: index(of: item)) }
            override func removeItem(at index: Int) {
                if index != numberOfItems - 1 { changesAboveTheEnd += 1 }
                if item(at: index) === highlighted {
                    highlightedRowsTakenOut += 1
                    highlighted = nil
                }
                super.removeItem(at: index)
                changed()
            }
        }
        let now = Date(), titles = ["Pins", "Inbox", "Ink demo", "Inbox mods", "Index", "Notes in the inbox", "Mods", "Zoom", "Ink"]
        let list = titles.enumerated().map { n, title in
            var session = AgentDestination(id: title, name: title, address: n % 2 == 0 ? .claudeSession(title) : .codexThread(uuid: title),
                                           lastUsed: title == "Index" ? nil : now.addingTimeInterval(-Double(n) * 3600),
                                           place: .folder(fromHome: "~/Code/\(["vignette", "mods", "site"][n % 3])"))
            if n % 4 == 1 { session.turn = .busy }
            return session
        }
        let sessions = SessionMenu.menu(list, destination: list[1], targetNotFirst: true, now: now)
        func open() throws -> (menu: OpenMenu, search: SessionMenuSearch, type: (String) -> Void) {
            let menu = OpenMenu()
            let search = SessionMenu.add(sessions, to: menu, highlightsMatch: true, target: list[1].id) { row in
                let item = SessionMenu.item(for: row, selected: row.id == list[1].id)
                item.representedObject = row.id
                return item
            }
            let field = try XCTUnwrap(menu.items[0].view?.subviews.first as? NSSearchField)
            return (menu, search, { words in
                field.stringValue = words
                search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
            })
        }
        func words(_ menu: NSMenu) -> [String] {
            menu.items.dropFirst().map { item in
                "\(item.title) \(item.state == .on) \(item.toolTip ?? "") \(item.representedObject ?? "") \(item.isSeparatorItem) \((item.submenu?.items ?? []).map(\.title))"
            }
        }
        let typed = try open()
        typed.menu.changesAboveTheEnd = 0
        typed.menu.changesWithNoTick = 0
        typed.menu.record(typed.menu.items.last)
        for query in ["i", "in", "inb", "inbo", "inbox", "inbox ", "inbox m", "inbox", "in", "ink", "in", "m", "mo", "mods", "s", "", "zo", "zzz", "z", "in", ""] {
            typed.type(query)
            XCTAssertEqual(typed.menu.changesAboveTheEnd, 0, "\"\(query)\" moved a row")
            XCTAssertEqual(typed.menu.highlightedRowsTakenOut, 0, "\"\(query)\" took the highlighted row out")
            XCTAssertEqual(typed.menu.changesWithNoTick, 0, "\"\(query)\" left the tick's column empty")
            let fresh = try open()
            if !query.isEmpty { fresh.type(query) }
            XCTAssertEqual(words(typed.menu), words(fresh.menu), query)
            for (item, new) in zip(typed.menu.items, fresh.menu.items) { XCTAssertEqual(item.image?.tiffRepresentation, new.image?.tiffRepresentation, query) }
            for case let row as SessionMenu.IndicatorItem in typed.menu.items { XCTAssertEqual(row.drawsHighlighted, row === typed.menu.highlighted, query) }
            if query.isEmpty {
                XCTAssertTrue(typed.menu.highlightedItem === typed.menu.items[0])
                typed.menu.record(typed.menu.items.last)
            } else {
                XCTAssertEqual(typed.menu.highlightedItem?.title, fresh.menu.highlightedItem?.title, query)
            }
        }
    }
}
