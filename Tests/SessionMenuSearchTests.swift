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
        XCTAssertEqual(SessionMenu.searchWords(in: " - _ "), [], "a query of only hyphens and underscores searches for nothing")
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
        let at = try XCTUnwrap(AtSearch(typedAt: 3, in: "👍 @ this", image: 1, menu: menu))
        func caret(_ place: Int, _ length: Int = 0) -> NSRange { NSRange(location: place, length: length) }
        XCTAssertEqual(at.words(in: "👍 @ this"), "")
        XCTAssertEqual(at.words(in: "👍 @pdk 👍 this"), "pdk 👍")
        XCTAssertTrue(at.holds(caret(10), in: "👍 @pdk 👍 this"))
        XCTAssertEqual(at.range(in: "👍 @pdk 👍 this"), NSRange(location: 3, length: 7))
        XCTAssertFalse(at.holds(caret(3), in: "👍 @pdk this"), "the caret is before the @")
        XCTAssertFalse(at.holds(caret(5, 4), in: "👍 @pdk this"), "the selection reaches past the words")
        XCTAssertNil(at.words(in: "👍  this"), "the @ is gone")
        XCTAssertNil(at.words(in: "👍 @pdk that"), "the words after it changed")
        XCTAssertNil(AtSearch(typedAt: 2, in: "👍 @", image: 1, menu: menu))
    }

    func testTheBestMatchIsHighlightedAfterEachLetterAndStaysWhenTheSessionsChange() throws {
        let now = Date()
        let one = session("pdk one", used: 1, now: now), two = session("pdk two", used: 2, now: now), late = session("pdk", used: 3, now: now)
        func menu(_ list: AgentDestination...) -> SessionMenu.Menu { SessionMenu.menu(list, destination: nil, now: now) }
        var at = try XCTUnwrap(AtSearch(typedAt: 0, in: "@", image: 1, menu: menu(one, two)))
        XCTAssertNil(at.highlightedRow, "an @ alone names nobody")
        at.sessionsChanged(to: menu(one, two, late))
        XCTAssertNil(at.highlightedRow)
        at.search("pdk", in: menu(one, two))
        XCTAssertEqual(at.highlightedRow?.id, one.id)
        at.moveHighlight(by: -1)
        XCTAssertEqual(at.highlightedRow?.id, one.id)
        at.moveHighlight(by: 1)
        at.moveHighlight(by: 1)
        XCTAssertEqual(at.highlightedRow?.id, two.id)
        at.sessionsChanged(to: menu(one, two, late))
        XCTAssertEqual(at.highlightedRow?.id, two.id)
        at.search("pdk ", in: menu(one, two, late))
        XCTAssertEqual(at.highlightedRow?.id, late.id)
        at.sessionsChanged(to: menu(one, two))
        XCTAssertNil(at.highlightedRow, "the highlighted session closed, and no other takes its place")
        at.sessionsChanged(to: menu())
        at.sessionsChanged(to: menu(one, two))
        XCTAssertNil(at.highlightedRow, "nor does one that comes later")
        at.moveHighlight(by: 1)
        XCTAssertEqual(at.highlightedRow?.id, one.id)
        at.search("pdk o", in: menu(one, two))
        at.search("pdk", in: menu(two))
        at.sessionsChanged(to: menu(one, two))
        XCTAssertEqual(at.highlightedRow?.id, two.id, "a fresher match does not take the highlight")
        at.sessionsChanged(to: menu(one, two, late))
        XCTAssertEqual(at.highlightedRow?.id, late.id, "the session with that name does")
        at.search("zzz", in: menu(one, two))
        XCTAssertNil(at.highlightedRow)
        at.moveHighlight(by: 1)
        XCTAssertNil(at.highlightedRow)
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
