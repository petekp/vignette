import Combine
import XCTest

@MainActor
final class ToolbarAtClosingTests: AtSearchTestCase {
    func testTheNameThatComesBackIsTheOneThatStaysInEveryOrderOfQuickKeys() throws {
        let searches = ["@\r", "@\u{1B}", "@in\r", "@in\u{1B}"]
        for first in searches {
            for second in searches {
                for pauses in [false, true] {
                    let toolbar = AnnotatorToolbar(), model = toolbar.model
                    var namesBack: [String?] = []
                    let reader = model.$searching.dropFirst().sink { if !$0 { namesBack.append(model.target?.id) } }
                    _ = try typing([session("vignette"), session("Inbox")], in: toolbar)
                    for key in first + second {
                        try type(String(key), in: toolbar)
                        if pauses { runTheMainQueue() }
                    }
                    runTheMainQueue()
                    let picks = [first, first + second].map { $0.contains("@in\r") ? "Inbox" : "vignette" }
                    XCTAssertEqual(namesBack.last, picks.last, "\(first) \(second)")
                    if pauses { XCTAssertEqual(namesBack, picks, "\(first) \(second)") }
                    XCTAssertEqual(model.message, "")
                    reader.cancel()
                }
            }
        }
    }

    func testAnAtAloneNeverStaysAndReturnOrTabKeepsTheSessionWhileCmdReturnSendsToIt() throws {
        let closings: [(String, (AnnotatorToolbar, NSTextView) throws -> Void)] = [
            ("Return", { toolbar, _ in try self.type("\r", in: toolbar) }),
            ("the field's own submit", { toolbar, _ in toolbar.searchField.text.doCommand(by: #selector(NSResponder.insertNewline(_:))) }),
            ("Tab", { toolbar, _ in try self.type("\t", in: toolbar) }),
            ("Esc", { toolbar, _ in try self.type("\u{1B}", in: toolbar) }),
            ("the caret leaving", { toolbar, _ in toolbar.searchField.text.doCommand(by: #selector(NSResponder.moveLeft(_:))) }),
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
            XCTAssertEqual(toolbar.messageText?.selectedRange(), NSRange(location: 4, length: 0), name)
        }
    }

    func testARowAnArrowChoseAfterAnAtAloneIsTheOneReturnPicks() throws {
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
        XCTAssertEqual(sent, [])
        XCTAssertEqual(model.target?.id, chosen)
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

    func testTheKeysGoingToThePicturePickASessionNamedInFullOrCancelAndToAnotherAppKeepTheLetters() throws {
        for (typed, toPicture, target, message) in [("fix @inbox", true, "Inbox", "fix "), ("fix @inbox", false, "vignette", "fix @inbox"),
                                                    ("fix @inb", true, "vignette", "fix "), ("fix @zzz", true, "vignette", "fix ")] {
            let toolbar = AnnotatorToolbar(), model = toolbar.model
            _ = try typing([session("vignette"), session("Inbox")], in: toolbar)
            toolbar.editorHasKeys = { toPicture }
            try type(typed, in: toolbar)
            toolbar.fieldLostKeys()
            runTheMainQueue()
            XCTAssertNil(toolbar.atSearch)
            XCTAssertEqual(model.target?.id, target, typed)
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
            _ = toolbar.keyOnImage(try key("@"), inNote: false)
            if last.keyCode != 53 { _ = toolbar.keyOnImage(last, inNote: false) }
            waitForKeysToLeaveTheImage(toolbar)
            if last.keyCode == 53 { toolbar.panel.sendEvent(last) }
            runTheMainQueue()
            XCTAssertNil(toolbar.atSearch)
            XCTAssertEqual(sent, [], "the session had not been seen yet")
            XCTAssertEqual(model.message, "fix this ")
            XCTAssertEqual(model.fieldReturn == .send, sends)
        }
    }

    func testAWordBeingComposedAfterATitleIsNeverTakenOut() throws {
        let toolbar = AnnotatorToolbar(), model = toolbar.model
        _ = try typing([session("vignette"), session("Inbox")], in: toolbar)
        toolbar.editorHasKeys = { true }
        try type("@inbox ", in: toolbar)
        toolbar.searchField.text.setMarkedText("なお", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        toolbar.fieldLostKeys()
        runTheMainQueue()
        XCTAssertEqual(model.message, "なお")
        XCTAssertEqual(model.target?.id, "Inbox")
    }

    func testAnArrowPastTheLettersCancelsAndBackspaceBeforeThemTakesTheAtAlone() throws {
        for (command, message) in [(#selector(NSResponder.moveLeft(_:)), "ask  this"), (#selector(NSResponder.moveRight(_:)), "ask  this"),
                                   (#selector(NSResponder.deleteBackward(_:)), "ask in this"),
                                   (#selector(NSResponder.deleteWordBackward(_:)), "ask in this")] {
            let toolbar = AnnotatorToolbar(), letters = toolbar.searchField.text
            let editor = try typing([session("vignette"), session("Inbox")], in: toolbar)
            editor.insertText("ask  this", replacementRange: editor.selectedRange())
            editor.setSelectedRange(NSRange(location: 4, length: 0))
            try type("@in", in: toolbar)
            if command != #selector(NSResponder.moveRight(_:)) { letters.setSelectedRange(NSRange(location: 0, length: 0)) }
            letters.doCommand(by: command)
            XCTAssertNil(toolbar.atSearch)
            XCTAssertEqual(toolbar.model.message, message)
            XCTAssertEqual(toolbar.messageText?.selectedRange(), NSRange(location: 4, length: 0))
            XCTAssertEqual(toolbar.model.target?.id, "vignette")
        }
    }

    func testTheKeysReturningToTheMessageOutsideASearchCancelItAndKeepWhatIsTypedThere() throws {
        for (typed, message) in [("", "fix "), ("x", "x@in")] {
            let toolbar = AnnotatorToolbar()
            _ = try typing([session("vignette"), session("Inbox")], in: toolbar)
            try type("fix @in", in: toolbar)
            toolbar.panel.makeFirstResponder(toolbar.messageField)
            try type(typed, in: toolbar)
            runTheMainQueue()
            XCTAssertNil(toolbar.atSearch)
            XCTAssertEqual(toolbar.model.message, message)
            XCTAssertEqual(toolbar.messageText?.selectedRange(), NSRange(location: 4, length: 0))
            XCTAssertEqual(toolbar.model.target?.id, "vignette")
        }
    }

    func testSelectingAllDuringASearchSelectsTheLettersAloneAndTypingSearchesAnew() throws {
        let toolbar = AnnotatorToolbar()
        _ = try typing([session("vignette"), session("Inbox"), session("munari")], in: toolbar)
        try type("fix this @in", in: toolbar)
        toolbar.panel.firstResponder?.tryToPerform(#selector(NSText.selectAll(_:)), with: nil)
        try type("mun", in: toolbar)
        XCTAssertEqual(toolbar.atSearch?.highlightedRow?.id, "munari")
        XCTAssertEqual(toolbar.message, "fix this @mun")
    }

    func testLettersOfASearchNeverReachAnotherImagesMessage() throws {
        let toolbar = AnnotatorToolbar(), model = toolbar.model
        _ = try typing([session("vignette"), session("Inbox")], in: toolbar)
        try type("@in", in: toolbar)
        model.restore(message: "another card")
        model.begin(replyTo: nil, carryingTarget: true)
        runTheMainQueue()
        XCTAssertNil(toolbar.atSearch)
        XCTAssertEqual(model.message, "another card")
    }

    func testUndoDuringASearchTakesItBackAndTheNextUndoTheWordsBeforeIt() throws {
        let toolbar = AnnotatorToolbar(), model = toolbar.model
        _ = try typing([session("vignette"), session("Inbox")], in: toolbar)
        var core = EditorCore()
        _ = core.reduce(.open(Drawing(key: "/tmp/shot.png", pixels: PixelSize(width: 1000, height: 600), pointScale: 1, marks: []),
                              style: .standard, metrics: .standard, markStyle: .standard))
        model.onMessageChanged = { _ = core.reduce(.messageChanged(model.message, .typing)) }
        toolbar.onMessageTypingEnded = { _ = core.reduce(.messageTypingEnded) }
        try type("fix @in", in: toolbar)
        XCTAssertTrue(toolbar.undoSearch())
        XCTAssertEqual(core.message, "fix ")
        XCTAssertFalse(toolbar.undoSearch())
        core.key(.character("z"), .command)
        XCTAssertEqual(core.message, "")
    }

    func testUndoAfterEscBringsBackTheLettersAloneAndNeverAnAtAlone() throws {
        for (typed, steps) in [("fix @inb\u{1B}now", ["fix ", "fix @inb", ""]), ("fix @\u{1B}now", [""])] {
            let toolbar = AnnotatorToolbar(), model = toolbar.model
            _ = try typing([session("vignette"), session("Inbox")], in: toolbar)
            var core = EditorCore()
            _ = core.reduce(.open(Drawing(key: "/tmp/shot.png", pixels: PixelSize(width: 1000, height: 600), pointScale: 1, marks: []),
                                  style: .standard, metrics: .standard, markStyle: .standard))
            model.onMessageChanged = { _ = core.reduce(.messageChanged(model.message, .typing)) }
            toolbar.onMessageTypingEnded = { _ = core.reduce(.messageTypingEnded) }
            try type(typed, in: toolbar)
            XCTAssertEqual(core.message, "fix now")
            for step in steps {
                core.key(.character("z"), .command)
                XCTAssertEqual(core.message, step)
            }
        }
    }

    func testAHeldCmdReturnActsOnce() throws {
        let toolbar = AnnotatorToolbar()
        var sent = 0
        toolbar.onSend = { _ in sent += 1 }
        _ = try typing([session("vignette"), session("Inbox")], in: toolbar)
        XCTAssertTrue(toolbar.panel.performKeyEquivalent(with: try key("\r", code: 36, .command, isRepeat: true)))
        XCTAssertEqual(sent, 0)
        XCTAssertTrue(toolbar.panel.performKeyEquivalent(with: try key("\r", code: 36, .command)))
        XCTAssertEqual(sent, 1)
    }
}
