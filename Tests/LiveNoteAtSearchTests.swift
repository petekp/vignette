import XCTest

@MainActor
final class LiveNoteAtSearchTests: XCTestCase {
    private final class KeyWindow: NSWindow {
        override var canBecomeKey: Bool { true }
        override var isKeyWindow: Bool { true }
    }

    private var window: NSWindow?
    private var returns: [Bool] = []
    private var escapes = 0

    private func session(_ id: String, _ name: String) -> AgentDestination {
        AgentDestination(id: id, name: name, detail: "/Users/p/Code/vignette", address: .claudeSession(id), lastUsed: Date(timeIntervalSince1970: 0))
    }

    private func note(_ sessions: [AgentDestination]?, on target: LiveNotePopover.Target = .responder(.claude)) throws -> LiveNotePopover {
        let note = LiveNotePopover(at: PopoverPlace(at: .zero, edge: .below, body: .zero, foot: .zero), target: target)
        let window = KeyWindow(contentRect: CGRect(x: 200, y: 400, width: 400, height: 200), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = note.content
        self.window = window
        XCTAssertTrue(window.makeFirstResponder(note.content.field))
        note.setSessions(.init(destinations: sessions ?? [], complete: sessions != nil, fresh: sessions != nil))
        returns = []
        escapes = 0
        note.onReturn = { [weak self] in self?.returns.append($0) }
        note.onEscape = { [weak self] in self?.escapes += 1 }
        return note
    }

    private func type(_ keys: String, _ flags: NSEvent.ModifierFlags = [], isRepeat: Bool = false, in note: LiveNotePopover) throws {
        let codes: [Character: UInt16] = ["\r": 36, "\t": 48, "\u{1B}": 53, "\u{F701}": 125]
        for key in keys {
            note.content.field.currentEditor()?.inputContext?.activate()
            note.take(try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: 0, context: nil,
                characters: String(key), charactersIgnoringModifiers: String(key), isARepeat: isRepeat, keyCode: codes[key] ?? 0)))
        }
    }

    func testReturnPicksTheSessionNamedAndTheNextReturnSends() throws {
        let note = try note([session("i", "Inbox"), session("r", "Release")])
        try type("fix this @inb", in: note)
        XCTAssertNotNil(note.search.open)
        try type("\r", in: note)
        XCTAssertEqual(note.target.session?.id, "i")
        XCTAssertEqual(note.content.field.stringValue, "fix this ")
        XCTAssertEqual(note.messageText?.selectedRange(), NSRange(location: 9, length: 0))
        XCTAssertNil(note.search.open)
        XCTAssertEqual(returns, [])
        try type("\r", in: note)
        XCTAssertEqual(returns, [false])
    }

    func testAWindowScreenshotPassesOverTheSessionList() throws {
        let note = try note([session("i", "Inbox")])
        window?.orderFrontRegardless()
        defer { window?.close() }
        try type("@", in: note)
        runTheMainQueue()
        XCTAssertTrue(note.search.list.panel.isPassedOverInWindowScreenshots)
    }

    private func list(_ sessions: [AgentDestination], complete: Bool = true, in note: LiveNotePopover) {
        note.setSessions(.init(destinations: sessions, complete: complete, fresh: complete))
    }

    func testAReturnBeforeTheSessionsAreListedPicksOnceTheyAre() throws {
        let note = try note(nil, on: .session(session("r", "Release")))
        try type("@inbox\rfix this", in: note)
        list([session("r", "Release")], complete: false, in: note)
        XCTAssertEqual(note.target.session?.id, "r")
        list([session("i", "Inbox"), session("r", "Release")], in: note)
        XCTAssertEqual(note.target.session?.id, "i")
        XCTAssertEqual(note.content.field.stringValue, "fix this")
        XCTAssertEqual(returns, [])
    }

    func testKeysAfterAReturnThatWaitsStayInOrder() throws {
        let inbox = session("i", "Lead inbox"), release = session("r", "Release")
        let note = try note(nil, on: .session(release))
        try type("fix @lead inbox\rthis\r", in: note)
        XCTAssertEqual(returns, [])
        list([inbox, release], in: note)
        XCTAssertEqual(note.target.session?.id, "i")
        XCTAssertEqual(note.content.field.stringValue, "fix this")
        XCTAssertEqual(returns, [false])

        let sends = try self.note(nil, on: .session(release))
        try type("fix @lead", in: sends)
        try type("\r", .command, in: sends)
        XCTAssertEqual(returns, [])
        list([inbox, release], in: sends)
        XCTAssertEqual(sends.target.session?.id, "i")
        XCTAssertEqual(returns, [true])
    }

    func testAReturnThatWaitedAndFoundNoSessionSendsNothing() throws {
        let release = session("r", "Release")
        for name in ["@zebra", "@zebra crossing"] {
            let listed = try note(nil, on: .session(release))
            try type(name + "\r now\r", in: listed)
            list([release], in: listed)
            XCTAssertEqual(listed.content.field.stringValue, name + " now")
            XCTAssertEqual(listed.target.session?.id, "r")
            XCTAssertEqual(returns, [])

            let neverListed = try note(nil, on: .session(release))
            try type(name + "\r now\r", in: neverListed)
            runTheMainQueue(within: AnnotatorToolbar.keysForMessageWait + 1) { neverListed.waitingReturn == nil }
            XCTAssertNil(neverListed.waitingReturn)
            XCTAssertEqual(neverListed.content.field.stringValue, name + " now")
            XCTAssertEqual(returns, [])
        }
    }

    func testAReturnPicksNoMatchThatOnlyAnUnfinishedListGave() throws {
        let inbox = session("i", "Inbox"), scroll = session("s", "Fix inbox scroll")
        for listedFirst in [false, true] {
            let note = try note(nil)
            if listedFirst { list([scroll], complete: false, in: note) }
            try type("@inbox\rthis", in: note)
            list([scroll], complete: false, in: note)
            XCTAssertNotNil(note.waitingReturn)
            list([scroll, inbox], in: note)
            XCTAssertEqual(note.target.session?.id, "i")
            XCTAssertEqual(note.content.field.stringValue, "this")
        }

        let seen = try note(nil, on: .session(session("r", "Release")))
        list([scroll], complete: false, in: seen)
        try type("@inb\rthis\r", in: seen)
        var newer = inbox
        newer.lastUsed = Date(timeIntervalSince1970: 1000)
        list([newer, scroll, session("r", "Release")], in: seen)
        XCTAssertEqual(seen.target.session?.id, "r", "another row took the highlight, and the words are not its title")
        XCTAssertEqual(returns, [])
    }

    func testATitleThatStartsALongerOneIsNotPickedFromAnUnfinishedList() throws {
        let release = session("r", "Release"), lead = session("l", "Lead"), inbox = session("i", "Lead inbox")
        let note = try note(nil, on: .session(release))
        try type("@lead inbox\r", in: note)
        list([lead, release], complete: false, in: note)
        runTheMainQueue()
        XCTAssertEqual(note.target.session?.id, "r")
        list([lead, inbox, release], in: note)
        XCTAssertEqual(note.target.session?.id, "i")
        XCTAssertEqual(returns, [])

        let onScreen = try self.note(nil, on: .session(release))
        try type("@claude design\r", in: onScreen)
        list([session("c", "Claude design"), release], in: onScreen)
        XCTAssertEqual(onScreen.target.session?.id, "c")
        XCTAssertEqual(returns, [])

        let never = try self.note(nil, on: .session(release))
        list([lead, release], complete: false, in: never)
        try type("@lead inbox\r\t\r", in: never)
        runTheMainQueue(within: AnnotatorToolbar.keysForMessageWait + 1) { never.waitingReturn == nil }
        XCTAssertNil(never.waitingReturn)
        XCTAssertEqual(returns, [])
    }

    func testAReturnNeverSendsToAnotherSessionThanTheOneHighlighted() throws {
        let release = session("r", "Release"), polish = session("p", "Polish Claude design")
        let lead = session("l", "Lead"), inbox = session("i", "Lead inbox")
        let cases = [("@claude design", [polish, release], [polish, release]), ("@lead inbox", [inbox, lead, release], [lead, release])]
        for (words, first, all) in cases {
            for flags in [NSEvent.ModifierFlags(), .command] {
                let note = try note(nil, on: .session(release))
                list(first, complete: false, in: note)
                try type(words, in: note)
                try type("\r", flags, in: note)
                XCTAssertNotNil(note.waitingReturn)
                list(all, in: note)
                XCTAssertNil(note.waitingReturn)
                XCTAssertEqual(returns, words == "@claude design" && flags == .command ? [true] : [], words)
                XCTAssertEqual(note.target.session?.id, words == "@claude design" ? "p" : "r")
            }
            let listedFirst = try note(nil, on: .session(release))
            list(first, complete: false, in: listedFirst)
            try type(words, in: listedFirst)
            list(all, in: listedFirst)
            runTheMainQueue()
            try type("\r", in: listedFirst)
            XCTAssertEqual(returns, [], words)
            XCTAssertEqual(listedFirst.target.session?.id, words == "@claude design" ? "p" : "r")
        }

        let seen = session("one", "Inbox")
        var newer = session("two", "Inbox")
        newer.lastUsed = Date(timeIntervalSince1970: 1000)
        let twins = try note(nil)
        list([seen], complete: false, in: twins)
        try type("@inbox\rthis\r", in: twins)
        list([newer, seen], in: twins)
        XCTAssertEqual(twins.target.session?.id, "one")
        XCTAssertEqual(returns, [false])
    }

    func testAfterAReturnWaitedInVainTheNextPicksFromWhatIsListed() throws {
        let note = try note(nil, on: .session(session("r", "Release")))
        try type("@claude fix this\r", in: note)
        runTheMainQueue(within: AnnotatorToolbar.keysForMessageWait + 1) { note.waitingReturn == nil }
        runTheMainQueue()
        XCTAssertEqual(returns, [])
        XCTAssertEqual(note.target, .responder(.claude))
        XCTAssertEqual(note.content.field.stringValue, "fix this")
        try type(" @2x icons\r", in: note)
        XCTAssertEqual(returns, [false])
    }

    func testReturnSendsNothingOnceTheHighlightedSessionIsGone() throws {
        let release = session("r", "Release"), inbox = session("i", "Lead inbox")
        for complete in [true, false] {
            let note = try note(nil, on: .session(release))
            list([inbox, release], complete: complete, in: note)
            try type("@lead inb", in: note)
            list([release], in: note)
            try type("\r", in: note)
            XCTAssertEqual(returns, [])
            XCTAssertEqual(note.target.session?.id, "r")
        }
    }

    func testAnArrowRightAfterAReturnThatWaitsTakesItBack() throws {
        let inbox = session("i", "Inbox"), scroll = session("s", "Fix inbox scroll")
        let note = try note(nil)
        list([scroll, inbox], complete: false, in: note)
        try type("@inb\r", in: note)
        XCTAssertNotNil(note.waitingReturn)
        try type("\u{F701}", in: note)
        XCTAssertNil(note.waitingReturn)
        let chosen = try XCTUnwrap(note.search.open?.highlightedRow)
        try type("\r", in: note)
        XCTAssertEqual(note.targetRowID, chosen.id)
        XCTAssertEqual(returns, [])
    }

    func testAClickOnARowKeepsTheWordsTypedAfterTheReturn() throws {
        let note = try note(nil)
        list([session("i", "Inbox")], complete: false, in: note)
        try type("@inb\rfix this", in: note)
        note.search.pickClicked(0)
        XCTAssertEqual(note.target.session?.id, "i")
        XCTAssertEqual(note.content.field.stringValue.trimmingCharacters(in: .whitespaces), "fix this")
        XCTAssertNil(note.waitingReturn)
    }

    func testLeavingTheFieldWhileAReturnWaitsClosesTheSearch() throws {
        let note = try note(nil)
        list([session("i", "Lead inbox")], complete: false, in: note)
        try type("fix @lead\rinbox", in: note)
        note.search.leavePickingNamed()
        XCTAssertNil(note.search.open)
        XCTAssertEqual(note.content.field.stringValue, "fix inbox")
        XCTAssertEqual(note.target.session?.id, "i")

        let onScreen = try self.note(nil, on: .session(session("r", "Release")))
        try type("@claude\rfix this\r", in: onScreen)
        onScreen.search.leavePickingNamed()
        XCTAssertEqual(onScreen.target, .responder(.claude))
        XCTAssertEqual(onScreen.content.field.stringValue, "fix this")
        XCTAssertEqual(returns, [])

        let caret = try self.note(nil, on: .session(session("r", "Release")))
        try type("@claude fix this", in: caret)
        caret.messageText?.setSelectedRange(NSRange(location: 0, length: 0))
        runTheMainQueue()
        XCTAssertEqual(caret.target, .responder(.claude))
        XCTAssertEqual(caret.content.field.stringValue, "fix this")

        let named = try self.note(nil, on: .session(session("r", "Release")))
        try type("@claude fix this", in: named)
        named.search.leavePickingNamed()
        XCTAssertEqual(named.target, .responder(.claude))
        XCTAssertEqual(named.content.field.stringValue, "fix this")
    }

    func testWordsAfterAnAtThatNameNoSessionSendOnceTheSessionsAreListed() throws {
        let note = try note(nil)
        try type("make the @2x icons", in: note)
        list([session("i", "Inbox")], in: note)
        try type("\r", in: note)
        XCTAssertEqual(returns, [false])
        XCTAssertEqual(note.content.field.stringValue, "make the @2x icons")

        let waited = try self.note(nil)
        try type("make the @2x icons\r", in: waited)
        list([session("i", "Inbox")], in: waited)
        XCTAssertEqual(returns, [])
        try type("\r", in: waited)
        XCTAssertEqual(returns, [false])
    }

    func testAReturnStopsWaitingOnEscOrCommandWAndWhenTheFieldIsLeft() throws {
        let sessions = [session("i", "Inbox"), session("r", "Release")]
        let ways: [(left: String, leave: (LiveNotePopover) throws -> Void)] = [
            ("fix ", { try self.type("\u{1B}", in: $0) }),
            ("fix ", { try self.type("w", .command, in: $0) }),
            ("fix ", { $0.search.cancel() }),
            ("fix @inbox this", { $0.search.leavePickingNamed() }),
            ("another pin", { $0.put("another pin") }),
            ("fix @inbox this", { $0.dismiss() }),
        ]
        for (left, leave) in ways {
            let note = try note(nil, on: .session(sessions[1]))
            try type("fix @inbox\rthat\u{7F}\u{7F}is\r", in: note)
            XCTAssertNotNil(note.waitingReturn)
            try leave(note)
            XCTAssertNil(note.waitingReturn)
            list(sessions, in: note)
            runTheMainQueue()
            XCTAssertEqual(note.content.field.stringValue.trimmingCharacters(in: .whitespaces), left.trimmingCharacters(in: .whitespaces))
            XCTAssertNotEqual(note.target.session?.id, "i")
            XCTAssertEqual(returns, [])
            XCTAssertEqual(escapes, 0)
        }
    }

    func testCommandReturnPicksAndSends() throws {
        let note = try note([session("i", "Inbox"), session("r", "Release")])
        try type("fix this @inb", in: note)
        try type("\r", .command, in: note)
        XCTAssertEqual(note.target.session?.id, "i")
        XCTAssertEqual(note.content.field.stringValue, "fix this ")
        XCTAssertEqual(returns, [true])
    }

    func testAnAtAloneKeepsTheTargetAndGoes() throws {
        for key in ["\r", "\t", "\u{1B}"] {
            let note = try note([session("i", "Inbox"), session("r", "Release")], on: .session(session("r", "Release")))
            try type("fix @", in: note)
            try type("@", isRepeat: true, in: note)
            XCTAssertEqual(note.content.field.stringValue, "fix @", "held down, it is typed once")
            try type(key, in: note)
            XCTAssertEqual(note.target.session?.id, "r")
            XCTAssertEqual(note.content.field.stringValue, "fix ")
            XCTAssertNil(note.search.open)
            XCTAssertEqual(returns, [])
            XCTAssertEqual(escapes, 0)
        }
    }

    func testAWholeNameTypedOnPicksItsSessionWithNoReturn() throws {
        let note = try note([session("i", "Inbox"), session("r", "Release")])
        try type("@inbox please fix this", in: note)
        runTheMainQueue()
        XCTAssertEqual(note.target.session?.id, "i")
        XCTAssertEqual(note.content.field.stringValue, "please fix this")
    }

    func testANameNoSessionHasIsNotSentToTheTarget() throws {
        let note = try note([session("i", "Inbox")])
        try type("@zebra", in: note)
        try type("\r", .command, in: note)
        XCTAssertEqual(returns, [])
        XCTAssertEqual(note.content.field.stringValue, "@zebra")
    }

    func testAnAgentOnTheScreenIsFoundByItsNameAheadOfSessions() throws {
        let release = session("r", "Release")
        let other = try note([release, session("c", "Ask Claude")], on: .session(release))
        try type("@claude\r", in: other)
        XCTAssertEqual(other.target, .responder(.claude))

        let named = session("c", "Claude")
        let stays = try note([release, named], on: .session(named))
        try type("@claude\r", in: stays)
        XCTAssertEqual(stays.target.session?.id, "c")

        let byHeader = try note([release], on: .session(release))
        try type("@screen", in: byHeader)
        XCTAssertEqual(byHeader.search.open?.matches.rows.count, 0)
    }

    func testLeavingTheFieldKeepsPartOfANameAndPicksAWholeOne() throws {
        let cases: [(typed: String, left: String, target: String?)] = [("fix @", "fix ", nil), ("fix @inb", "fix @inb", nil), ("fix @inbox", "fix ", "i")]
        for (typed, left, target) in cases {
            let note = try note([session("i", "Inbox"), session("r", "Release")])
            try type(typed, in: note)
            note.search.leavePickingNamed()
            XCTAssertEqual(note.content.field.stringValue, left)
            XCTAssertEqual(note.target.session?.id, target)
            XCTAssertNil(note.search.open)
        }
    }

    func testAnotherPinsWordsEndTheSearch() throws {
        let note = try note([session("i", "Inbox")])
        try type("@inb", in: note)
        note.put("another pin")
        XCTAssertNil(note.search.open)
        try type("\r", in: note)
        XCTAssertEqual(note.content.field.stringValue, "another pin")
        XCTAssertEqual(note.target, .responder(.claude))
    }

    func testAPickThatWaitsGoesWithThePinItWasTypedOn() throws {
        let note = try note([session("i", "Inbox")])
        try type("@inbox fix", in: note)
        note.put("another pin")
        runTheMainQueue()
        XCTAssertEqual(note.target, .responder(.claude))
        XCTAssertEqual(note.content.field.stringValue, "another pin")
    }

    func testASecondAtKeepsTheSessionNamedBeforeIt() throws {
        let note = try note([session("i", "Inbox"), session("r", "Release")])
        try type("@inbox @", in: note)
        runTheMainQueue()
        XCTAssertEqual(note.target.session?.id, "i")
    }

    func testAPressOnARowPicksIt() throws {
        let note = try note([session("i", "Inbox"), session("r", "Release")])
        try type("@inb", in: note)
        let list = note.search.list.globalFrame
        XCTAssertFalse(note.pressList(at: CGPoint(x: list.midX, y: list.maxY + 20)))
        XCTAssertTrue(note.pressList(at: CGPoint(x: list.midX, y: list.maxY - 16)))
        XCTAssertEqual(note.target.session?.id, "i")
        XCTAssertEqual(note.content.field.stringValue, "")
    }
}
