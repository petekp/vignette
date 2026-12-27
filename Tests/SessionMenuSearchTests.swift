import XCTest

final class SessionMenuSearchTests: XCTestCase {
    private func session(_ id: String, used hours: Double, place: Place = .none, now: Date) -> AgentDestination {
        AgentDestination(id: id, name: id, address: .claudeSession(id), lastUsed: now.addingTimeInterval(-hours * 3600), place: place)
    }

    private func repo(_ name: String, at root: String? = nil) -> Place {
        .repository(name: name, root: root ?? "/Users/p/Code/\(name)", worktree: nil, subfolder: nil)
    }

    func testSearchFindsEveryWordInTheTitleTheSecondLineOrTheHeader() {
        let now = Date()
        var tabbed = session("a", used: 1, place: repo("vignette"), now: now)
        tabbed.hostLabel = "Café menu"
        tabbed.goal = "Search the sessions"
        let list = [tabbed,
                    session("b", used: 2, place: repo("inbox"), now: now),
                    session("c", used: 3, place: repo("vignette"), now: now)]
        let menu = SessionMenu.menu(list, destination: nil, now: now)
        func ids(_ query: String) -> [[String]] { SessionMenu.matching(query, in: menu).map { $0.rows.map(\.id) } }
        XCTAssertEqual(ids("CAFE"), [["a"]], "case and accents are ignored")
        XCTAssertEqual(ids("cafe-menu"), [["a"]], "a hyphen parts words as a space does")
        XCTAssertEqual(ids("search_sessions"), [["a"]], "so does an underscore")
        XCTAssertEqual(ids("search sessions"), [["a"]], "every word must be found, in any order")
        XCTAssertEqual(ids("inbox"), [["b"]], "the header counts")
        XCTAssertEqual(ids("vignette"), [["a", "c"]], "a header matches all of its rows")
        XCTAssertEqual(ids("  "), [["a", "c"], ["b"]], "no words, no filtering")
        XCTAssertEqual(ids("zzz"), [])
    }

    func testSearchPutsTheGroupWithTheFreshestMatchFirstAndRunningSessionsBeforeRowsThatStartOne() {
        let now = Date()
        var fresh = session("fresh", used: 1, place: .folder(fromHome: "~/Code/ever/worktrees/evercars-backend"), now: now)
        fresh.hostLabel = "PDK Lead Assignment"
        var older = session("older", used: 30, place: repo("evercars-backend"), now: now)
        older.goal = "Lead assignment review"
        var oldest = session("oldest", used: 40, place: repo("evercars-backend"), now: now)
        oldest.goal = "Lead assignment docs"
        var resume = AgentDestination(id: "resume", name: "resume", address: .claudeSession("resume"), lastUsed: now,
                                      start: .resume(folder: "/Users/p/Code/lead-assignment"))
        resume.place = repo("lead-assignment")
        let stale = AgentDestination(id: "stale", name: "Lead assignment thread", address: .codexThread(uuid: "stale"),
                                     lastUsed: now.addingTimeInterval(-48 * 3600), place: repo("threads"))
        let menu = SessionMenu.menu([oldest, resume, older, fresh], destination: stale, now: now)
        XCTAssertEqual(SessionMenu.matching("lead assignment", in: menu).map { $0.rows.map(\.id) },
                       [["fresh"], ["older", "oldest"], ["stale"], ["resume"]],
                       "the freshest match leads from Other folders, a group keeps its order, and a running session no longer active still comes before a row that starts one")
        XCTAssertEqual(SessionMenu.matching("lead", in: SessionMenu.menu([resume], destination: stale, now: now)).map { $0.rows.map(\.id) },
                       [["stale"], ["resume"]], "with only rows that start a session in the top rows, a running match still leads")
        var staleBeside = stale
        staleBeside.place = resume.place
        XCTAssertEqual(SessionMenu.matching("lead", in: SessionMenu.menu([resume], destination: staleBeside, now: now)).map { $0.rows.map(\.id) },
                       [["stale", "resume"]], "in one group too, the running session comes before the row that starts one")
        XCTAssertEqual(SessionMenu.searchWords(in: " - _ : "), [], "a query of only hyphens, underscores and colons searches for nothing")
    }

    func testASessionFoundByItsNameComesBeforeAFresherOneThatOnlyMentionsIt() {
        let now = Date()
        func titled(_ id: String, _ title: String, goal: String? = nil, used hours: Double, in name: String) -> AgentDestination {
            var session = session(id, used: hours, place: repo(name), now: now)
            session.hostLabel = title
            session.goal = goal
            return session
        }
        let list = [titled("mentions", "Triage", goal: "Clear the inbox", used: 1, in: "vignette"),
                    titled("starts", "Inbox filters", used: 2, in: "vignette"),
                    titled("within", "Fix inboxes", used: 3, in: "vignette"),
                    titled("named", "Inbox", used: 9, in: "mods"),
                    titled("beside", "Notes", used: 4, in: "mods")]
        let menu = SessionMenu.menu(list, destination: nil, now: now)
        func ids(_ query: String) -> [[String]] { SessionMenu.matching(query, in: menu).map { $0.rows.map(\.id) } }
        XCTAssertEqual(ids("inbox"), [["named"], ["mentions", "starts", "within"]])
        XCTAssertEqual(ids("inb"), [["mentions", "starts", "within"], ["named"]], "no title is the query, so the freshest leads")
        XCTAssertEqual(ids("mods"), [["beside", "named"]], "a header's rows keep their order")
    }

    func testANameFollowedByAColonAndMoreWordsIsALongerName() throws {
        let now = Date()
        func titled(_ title: String) -> AgentDestination {
            var session = session(title, used: 1, place: repo("mods"), now: now)
            session.hostLabel = title
            return session
        }
        let short = titled("tw-fade"), menu = SessionMenu.menu([short, titled("tw-fade: Redesign")], destination: short, now: now)
        for query in ["tw-fade re", "tw-fade: re"] {
            XCTAssertEqual(SessionMenu.matching(query, in: menu).flatMap(\.rows).map(\.title), ["tw-fade: Redesign"], query)
        }
        XCTAssertTrue(try XCTUnwrap(SessionMenu.leadingTitle(of: "tw-fade re", in: menu)).mayGoOn)
    }

    func testAnAtOpensTheSearchOnlyWhereAWordWouldStart() {
        XCTAssertTrue(AtSearch.canStart(in: "", at: 0))
        XCTAssertTrue(AtSearch.canStart(in: "fix this", at: 0))
        XCTAssertTrue(AtSearch.canStart(in: "fix this", at: 4))
        XCTAssertTrue(AtSearch.canStart(in: "fix\n", at: 4))
        XCTAssertFalse(AtSearch.canStart(in: "pete", at: 4))
        XCTAssertFalse(AtSearch.canStart(in: "(", at: 1))
        XCTAssertFalse(AtSearch.canStart(in: "👍", at: 2))
        XCTAssertTrue(AtSearch.canStart(in: "👍 ", at: 3))
    }

    func testAnAtsSearchReadsTheWordsAfterItUntilTheMessageAroundThemChanges() throws {
        let menu = SessionMenu.menu([session("a", used: 1, now: Date())], destination: nil)
        let at = try XCTUnwrap(AtSearch(typedAt: 3, in: "👍 @ this", messageNumber: 1, menu: menu))
        func caret(_ place: Int, _ length: Int = 0) -> NSRange { NSRange(location: place, length: length) }
        XCTAssertEqual(at.words(in: "👍 @ this"), "")
        XCTAssertEqual(at.words(in: "👍 @pdk 👍 this"), "pdk 👍")
        XCTAssertTrue(at.holds(caret(10), in: "👍 @pdk 👍 this"))
        XCTAssertEqual(at.range(in: "👍 @pdk 👍 this"), NSRange(location: 3, length: 7))
        XCTAssertFalse(at.holds(caret(3), in: "👍 @pdk this"), "the caret is before the @")
        XCTAssertFalse(at.holds(caret(5, 4), in: "👍 @pdk this"), "the selection reaches past the words")
        XCTAssertNil(at.words(in: "👍  this"), "the @ is gone")
        XCTAssertNil(at.words(in: "👍 @pdk that"), "the words after it changed")
        XCTAssertNil(AtSearch(typedAt: 2, in: "👍 @", messageNumber: 1, menu: menu))
    }

    func testTheBestMatchIsHighlightedAfterEachLetterAndStaysWhenTheSessionsChange() {
        let now = Date()
        let one = session("pdk one", used: 1, now: now), two = session("pdk two", used: 2, now: now), late = session("pdk", used: 3, now: now)
        func menu(_ list: AgentDestination...) -> SessionMenu.Menu { SessionMenu.menu(list, destination: nil, now: now) }
        var matches = SessionMenu.Matches(in: menu(one, two), stateToo: false, target: nil)
        XCTAssertNil(matches.highlightedRow, "no word finds nobody")
        matches.sessionsChanged(to: menu(one, two, late))
        XCTAssertNil(matches.highlightedRow)
        matches.search("pdk", in: menu(one, two))
        XCTAssertEqual(matches.highlightedRow?.id, one.id)
        matches.moveHighlight(by: -1)
        XCTAssertEqual(matches.highlightedRow?.id, one.id)
        matches.moveHighlight(by: 1)
        matches.moveHighlight(by: 1)
        XCTAssertEqual(matches.highlightedRow?.id, two.id)
        matches.sessionsChanged(to: menu(one, two, late))
        XCTAssertEqual(matches.highlightedRow?.id, two.id)
        matches.search("pdk ", in: menu(one, two, late))
        XCTAssertEqual(matches.highlightedRow?.id, late.id)
        matches.sessionsChanged(to: menu(one, two))
        XCTAssertNil(matches.highlightedRow, "the highlighted session closed, and no other takes its place")
        matches.sessionsChanged(to: menu())
        matches.sessionsChanged(to: menu(one, two))
        XCTAssertNil(matches.highlightedRow, "nor does one that comes later")
        matches.moveHighlight(by: 1)
        XCTAssertEqual(matches.highlightedRow?.id, one.id)
        matches.search("pdk o", in: menu(one, two))
        matches.search("pdk", in: menu(two))
        matches.sessionsChanged(to: menu(one, two))
        XCTAssertEqual(matches.highlightedRow?.id, two.id, "a fresher match does not take the highlight")
        matches.sessionsChanged(to: menu(one, two, late))
        XCTAssertEqual(matches.highlightedRow?.id, late.id, "the session with that name does")
        matches.search("zzz", in: menu(one, two))
        XCTAssertNil(matches.highlightedRow)
        matches.moveHighlight(by: 1)
        XCTAssertNil(matches.highlightedRow)
    }

    @MainActor
    func testTheTargetsMenuHighlightsTheRowReturnPicksAfterEachLetterAndLiveInksDoesNot() throws {
        final class Actions: NSObject {
            var picked: [String] = []
            @objc func pick(_ item: NSMenuItem) { picked.append(item.toolTip ?? "") }
        }
        final class OpenMenu: NSMenu {
            var highlighted: NSMenuItem?
            override var highlightedItem: NSMenuItem? { highlighted.flatMap { items.contains($0) ? $0 : nil } }
            override func removeItem(_ item: NSMenuItem) {
                super.removeItem(item)
                if highlighted === item { highlighted = nil }
            }
            @objc(highlightItem:) func record(_ item: NSMenuItem?) { highlighted = item }
        }
        let now = Date(), actions = Actions()
        var fresher = session("fresher", used: 1, now: now), onBar = session("bar", used: 2, now: now)
        fresher.hostLabel = "Inbox"
        onBar.hostLabel = "Inbox"
        let sessions = SessionMenu.menu([fresher, onBar, session("inbox mods", used: 3, now: now)], destination: onBar, targetNotFirst: true, now: now)
        func changed(_ field: NSSearchField, in search: SessionMenuSearch) {
            search.controlTextDidChange(Notification(name: NSControl.textDidChangeNotification, object: field))
        }
        func open(highlightsMatch: Bool) throws -> (menu: OpenMenu, search: SessionMenuSearch, type: (String) -> Void) {
            let menu = OpenMenu()
            menu.autoenablesItems = false
            let search = SessionMenu.add(sessions, to: menu, highlightsMatch: highlightsMatch, target: onBar.id) { row in
                let item = SessionMenu.item(for: row, selected: false)
                item.target = actions
                item.action = #selector(Actions.pick(_:))
                item.toolTip = row.id
                return item
            }
            let field = try XCTUnwrap(menu.items[0].view?.subviews.first as? NSSearchField)
            return (menu, search, { words in
                field.stringValue = words
                changed(field, in: search)
            })
        }
        func pressReturn(in search: SessionMenuSearch) {
            XCTAssertTrue(search.control(NSSearchField(), textView: NSTextView(), doCommandBy: #selector(NSResponder.insertNewline(_:))))
        }

        func fieldLeavesUpToTheMenu(_ search: SessionMenuSearch) -> Bool {
            search.control(NSSearchField(), textView: NSTextView(), doCommandBy: #selector(NSResponder.moveUp(_:)))
        }
        func letTheKeyFinish() { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.05)) }

        let target = try open(highlightsMatch: true)
        XCTAssertNil(target.menu.highlightedItem)
        XCTAssertFalse(fieldLeavesUpToTheMenu(target.search), "an empty field has no caret to keep")
        target.type("in")
        XCTAssertEqual(target.menu.highlightedItem?.toolTip, "fresher")
        target.type("inbox")
        XCTAssertEqual(target.menu.highlightedItem?.toolTip, "bar", "of sessions with one title, the bar's own")
        let fresherRow = target.menu.items.first { $0.toolTip == "fresher" }
        XCTAssertTrue(fieldLeavesUpToTheMenu(target.search), "so the next letter goes after the words")
        target.menu.highlighted = fresherRow
        target.type("inbox ")
        XCTAssertEqual(target.menu.highlightedItem?.toolTip, "fresher", "an arrow chose it, and the menu moved after the field had the key")
        target.type("inbo")
        target.type("inbox")
        target.menu.highlighted = target.menu.items.first { $0.toolTip == "fresher" }
        target.type("inbox ")
        XCTAssertEqual(target.menu.highlightedItem?.toolTip, "bar", "the pointer chooses nothing")
        target.menu.highlighted = target.menu.items[0]
        XCTAssertTrue(fieldLeavesUpToTheMenu(target.search))
        letTheKeyFinish()
        XCTAssertEqual(target.menu.highlightedItem?.toolTip, "fresher", "Up stops at the first match")
        target.menu.highlighted = nil
        pressReturn(in: target.search)
        target.type("inbo")
        target.type("inbox")
        target.menu.highlighted = nil
        pressReturn(in: target.search)
        target.type("inbox m")
        XCTAssertEqual(target.menu.highlightedItem?.toolTip, "inbox mods")
        target.type("zzz")
        XCTAssertTrue(target.menu.highlightedItem === target.menu.items[0])
        pressReturn(in: target.search)
        XCTAssertEqual(actions.picked, ["fresher", "bar"], "an arrow's choice outlasts the pointer, and nothing is picked when nothing matched")
        target.type("")
        XCTAssertTrue(target.menu.highlightedItem === target.menu.items[0], "the search's row, as when the menu opens")

        let holder = try XCTUnwrap(target.menu.items[0].view), field = try XCTUnwrap(holder.subviews.first as? NSSearchField)
        let window = NSWindow(contentRect: holder.frame, styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView?.addSubview(holder)
        XCTAssertTrue(window.makeFirstResponder(field))
        let editor = try XCTUnwrap(field.currentEditor() as? NSTextView), end = NSRange(location: NSNotFound, length: 0)
        editor.setMarkedText("inbox", selectedRange: NSRange(location: 5, length: 0), replacementRange: end)
        changed(field, in: target.search)
        XCTAssertTrue(target.menu.highlightedItem === target.menu.items[0], "Return ends the word being composed")
        editor.insertText("inbox", replacementRange: end)
        changed(field, in: target.search)
        XCTAssertEqual(target.menu.highlightedItem?.toolTip, "bar")

        let note = try open(highlightsMatch: false)
        note.type("inbox")
        XCTAssertTrue(note.menu.highlightedItem === note.menu.items[0])
        XCTAssertFalse(fieldLeavesUpToTheMenu(note.search))
        pressReturn(in: note.search)
        XCTAssertEqual(actions.picked, ["fresher", "bar", "fresher"])
        func pointAt(_ id: String) { note.menu.highlighted = note.menu.items.first { $0.toolTip == id } }
        note.type("in")
        pointAt("inbox mods")
        note.type("inb")
        XCTAssertTrue(note.menu.highlightedItem === note.menu.items[0], "the pointer rests on a row that Return does not pick for the new words")
        pressReturn(in: note.search)
        pointAt("inbox mods")
        pressReturn(in: note.search)
        XCTAssertEqual(actions.picked.suffix(2), ["fresher", "inbox mods"])
    }

    func testTheMainQueueRunsWhileAMenuOpenedATurnLaterIsUp() {
        let closed = expectation(description: "the menu closed")
        var ranWhileOpen = false
        NSMenu.openATurnLater {
            DispatchQueue.main.async { ranWhileOpen = true }
            let end = Date().addingTimeInterval(5)
            while !ranWhileOpen, Date() < end { RunLoop.main.run(mode: .default, before: Date().addingTimeInterval(0.01)) }
            XCTAssertTrue(ranWhileOpen)
            closed.fulfill()
        }
        wait(for: [closed], timeout: 10)
    }

    func testASpaceEndsAnAtsSearchOnlyWhenNoSessionMatches() {
        let now = Date()
        let menu = SessionMenu.menu([session("pdk lead", used: 1, place: repo("vignette"), now: now)], destination: nil, now: now)
        XCTAssertTrue(AtSearch.ends("2x ", in: menu))
        XCTAssertFalse(AtSearch.ends("2x", in: menu))
        XCTAssertFalse(AtSearch.ends("pdk ", in: menu))
        XCTAssertTrue(AtSearch.ends("pdk icons ", in: menu))
        XCTAssertTrue(AtSearch.ends("hr ", in: menu), "the time at a row's right is no name")
        XCTAssertTrue(AtSearch.ends(" ", in: menu), "the @ of \"meet @ 5pm\"")
        XCTAssertTrue(AtSearch.ends("pdk\n", in: menu))
    }

    @MainActor
    func testTheListHangsUnderTheMessageFieldsBoxAndOpensAboveTheTargetWhereThereIsMoreRoom() {
        let screen = NSRect(x: 0, y: 60, width: 1000, height: 800), size = NSSize(width: 260, height: 300)
        var place = SessionList.Place(target: NSRect(x: 300, y: 500, width: 140, height: 30), boxBelow: 0, visible: screen)
        XCTAssertFalse(place.opensAbove(height: size.height))
        XCTAssertEqual(place.frame(for: size, above: false), NSRect(x: 300, y: 196, width: 260, height: 300))
        place.boxBelow = 40
        XCTAssertEqual(place.frame(for: size, above: false).maxY, 456)

        place.target.origin = NSPoint(x: 900, y: 200)
        XCTAssertTrue(place.opensAbove(height: size.height))
        XCTAssertEqual(place.frame(for: size, above: true), NSRect(x: 740, y: 234, width: 260, height: 300))
        XCTAssertEqual(place.frame(for: NSSize(width: 260, height: 900), above: true).maxY, screen.maxY)
    }

    @MainActor
    func testTheFieldReportsAnAtTypedWhereAWordStarts() {
        let panel = AnnotatorToolbar.makePanel()
        let text = NSTextView(frame: NSRect(x: 0, y: 0, width: 200, height: 40))
        panel.contentView = text
        XCTAssertTrue(panel.makeFirstResponder(text))
        var places: [Int] = []
        panel.onAt = { places.append($0) }
        func type(_ words: String, _ flags: NSEvent.ModifierFlags = []) {
            for character in words.map(String.init) {
                panel.sendEvent(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: panel.windowNumber,
                                                 context: nil, characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: 0)!)
            }
        }
        type("@")
        type("a@b ")
        XCTAssertEqual(places, [0])
        type("@", .option)
        XCTAssertEqual(places, [0, 5], "a layout may type it with Option")
        text.insertText(" @", replacementRange: text.selectedRange())
        XCTAssertEqual(places, [0, 5], "pasted and dictated words open nothing")
        XCTAssertEqual(text.string, "@a@b @ @")
    }
}
