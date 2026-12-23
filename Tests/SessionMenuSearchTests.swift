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

    func testAnAtLeavesTheMessageWithAPickAndStaysWithTheSearchsWordsWithout() {
        let at = AtSearch(place: 3, image: 1)
        XCTAssertEqual(at.edit(.removed, in: "👍 @ this"), .init(range: NSRange(location: 3, length: 1), words: "", caret: 3))
        XCTAssertEqual(at.edit(.kept(words: "2x 👍"), in: "👍 @ this"), .init(range: NSRange(location: 4, length: 0), words: "2x 👍", caret: 9))
        XCTAssertEqual(at.edit(.kept(words: ""), in: "👍 @"), .init(range: NSRange(location: 4, length: 0), words: "", caret: 4))
        XCTAssertNil(at.edit(.removed, in: "👍 this"))
        XCTAssertNil(at.edit(.removed, in: "👍 "))
    }

    func testASpaceEndsAnAtsSearchOnlyWhenNoSessionMatches() {
        let now = Date()
        let menu = SessionMenu.menu([session("pdk lead", used: 1, place: repo("vignette"), now: now)], destination: nil, now: now)
        XCTAssertTrue(AtSearch.ends("2x ", in: menu))
        XCTAssertFalse(AtSearch.ends("2x", in: menu))
        XCTAssertFalse(AtSearch.ends("pdk ", in: menu))
        XCTAssertTrue(AtSearch.ends("pdk icons ", in: menu))
        XCTAssertFalse(AtSearch.ends(" ", in: menu))
    }

    @MainActor
    func testOnlyAnAtsSearchIsLeftByBackspaceInTheEmptyField() throws {
        let menu = SessionMenu.menu([session("a", used: 1, now: Date())], destination: nil)
        let backspace = #selector(NSResponder.deleteBackward(_:))
        let text = NSTextView()
        for fromAt in [true, false] {
            let search = SessionMenu.add(menu, to: NSMenu(), fromAt: fromAt) { SessionMenu.item(for: $0, selected: false) }
            text.string = "a"
            XCTAssertFalse(search.control(NSSearchField(), textView: text, doCommandBy: backspace))
            XCTAssertFalse(search.removesAt)
            text.string = ""
            XCTAssertEqual(search.control(NSSearchField(), textView: text, doCommandBy: backspace), fromAt)
            XCTAssertEqual(search.removesAt, fromAt)
        }
    }

    @MainActor
    func testAnAtsMenuTakingTheKeysEndsNeitherTheTypingNorAnUntouchedField() {
        let toolbar = AnnotatorToolbar()
        var ended = 0
        toolbar.onMessageTypingEnded = { ended += 1 }
        toolbar.model.tookKeysOnOpen = true
        toolbar.atSearch = AtSearch(place: 0, image: toolbar.model.imageNumber)
        NotificationCenter.default.post(name: NSWindow.didResignKeyNotification, object: toolbar.panel)
        XCTAssertEqual(ended, 0)
        XCTAssertTrue(toolbar.model.tookKeysOnOpen)

        toolbar.settleAtSearch()
        XCTAssertNil(toolbar.atSearch)
        XCTAssertEqual(ended, 1, "a panel that did not get the keys back has lost them")
        XCTAssertFalse(toolbar.model.tookKeysOnOpen)
    }

    @MainActor
    func testTheFieldReportsAnAtTypedWhereAWordStartsAndHoldsTheKeysAfterIt() {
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

        panel.holdKeys()
        type("vig")
        XCTAssertEqual(text.string, "@a@b @ @")
        XCTAssertEqual(panel.takeHeldKeys().compactMap(\.characters), ["v", "i", "g"])
        type("x")
        XCTAssertEqual(text.string, "@a@b @ @x")
    }
}
