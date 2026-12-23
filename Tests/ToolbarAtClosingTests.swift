import XCTest

@MainActor
final class ToolbarAtClosingTests: AtSearchTestCase {
    func testAnAtAloneNeverStaysAndReturnOrTabKeepsTheSessionWhileCmdReturnSendsToIt() throws {
        let closings: [(String, (AnnotatorToolbar, NSTextView) throws -> Void)] = [
            ("Return", { toolbar, _ in try self.type("\r", in: toolbar) }),
            ("the field's own submit", { _, editor in editor.doCommand(by: #selector(NSResponder.insertNewline(_:))) }),
            ("Tab", { toolbar, _ in try self.type("\t", in: toolbar) }),
            ("Esc", { toolbar, _ in try self.type("\u{1B}", in: toolbar) }),
            ("the caret leaving", { _, editor in editor.setSelectedRange(NSRange(location: 0, length: 0)) }),
            ("leaving", { toolbar, _ in toolbar.leaveSearch() }),
            ("Cmd+Return", { toolbar, _ in toolbar.sendFromMessage() })
        ]
        for (name, close) in closings {
            let toolbar = AnnotatorToolbar(), model = toolbar.model
            var sent: [String] = []
            toolbar.onSend = { sent.append("\($0.id): \(model.message)") }
            let editor = try typing([session("vignette"), session("Inbox")], in: toolbar)
            try type("fix @", in: toolbar)
            XCTAssertNil(toolbar.atSearch?.highlightedRow)
            try close(toolbar, editor)
            runTheMainQueue()
            XCTAssertNil(toolbar.atSearch, name)
            XCTAssertEqual(editor.string, "fix ", name)
            XCTAssertEqual(model.message, "fix ", name)
            XCTAssertEqual(model.target?.id, "vignette", name)
            XCTAssertEqual(sent, name == "Cmd+Return" ? ["vignette: fix "] : [], name)
            guard !["the caret leaving", "leaving"].contains(name) else { continue }
            if name != "the field's own submit" { XCTAssertEqual(editor.selectedRange(), NSRange(location: 4, length: 0), name) }
        }
    }

    func testARowAnArrowChoseAfterAnAtAloneIsTheOneReturnSendsTo() throws {
        let toolbar = AnnotatorToolbar(), model = toolbar.model
        var sent: [String] = []
        toolbar.onSend = { sent.append($0.id) }
        let list = [session("vignette"), session("Inbox")]
        _ = try typing(list, in: toolbar)
        try type("@", in: toolbar)
        model.answered(listing(list + [session("munari")]))
        XCTAssertNil(toolbar.atSearch?.highlightedRow)
        try type("\u{F701}", in: toolbar)
        let chosen = try XCTUnwrap(toolbar.atSearch?.highlightedRow?.id)
        try type("\r", in: toolbar)
        XCTAssertEqual(sent, [chosen])
    }

    func testAfterTheListClosesTheNextLettersAreTheMessageAndOnlyAKeptSessionIsSentTo() throws {
        for (key, sends) in [("\u{1B}", false), ("\r", true)] {
            let toolbar = AnnotatorToolbar(), model = toolbar.model
            var tools: [EditorCore.Tool] = []
            toolbar.onTool = { tools.append($0) }
            let editor = try typing([session("vignette"), session("Inbox")], in: toolbar)
            model.tookKeysOnOpen = true
            try type("@" + key, in: toolbar)
            XCTAssertEqual(model.fieldReturn == .send, sends)
            let page = try self.key("\u{F702}", code: 123, [.numericPad, .function])
            XCTAssertFalse(toolbar.keyDown(page), "an arrow must not open the next card")
            try type("arrow", in: toolbar)
            XCTAssertEqual(editor.string, "arrow")
            XCTAssertEqual(tools, [])
            XCTAssertEqual(model.fieldReturn, .send)
        }
    }

    func testAHeldReturnTabOrEscDoesNothingMoreOnceItClosedTheList() throws {
        for (character, code) in [("\r", UInt16(36)), ("\t", 48), ("\u{1B}", 53)] {
            let toolbar = AnnotatorToolbar()
            _ = try typing([session("vignette"), session("Inbox")], in: toolbar)
            try type("@", in: toolbar)
            XCTAssertTrue(toolbar.searchKeyDown(try key("@", isRepeat: true)), "a held @ types one")
            XCTAssertTrue(toolbar.searchKeyDown(try key(character, code: code)))
            XCTAssertNil(toolbar.atSearch)
            XCTAssertTrue(toolbar.searchKeyDown(try key(character, code: code, isRepeat: true)))
            XCTAssertFalse(toolbar.searchKeyDown(try key(character, code: code)), "pressed again, it is the field's")
        }
    }

    func testLeavingPicksASessionNamedInFullAndKeepsOtherLetters() throws {
        for (typed, target, message) in [("fix @inbox", "Inbox", "fix "), ("fix @inb", "vignette", "fix @inb"), ("fix @zzz", "vignette", "fix @zzz")] {
            let toolbar = AnnotatorToolbar(), model = toolbar.model
            let editor = try typing([session("vignette"), session("Inbox")], in: toolbar)
            try type(typed, in: toolbar)
            toolbar.leaveSearch()
            XCTAssertNil(toolbar.atSearch)
            XCTAssertEqual(model.target?.id, target, typed)
            XCTAssertEqual(editor.string, message)
            XCTAssertEqual(model.message, message)
        }
    }

    func testOfSessionsWithOneTitleTheOneOnTheBarIsHighlighted() throws {
        var older = session("older"), newer = session("newer")
        for title in ["Inbox"] { older.hostLabel = title; newer.hostLabel = title }
        older.lastUsed = Date(timeIntervalSinceNow: -60)
        newer.lastUsed = Date()
        for target in [older, newer] {
            let toolbar = AnnotatorToolbar()
            _ = try typing([target, target.id == "older" ? newer : older, session("vignette")], in: toolbar)
            try type("@inb", in: toolbar)
            XCTAssertNotNil(toolbar.atSearch?.highlightedRow)
            try type("ox", in: toolbar)
            XCTAssertEqual(toolbar.atSearch?.highlightedRow?.id, target.id)
        }
    }

    func testAnAtAloneOnTheImageTurnsBackToAnUnsentMessage() throws {
        for (last, sends) in [(try key("\r", code: 36, .command), true), (try key("\r", code: 36), true), (try key("\u{1B}", code: 53), false)] {
            let toolbar = AnnotatorToolbar(), model = toolbar.model
            var sent: [String] = []
            toolbar.onSend = { sent.append($0.id) }
            _ = try typing([session("vignette"), session("Inbox")], in: toolbar)
            model.restore(message: "fix this")
            runTheMainQueue()
            _ = toolbar.keyOnImage(try key("@"), startsNote: false)
            if last.keyCode != 53 { _ = toolbar.keyOnImage(last, startsNote: false) }
            runTimersDue(within: 0.2)
            if last.keyCode == 53 { toolbar.panel.sendEvent(last) }
            runTheMainQueue()
            XCTAssertNil(toolbar.atSearch)
            XCTAssertEqual(sent, [], "the session had not been seen yet")
            XCTAssertEqual(model.message, "fix this ")
            XCTAssertEqual(model.fieldReturn == .send, sends)
        }
    }
}
