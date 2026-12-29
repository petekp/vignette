import XCTest

@MainActor
final class ToolbarAtSearchTests: AtSearchTestCase {
    func testReturnAfterAnAtsWordsPicksTheHighlightedSessionAndTheNextReturnSends() throws {
        let toolbar = AnnotatorToolbar(), model = toolbar.model
        var sent: [String] = []
        toolbar.onSend = { sent.append("\($0.id): \(model.message)") }
        let editor = try typing([session("vignette"), session("Inbox"), session("munari")], in: toolbar)
        try type("fix this @inbox", in: toolbar)
        XCTAssertEqual(toolbar.atSearch?.highlightedRow?.id, "Inbox")
        XCTAssertEqual(model.target?.id, "vignette", "nothing is picked while typing")
        XCTAssertEqual(toolbar.searchField.text.string, "inbox")
        XCTAssertEqual(model.message, "fix this ", "the message is untouched during a search")
        try type("\r", in: toolbar)
        XCTAssertEqual(sent, [])
        XCTAssertNil(toolbar.atSearch)
        XCTAssertEqual(model.target?.id, "Inbox")
        XCTAssertEqual(editor.string, "fix this ")
        XCTAssertEqual(toolbar.messageText?.selectedRange(), NSRange(location: 9, length: 0), "the field keeps the caret where the @ was")
        try type("\r", in: toolbar)
        XCTAssertEqual(sent, ["Inbox: fix this "])

        try XCTUnwrap(toolbar.messageText).putCaret(at: .max)
        try type("@mun", in: toolbar)
        toolbar.sendFromMessage()
        XCTAssertEqual(sent.last, "munari: fix this ", "Cmd+Return and Send pick and send at once")

        try type("@zzz\r", in: toolbar)
        toolbar.sendFromMessage()
        XCTAssertEqual(sent.count, 2, "no session matches, so nothing is sent")
        XCTAssertEqual(toolbar.message, "fix this @zzz")
        XCTAssertEqual(model.message, "fix this ")

        try type("\u{1B}", in: toolbar)
        XCTAssertNil(toolbar.atSearch)
        XCTAssertEqual(editor.string, "fix this ", "Esc puts the message back as it was before the @")
    }

    func testAfterACardThatAskedAPicturesOwnFieldIsTypedInOnOpenAndAfterAPick() throws {
        let toolbar = AnnotatorToolbar(), rail = DecisionRailPanel(panel: toolbar.railPanel, bar: toolbar.model)
        let options: [[String: Any]] = [["id": "yes", "title": "Approve", "recommended": true], ["id": "no", "title": "Don't"]]
        let decision = try Decision.parse(["id": "post", "prompt": "Post it?", "kind": "single", "options": options], marks: 0).decision
        toolbar.model.decides = true
        rail.open(DecisionCard(decision: decision, say: nil, note: nil, areas: [], asked: Date(timeIntervalSince1970: 0)), sent: [])
        rail.place(beside: NSRect(x: -29900, y: -29900, width: 600, height: 300), in: NSRect(x: -30000, y: -30000, width: 1400, height: 420))
        rail.show()
        runTheMainQueue(within: 2) { rail.shownFrame != nil }
        toolbar.model.askForMessage()
        runTheMainQueue(within: 2) { toolbar.railPanel.firstResponder is NSTextView }
        rail.open(nil, sent: [])
        toolbar.model.decides = false

        _ = try typing([session("vignette"), session("Inbox")], in: toolbar)
        toolbar.panel.makeFirstResponder(nil)
        runTheMainQueueBlocksDue(within: 0.3)
        toolbar.model.askForMessage()
        runTheMainQueueBlocksDue(within: 0.3)
        XCTAssertTrue(toolbar.panel.firstResponder is NSTextView, "the field is typed in as the picture opens")

        _ = try typing([session("vignette"), session("Inbox")], in: toolbar)
        try type("@in", in: toolbar)
        runTheMainQueueBlocksDue(within: 0.3)
        try type("\r", in: toolbar)
        runTheMainQueueBlocksDue(within: 0.3)
        try type("fix", in: toolbar)
        XCTAssertEqual(toolbar.model.target?.id, "Inbox")
        XCTAssertEqual(toolbar.model.message, "fix")
    }

    func testASearchHoldsAWordFromItsAtOnSoItKeepsTheKeysAsTheMessageDoes() throws {
        let toolbar = AnnotatorToolbar(), letters = toolbar.searchField.text
        let editor = try typing([session("vignette"), session("Inbox")], in: toolbar)
        XCTAssertFalse(toolbar.panel.holdsWords(in: editor))
        try type("@", in: toolbar)
        XCTAssertTrue(toolbar.panel.holdsWords(in: editor))
        XCTAssertTrue(toolbar.panel.holdsWords(in: letters))
        try type("in", in: toolbar)
        XCTAssertTrue(toolbar.panel.holdsWords(in: letters))
        try type("\u{1B}", in: toolbar)
        XCTAssertFalse(toolbar.panel.holdsWords(in: try XCTUnwrap(toolbar.messageText)))
    }

    func testTheFieldsOwnSubmitPicksTheHighlightedSessionAndATypoIsCorrectedInTheControl() throws {
        let toolbar = AnnotatorToolbar()
        var sent: [String] = []
        toolbar.onSend = { sent.append($0.id) }
        _ = try typing([session("vignette"), session("Inbox"), session("munari")], in: toolbar)
        let letters = toolbar.searchField.text
        try type("@inbxo", in: toolbar)
        letters.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(sent, [])
        XCTAssertNil(toolbar.atSearch?.highlightedRow)

        letters.deleteBackward(nil)
        letters.deleteBackward(nil)
        try type("ox", in: toolbar)
        XCTAssertEqual(toolbar.atSearch?.highlightedRow?.id, "Inbox")
        letters.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(sent, [])
        XCTAssertEqual(toolbar.model.target?.id, "Inbox")
        try XCTUnwrap(toolbar.messageText).doCommand(by: #selector(NSResponder.insertNewline(_:)))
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
                       { toolbar, _ in toolbar.searchField.text.doCommand(by: #selector(NSResponder.insertNewline(_:))) }] {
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
                                 ("@inbox\u{1B}please fix", "please fix"), ("look @ inbox review", "look @ inbox review"),
                                 ("@- inbox fix", "@- inbox fix")] {
            let toolbar = AnnotatorToolbar()
            _ = try typing([session("vignette"), session("Inbox"), session("Media library")], in: toolbar)
            try type(typed, in: toolbar)
            runTheMainQueue()
            XCTAssertEqual(toolbar.message, message)
            XCTAssertEqual(toolbar.model.target?.id, "vignette", typed)
        }
    }

    func testTheLongestTitleIsNamedAndAnArrowChoosesAmongSessionsWithOneTitle() throws {
        func target(after keys: String, among list: [AgentDestination]) throws -> String? {
            let toolbar = AnnotatorToolbar()
            _ = try typing(list, in: toolbar)
            try type(keys, in: toolbar)
            runTheMainQueue()
            return "\(toolbar.model.target?.id ?? "none"): \(toolbar.message)"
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

    func testWordsASearchLeftInTheMessageNameNobodyHoweverTheyAreEdited() throws {
        let toolbar = AnnotatorToolbar(), model = toolbar.model
        let list = [session("vignette"), session("Inbox")]
        _ = try typing(list, in: toolbar)
        try type("@inbox2 please fix", in: toolbar)
        XCTAssertNil(toolbar.atSearch)
        let message = try XCTUnwrap(toolbar.messageText)
        XCTAssertEqual(message.string, "@inbox2 please fix")
        message.setSelectedRange(NSRange(location: 7, length: 0))
        message.deleteBackward(nil)
        message.putCaret(at: .max)
        runTheMainQueue()
        model.answered(listing(list + [session("munari")]))
        runTheMainQueue()
        XCTAssertNil(toolbar.atSearch)
        XCTAssertEqual(model.message, "@inbox please fix")
        XCTAssertEqual(model.target?.id, "vignette")
    }

    func testAnInputMethodsOwnSubmitSendsToTheSessionNamedBeforeTheWordItComposed() throws {
        let toolbar = AnnotatorToolbar(), model = toolbar.model
        var sent: [String] = []
        toolbar.onSend = { sent.append("\($0.id): \(model.message)") }
        _ = try typing([session("vignette"), session("Inbox")], in: toolbar)
        try type("@inbox ", in: toolbar)
        let letters = toolbar.searchField.text
        letters.setMarkedText("なお", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        runTheMainQueue()
        XCTAssertEqual(model.target?.id, "vignette")
        letters.insertText("直して", replacementRange: NSRange(location: NSNotFound, length: 0))
        letters.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(sent, ["Inbox: 直して"])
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

    func testANameWaitsForTheWordBeingComposedAndASessionListedLaterIsNotPicked() throws {
        let toolbar = AnnotatorToolbar(), model = toolbar.model
        let list = [session("vignette"), session("Inbox")]
        _ = try typing(list, in: toolbar)
        try type("@inbox ", in: toolbar)
        let letters = toolbar.searchField.text
        letters.setMarkedText("´", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        runTheMainQueue()
        XCTAssertEqual(toolbar.message, "@inbox ´")
        XCTAssertTrue(letters.hasMarkedText())
        letters.insertText("é", replacementRange: NSRange(location: NSNotFound, length: 0))
        runTheMainQueue()
        XCTAssertEqual(model.message, "é")
        XCTAssertEqual(model.target?.id, "Inbox")

        try type(" @munari look here", in: toolbar)
        model.answered(listing(list + [session("munari")]))
        runTheMainQueue()
        XCTAssertEqual(model.target?.id, "Inbox")
        XCTAssertEqual(model.message, "é @munari look here")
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
        XCTAssertEqual(model.message, "@inbox plug")
        XCTAssertEqual(model.target?.id, "Inbox")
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

    func testAnAtOnTheImageGoesAfterTheMessagesWordsAndListsTheSessionsForTheLettersTypedWithIt() throws {
        let toolbar = AnnotatorToolbar(), model = toolbar.model
        let editor = try typing([session("vignette"), session("Inbox"), session("munari")], in: toolbar)
        editor.insertText("fix this", replacementRange: editor.selectedRange())
        for letter in ["@", "i", "n"] {
            XCTAssertTrue(toolbar.keyOnImage(try key(letter), inNote: false), "\(letter) must not reach the editor, where a letter picks a tool")
        }
        waitForKeysToLeaveTheImage(toolbar)
        XCTAssertEqual(toolbar.message, "fix this @in")
        XCTAssertEqual(model.message, "fix this ")
        XCTAssertEqual(toolbar.atSearch?.highlightedRow?.id, "Inbox")
    }

    func testCmdReturnWhileAnAtWaitsSendsToTheSessionItNamesAndNeverToTheOneSetBefore() throws {
        let toolbar = AnnotatorToolbar()
        var sent: [String] = []
        toolbar.onSend = { sent.append($0.id) }
        _ = try typing([session("vignette"), session("Inbox"), session("munari")], in: toolbar)
        for letter in ["@", "i", "n"] { _ = toolbar.keyOnImage(try key(letter), inNote: false) }
        XCTAssertTrue(toolbar.keyOnImage(try key("\r", code: 36, .command), inNote: true))
        toolbar.sendFromMessage()
        XCTAssertEqual(sent, [])
        waitForKeysToLeaveTheImage(toolbar)
        XCTAssertEqual(sent, ["Inbox"])
    }

    func testAnAtTypedBeforeTheSessionsAreListedWaitsForThemAndEscTakesItBack() throws {
        let toolbar = AnnotatorToolbar(), model = toolbar.model
        model.shown = true
        model.begin(replyTo: nil, carryingTarget: false)
        XCTAssertTrue(toolbar.keyOnImage(try key("@"), inNote: false))
        XCTAssertTrue(toolbar.keyOnImage(try key("a"), inNote: false))
        XCTAssertEqual(toolbar.keysForMessage?.keys.count, 2)
        XCTAssertTrue(toolbar.keyOnImage(try key("\u{1B}", code: 53), inNote: false))
        XCTAssertNil(toolbar.keysForMessage)
        XCTAssertFalse(toolbar.keyOnImage(try key("a"), inNote: false), "the next letter is the editor's again")

        XCTAssertTrue(toolbar.keyOnImage(try key("@"), inNote: false))
        model.answered(listing([]))
        waitForKeysToLeaveTheImage(toolbar)
        XCTAssertFalse(toolbar.keyOnImage(try key("a"), inNote: false), "no session to name, so the keys go back to the editor")
    }

    func testAnAtOnTheImageIsLeftToANoteAlreadyBegunAndToACardThatReplies() throws {
        let toolbar = AnnotatorToolbar(), model = toolbar.model
        model.shown = true
        model.begin(replyTo: nil, carryingTarget: false)
        XCTAssertFalse(toolbar.keyOnImage(try key("@"), inNote: true))
        model.begin(replyTo: session("vignette"), carryingTarget: false)
        XCTAssertFalse(toolbar.keyOnImage(try key("@"), inNote: false))
    }
}
