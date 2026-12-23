import XCTest

@MainActor
final class ToolbarAtSearchTests: XCTestCase {
    private func session(_ id: String) -> AgentDestination {
        AgentDestination(id: id, name: id, address: .claudeSession(id), lastUsed: Date(timeIntervalSince1970: 0))
    }

    private func typing(_ list: [AgentDestination], in toolbar: AnnotatorToolbar) throws -> NSTextView {
        let focus = HerdrFocus(pane: "p", tab: "t", agents: [.init(pane: "p", session: list[0].id, tab: "t")])
        toolbar.model.shown = true
        toolbar.model.begin(replyTo: nil, carryingTarget: false)
        toolbar.model.answered(DestinationChoice.choose(
            .init(destinations: list, complete: true, fresh: true, herdr: focus), for: .send(cameFrom: nil)))
        XCTAssertEqual(toolbar.model.target?.id, list[0].id)
        toolbar.place(below: NSRect(x: 60, y: 373, width: 1257, height: 333), gap: 9)
        toolbar.panel.contentView?.layoutSubtreeIfNeeded()
        runTheMainQueue()
        func field(in view: NSView) -> NSTextField? {
            if let field = view as? NSTextField, field.isEditable { return field }
            return view.subviews.lazy.compactMap(field(in:)).first
        }
        let message = try XCTUnwrap(toolbar.panel.contentView.flatMap(field(in:)))
        XCTAssertTrue(toolbar.panel.makeFirstResponder(message))
        return try XCTUnwrap(message.currentEditor() as? NSTextView)
    }

    private func listing(_ list: [AgentDestination]) -> DestinationChoice.Answer {
        DestinationChoice.choose(.init(destinations: list, complete: true, fresh: true), for: .send(cameFrom: nil))
    }

    private func type(_ keys: String, in toolbar: AnnotatorToolbar) throws {
        for key in keys {
            let codes: [Character: UInt16] = ["\r": 36, "\t": 48, "\u{1B}": 53, "\u{F701}": 125]
            let flags: NSEvent.ModifierFlags = key == "\u{F701}" ? [.numericPad, .function] : []
            toolbar.panel.sendEvent(try XCTUnwrap(NSEvent.keyEvent(
                with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: toolbar.panel.windowNumber, context: nil,
                characters: String(key), charactersIgnoringModifiers: String(key), isARepeat: false, keyCode: codes[key] ?? 0)))
        }
    }

    func testReturnAfterAnAtsWordsSendsToTheHighlightedSessionAndToNoneWhenNothingMatches() throws {
        let toolbar = AnnotatorToolbar(), model = toolbar.model
        var sent: [String] = []
        toolbar.onSend = { sent.append("\($0.id): \(model.message)") }
        let editor = try typing([session("vignette"), session("Inbox"), session("munari")], in: toolbar)
        try type("fix this @inbox", in: toolbar)
        XCTAssertEqual(toolbar.atSearch?.highlightedRow?.id, "Inbox")
        XCTAssertEqual(model.target?.id, "vignette", "nothing is picked while typing")
        try type("\r", in: toolbar)
        XCTAssertEqual(sent, ["Inbox: fix this "])

        try type("@zzz\r", in: toolbar)
        toolbar.sendFromMessage()
        XCTAssertEqual(sent.count, 1, "no session matches, so nothing is sent")
        XCTAssertEqual(editor.string, "fix this @zzz")

        try type("\u{1B}", in: toolbar)
        XCTAssertNil(toolbar.atSearch)
        XCTAssertEqual(editor.string, "fix this @zzz", "Esc keeps the words")
    }

    func testTheFieldsOwnSubmitSendsToTheHighlightedSessionAndACorrectedNameIsListedAgain() throws {
        let toolbar = AnnotatorToolbar()
        var sent: [String] = []
        toolbar.onSend = { sent.append($0.id) }
        let editor = try typing([session("vignette"), session("Inbox"), session("munari")], in: toolbar)
        try type("@zzz", in: toolbar)
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(sent, [])

        editor.insertText("@inbxo ", replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
        XCTAssertNil(toolbar.atSearch)
        editor.insertText("ox", replacementRange: NSRange(location: 4, length: 3))
        XCTAssertEqual(toolbar.atSearch?.highlightedRow?.id, "Inbox")
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(sent, ["Inbox"])
    }

    func testTabPicksTheHighlightedSessionAndStaysInTheMessageOnlyOnTheImageTheAtWasTypedOn() throws {
        let toolbar = AnnotatorToolbar(), model = toolbar.model
        var sent = 0
        toolbar.onSend = { _ in sent += 1 }
        let editor = try typing([session("vignette"), session("Inbox"), session("munari")], in: toolbar)
        editor.insertText("ask  about this", replacementRange: editor.selectedRange())
        editor.setSelectedRange(NSRange(location: 4, length: 0))
        try type("@mun\t", in: toolbar)
        XCTAssertEqual(model.target?.id, "munari")
        XCTAssertEqual(editor.string, "ask  about this")
        XCTAssertEqual(model.message, "ask  about this")
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 4, length: 0))

        try type("@inbox", in: toolbar)
        XCTAssertNotNil(toolbar.atSearch)
        model.begin(replyTo: nil, carryingTarget: true)
        XCTAssertNil(toolbar.atSearch)
        XCTAssertEqual(model.target?.id, "munari")
        XCTAssertEqual(sent, 0)
    }

    func testAWholeTitleAndAWordAfterItPickTheSessionAndKeepEveryLetterAndTheCaret() throws {
        let toolbar = AnnotatorToolbar(), model = toolbar.model
        var sent: [String] = []
        toolbar.onSend = { sent.append("\($0.id): \(model.message)") }
        let editor = try typing([session("vignette"), session("Inbox"), session("munari")], in: toolbar)
        editor.insertText("ask  about this", replacementRange: editor.selectedRange())
        editor.setSelectedRange(NSRange(location: 4, length: 0))
        try type("@inbox ", in: toolbar)
        runTheMainQueue()
        XCTAssertEqual(model.target?.id, "vignette")
        try type("p", in: toolbar)
        runTheMainQueue()
        XCTAssertEqual(model.target?.id, "Inbox")
        XCTAssertNil(toolbar.atSearch)
        XCTAssertEqual(editor.string, "ask p about this")
        XCTAssertEqual(model.message, "ask p about this")
        XCTAssertEqual(editor.selectedRange(), NSRange(location: 5, length: 0))

        try type("lease @munari then this\r", in: toolbar)
        XCTAssertEqual(sent, ["munari: ask please then this about this"], "typed with no turn between the keys")
    }

    func testReturnStraightAfterTheLetterThatNamesASessionSendsThere() throws {
        for submit in [{ (toolbar: AnnotatorToolbar, _: NSTextView) in toolbar.sendFromMessage() },
                       { _, editor in editor.doCommand(by: #selector(NSResponder.insertNewline(_:))) }] {
            let toolbar = AnnotatorToolbar(), model = toolbar.model
            var sent: [String] = []
            toolbar.onSend = { sent.append("\($0.id): \(model.message)") }
            let editor = try typing([session("vignette"), session("Inbox")], in: toolbar)
            try type("@inbox p", in: toolbar)
            submit(toolbar, editor)
            XCTAssertEqual(sent, ["Inbox: p"])
        }
    }

    func testAPartOfATitleAndTheWordsAfterEscStayPlainWords() throws {
        for (typed, message) in [("@2x icons look off", "@2x icons look off"), ("@media query for this", "@media query for this"),
                                 ("@inb please", "@inb please"), ("@inbox-old please", "@inbox-old please"),
                                 ("@inbox\u{1B} please fix", "@inbox please fix"), ("look @ inbox review", "look @ inbox review"),
                                 ("@- inbox fix", "@- inbox fix")] {
            let toolbar = AnnotatorToolbar()
            let editor = try typing([session("vignette"), session("Inbox"), session("Media library")], in: toolbar)
            try type(typed, in: toolbar)
            runTheMainQueue()
            XCTAssertEqual(editor.string, message)
            XCTAssertEqual(toolbar.model.target?.id, "vignette", typed)
        }
    }

    func testTheLongestTitleIsNamedAndAnArrowChoosesAmongSessionsWithOneTitle() throws {
        func target(after keys: String, among list: [AgentDestination]) throws -> String? {
            let toolbar = AnnotatorToolbar()
            let editor = try typing(list, in: toolbar)
            try type(keys, in: toolbar)
            runTheMainQueue()
            return "\(toolbar.model.target?.id ?? "none"): \(editor.string)"
        }
        let long = [session("vignette"), session("Inbox"), session("Inbox mods")]
        XCTAssertEqual(try target(after: "@inbox mo", among: long), "vignette: @inbox mo")
        XCTAssertEqual(try target(after: "@inbox mods fail", among: long), "Inbox mods: fail")
        XCTAssertEqual(try target(after: "@inbox more", among: long), "Inbox: more")

        var newer = session("newer"), older = session("older")
        newer.hostLabel = "Inbox"
        newer.lastUsed = Date()
        older.hostLabel = "Inbox"
        older.lastUsed = Date(timeIntervalSinceNow: -60)
        let twins = [session("vignette"), newer, older]
        XCTAssertEqual(try target(after: "@inbox fix", among: twins), "newer: fix")
        XCTAssertEqual(try target(after: "@inbox\u{F701} fix", among: twins), "older: fix")

        let toolbar = AnnotatorToolbar()
        _ = try typing([session("vignette"), older], in: toolbar)
        try type("@inbox ", in: toolbar)
        toolbar.model.answered(listing(twins))
        try type("fix", in: toolbar)
        runTheMainQueue()
        XCTAssertEqual(toolbar.model.target?.id, "older", "the row that was highlighted, though a newer one was listed")
    }

    func testANameBeingCorrectedIsPickedWhenTheCaretLeavesItOrTheMessageIsSent() throws {
        for leaves in [true, false] {
            let toolbar = AnnotatorToolbar(), model = toolbar.model
            var sent: [String] = []
            toolbar.onSend = { sent.append("\($0.id): \(model.message)") }
            let editor = try typing([session("vignette"), session("Inbox"), session("Inbox3")], in: toolbar)
            try type("@inbox2 please fix", in: toolbar)
            editor.setSelectedRange(NSRange(location: 7, length: 0))
            editor.deleteBackward(nil)
            runTheMainQueue()
            XCTAssertEqual(editor.string, "@inbox please fix")
            XCTAssertEqual(model.target?.id, "vignette")
            try type("3", in: toolbar)
            runTheMainQueue()
            XCTAssertEqual(editor.string, "@inbox3 please fix")
            if leaves {
                editor.setSelectedRange(NSRange(location: 14, length: 0))
                runTheMainQueue()
                XCTAssertEqual(model.target?.id, "Inbox3")
                XCTAssertEqual(editor.selectedRange(), NSRange(location: 6, length: 0))
            }
            toolbar.sendFromMessage()
            XCTAssertEqual(sent, ["Inbox3: please fix"])
        }
    }

    func testAnInputMethodsOwnSubmitSendsToTheSessionListedWhileItComposed() throws {
        let toolbar = AnnotatorToolbar(), model = toolbar.model
        var sent: [String] = []
        toolbar.onSend = { sent.append("\($0.id): \(model.message)") }
        let list = [session("vignette"), session("Inbox")]
        let editor = try typing(list, in: toolbar)
        try type("@munari ", in: toolbar)
        editor.setMarkedText("なお", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        model.answered(listing(list + [session("munari")]))
        runTheMainQueue()
        XCTAssertEqual(model.target?.id, "vignette")
        editor.insertText("直して", replacementRange: NSRange(location: NSNotFound, length: 0))
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(sent, ["munari: 直して"])
    }

    func testASessionListedLaterDoesNotTakeThePlaceOfOnePickedInTheMenu() throws {
        let toolbar = AnnotatorToolbar(), model = toolbar.model
        let list = [session("vignette"), session("Inbox")]
        let editor = try typing(list, in: toolbar)
        try type("@munari about this", in: toolbar)
        model.targetMenuOpened()
        toolbar.targetMenuActions.onPick?(list[1], nil)
        runTheMainQueue()
        model.answered(listing(list + [session("munari")]))
        runTheMainQueue()
        XCTAssertEqual(model.target?.id, "Inbox")
        XCTAssertEqual(editor.string, "@munari about this")
    }

    func testANameWaitsForTheWordBeingComposedAndForItsSessionToBeListed() throws {
        let toolbar = AnnotatorToolbar(), model = toolbar.model
        let list = [session("vignette"), session("Inbox")]
        let editor = try typing(list, in: toolbar)
        try type("@inbox ", in: toolbar)
        editor.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        runTheMainQueue()
        XCTAssertEqual(editor.string, "@inbox ´")
        XCTAssertTrue(editor.hasMarkedText())
        editor.insertText("é", replacementRange: NSRange(location: NSNotFound, length: 0))
        runTheMainQueue()
        XCTAssertEqual(editor.string, "é")
        XCTAssertEqual(model.target?.id, "Inbox")

        try type(" @munari look here", in: toolbar)
        runTheMainQueue()
        XCTAssertEqual(model.target?.id, "Inbox")
        model.answered(listing(list + [session("munari")]))
        runTheMainQueue()
        XCTAssertEqual(model.target?.id, "munari")
        XCTAssertEqual(editor.string, "é look here")
    }

    func testUndoBringsBackTheNameAsPlainWords() throws {
        let toolbar = AnnotatorToolbar(), model = toolbar.model
        let editor = try typing([session("vignette"), session("Inbox")], in: toolbar)
        var core = EditorCore()
        _ = core.reduce(.open(Drawing(key: "/tmp/shot.png", pixels: PixelSize(width: 1000, height: 600), pointScale: 1, marks: []),
                              style: .standard, metrics: .standard, markStyle: .standard))
        model.onMessageChanged = { _ = core.reduce(.messageChanged(model.message, .typing)) }
        toolbar.onMessageTypingEnded = { _ = core.reduce(.messageTypingEnded) }
        try type("@inbox p", in: toolbar)
        runTheMainQueue()
        try type("lease", in: toolbar)
        XCTAssertEqual(core.message, "please")
        core.key(.character("z"), .command)
        XCTAssertEqual(core.message, "@inbox p")
        editor.insertText(core.message, replacementRange: NSRange(location: 0, length: (editor.string as NSString).length))
        try type("lug", in: toolbar)
        runTheMainQueue()
        XCTAssertEqual(editor.string, "@inbox plug")
    }

    func testAnAtAloneSendsNothingAndKeepsItsListOpenUntilARowIsChosen() throws {
        let toolbar = AnnotatorToolbar(), model = toolbar.model
        var sent: [String] = []
        toolbar.onSend = { sent.append($0.id) }
        let list = [session("vignette"), session("Inbox")]
        let editor = try typing(list, in: toolbar)
        try type("@\r", in: toolbar)
        toolbar.sendFromMessage()
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        runTheMainQueue()
        XCTAssertNotNil(toolbar.atSearch)
        XCTAssertEqual(toolbar.atSearch?.rows.isEmpty, false)
        model.answered(listing(list + [session("munari")]))
        XCTAssertNil(toolbar.atSearch?.highlightedRow)
        try type("\r", in: toolbar)
        XCTAssertEqual(sent, [])
        XCTAssertEqual(editor.string, "@")
        try type("\u{F701}", in: toolbar)
        let chosen = try XCTUnwrap(toolbar.atSearch?.highlightedRow?.id)
        try type("\r", in: toolbar)
        XCTAssertEqual(sent, [chosen])
    }

    func testReturnInTheMessageFieldSendsToASessionPickedWhileTheFieldKeptTheCaret() throws {
        let toolbar = AnnotatorToolbar()
        let model = toolbar.model
        let a = session("a"), b = session("b")
        var sentTo: [String] = []
        toolbar.onSend = { sentTo.append($0.id) }
        let editor = try typing([a, b], in: toolbar)
        editor.insertText("fix this", replacementRange: editor.selectedRange())
        runTheMainQueue()

        model.targetMenuOpened()
        toolbar.targetMenuActions.onPick?(b, nil)
        runTheMainQueue()
        XCTAssertEqual(model.target?.id, b.id)
        editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        runTheMainQueue()
        XCTAssertEqual(sentTo, [b.id])
    }

    private func key(_ character: String, code: UInt16 = 0, _ modifiers: NSEvent.ModifierFlags = []) throws -> NSEvent {
        try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: modifiers, timestamp: 0, windowNumber: 0, context: nil,
                                       characters: character, charactersIgnoringModifiers: character, isARepeat: false, keyCode: code))
    }

    func testAnAtOnTheImageGoesAfterTheMessagesWordsAndListsTheSessionsForTheLettersTypedWithIt() throws {
        let toolbar = AnnotatorToolbar(), model = toolbar.model
        let editor = try typing([session("vignette"), session("Inbox"), session("munari")], in: toolbar)
        editor.insertText("fix this", replacementRange: editor.selectedRange())
        for letter in ["@", "i", "n"] {
            XCTAssertTrue(toolbar.keyOnImage(try key(letter), startsNote: false), "\(letter) must not reach the editor, where a letter picks a tool")
        }
        runTimersDue(within: 0.2)
        XCTAssertEqual(model.message, "fix this @in")
        XCTAssertEqual(toolbar.atSearch?.highlightedRow?.id, "Inbox")
        XCTAssertNil(toolbar.keysForMessage)
    }

    func testCmdReturnWhileAnAtWaitsSendsToTheSessionItNamesAndNeverToTheOneSetBefore() throws {
        let toolbar = AnnotatorToolbar()
        var sent: [String] = []
        toolbar.onSend = { sent.append($0.id) }
        _ = try typing([session("vignette"), session("Inbox"), session("munari")], in: toolbar)
        for letter in ["@", "i", "n"] { _ = toolbar.keyOnImage(try key(letter), startsNote: false) }
        XCTAssertTrue(toolbar.keyOnImage(try key("\r", code: 36, .command), startsNote: true))
        toolbar.sendFromMessage()
        XCTAssertEqual(sent, [])
        runTimersDue(within: 0.2)
        XCTAssertEqual(sent, ["Inbox"])
    }

    func testAnAtTypedBeforeTheSessionsAreListedWaitsForThemAndEscTakesItBack() throws {
        let toolbar = AnnotatorToolbar(), model = toolbar.model
        model.shown = true
        model.begin(replyTo: nil, carryingTarget: false)
        XCTAssertTrue(toolbar.keyOnImage(try key("@"), startsNote: false))
        XCTAssertTrue(toolbar.keyOnImage(try key("a"), startsNote: false))
        XCTAssertEqual(toolbar.keysForMessage?.keys.count, 2)
        XCTAssertTrue(toolbar.keyOnImage(try key("\u{1B}", code: 53), startsNote: false))
        XCTAssertNil(toolbar.keysForMessage)
        XCTAssertFalse(toolbar.keyOnImage(try key("a"), startsNote: false), "the next letter is the editor's again")

        XCTAssertTrue(toolbar.keyOnImage(try key("@"), startsNote: false))
        model.answered(listing([]))
        runTimersDue(within: 0.1)
        XCTAssertNil(toolbar.keysForMessage, "no session to name, so the keys go back to the editor")
    }

    func testAnAtOnTheImageIsLeftToANoteAndToACardThatReplies() throws {
        let toolbar = AnnotatorToolbar(), model = toolbar.model
        model.shown = true
        model.begin(replyTo: nil, carryingTarget: false)
        XCTAssertFalse(toolbar.keyOnImage(try key("@"), startsNote: true))
        model.begin(replyTo: session("vignette"), carryingTarget: false)
        XCTAssertFalse(toolbar.keyOnImage(try key("@"), startsNote: false))
    }
}
