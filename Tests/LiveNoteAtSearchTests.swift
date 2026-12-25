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

    private func note(_ sessions: [AgentDestination], on target: LiveNotePopover.Target = .responder(.claude)) throws -> LiveNotePopover {
        let note = LiveNotePopover(at: PopoverPlace(at: .zero, edge: .below, body: .zero, foot: .zero), target: target)
        let window = KeyWindow(contentRect: CGRect(x: 200, y: 400, width: 400, height: 200), styleMask: .borderless, backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = note.content
        self.window = window
        XCTAssertTrue(window.makeFirstResponder(note.content.field))
        note.setSessions(.init(destinations: sessions, complete: true, fresh: true))
        returns = []
        escapes = 0
        note.onReturn = { [weak self] in self?.returns.append($0) }
        note.onEscape = { [weak self] in self?.escapes += 1 }
        return note
    }

    private func type(_ keys: String, _ flags: NSEvent.ModifierFlags = [], isRepeat: Bool = false, in note: LiveNotePopover) throws {
        let codes: [Character: UInt16] = ["\r": 36, "\t": 48, "\u{1B}": 53]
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
