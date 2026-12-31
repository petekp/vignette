import XCTest

@MainActor
final class PinPopoverTagTests: XCTestCase {
    func testAnAtOffersTheAgentsNameWhichIsNoneOfTheCommentsWords() throws {
        let field = try TypedField(session: .claude)
        defer { field.close() }
        field.type("fix this @")
        XCTAssertEqual(field.editor.string, "fix this @Claude")
        XCTAssertEqual(field.editor.selectedRange(), NSRange(location: 10, length: 0))
        XCTAssertEqual(field.editor.accessibilityValue(), "fix this @")
        field.type("cl")
        XCTAssertEqual(field.editor.string, "fix this @claude")
        XCTAssertEqual(field.sent.last, .changed("fix this @cl", offered: "fix this @Claude"))
        field.type("2")
        XCTAssertEqual(field.editor.string, "fix this @cl2")
        XCTAssertFalse(field.sent.contains { if case .changed(let words, _, _) = $0 { return words.contains("Claude") } else { return false } })
    }

    func testSpaceAcceptsTheNameOnlyAtTheStartOfTheComment() throws {
        let start = try TypedField(session: .claude), later = try TypedField(session: .claude)
        defer { start.close(); later.close() }
        start.type("@ fix this")
        XCTAssertEqual(start.sent.last, .changed("@Claude fix this"))
        later.type("wraps @ 390px")
        XCTAssertEqual(later.sent.last, .changed("wraps @ 390px"))
        XCTAssertEqual(later.editor.string, "wraps @ 390px")
    }

    func testTabAcceptsTheNameAndReturnAcceptsItAndPosts() throws {
        let field = try TypedField(session: .codex)
        defer { field.close() }
        field.type("@c")
        field.editor.doCommand(by: #selector(NSResponder.insertTab(_:)))
        XCTAssertEqual(field.sent.last, .changed("@Codex ", isOnlyTag: true))
        XCTAssertNotNil(field.popover.field.currentEditor(), "the focus stays in the field")
        field.type("and @")
        XCTAssertEqual(field.editor.string, "@Codex and @Codex")
        field.editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(Array(field.sent.suffix(2)), [.changed("@Codex and @Codex"), .post])
    }

    func testReturnOnATagAloneCompletesTheNameAndWaitsForTheWords() throws {
        for typed in ["@", "@tw", "@tw-fade"] {
            let field = try TypedField(session: .twFade)
            defer { field.close() }
            field.type(typed)
            if typed == "@tw-fade" { field.editor.setSelectedRange(NSRange(location: 0, length: 0)) }
            XCTAssertFalse(field.popover.post.isEnabled, typed)
            field.editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
            XCTAssertEqual(field.editor.string.lowercased(), "@tw-fade ", typed)
            XCTAssertEqual(field.editor.selectedRange(), NSRange(location: 9, length: 0), typed)
            field.type("why?")
            XCTAssertTrue(field.popover.post.isEnabled, typed)
            guard case .changed(let words, nil, false)? = field.sent.last else { return XCTFail(typed) }
            XCTAssertEqual(words.lowercased(), "@tw-fade why?", typed)
        }
    }

    func testEscAcceptsAHalfTypedNameAndBackspaceTakesItOutOfWhatClosingPosts() throws {
        let field = try TypedField(session: .claude)
        defer { field.close() }
        field.type("fix @cl")
        field.editor.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        XCTAssertEqual(field.sent.last, .changed("fix @cl"))
        field.type("a")
        field.editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        XCTAssertEqual(Array(field.sent.suffix(2)), [.changed("fix @Claude"), .close])
    }

    func testBackspaceTakesTheOfferedNameFirst() throws {
        let field = try TypedField(session: .claude)
        defer { field.close() }
        field.type("@")
        field.editor.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        XCTAssertEqual(field.editor.string, "@")
        field.editor.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        XCTAssertEqual(field.editor.string, "")
        XCTAssertEqual(field.sent.last, .changed(""))
    }

    func testUndoTakesAnAcceptedNameBackInOneStep() throws {
        let field = try TypedField(session: .claude)
        defer { field.close() }
        let undoManager = try XCTUnwrap(field.editor.undoManager)
        func endEvent() { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.01)) }
        field.type("fix @")
        endEvent()
        field.editor.doCommand(by: #selector(NSResponder.insertTab(_:)))
        endEvent()
        undoManager.undo()
        endEvent()
        XCTAssertEqual(field.editor.string, "fix @")
        XCTAssertEqual(field.sent.last, .changed("fix @"))
        undoManager.redo()
        endEvent()
        XCTAssertEqual(field.editor.string, "fix @Claude ")
        field.type("@")
        endEvent()
        XCTAssertEqual(field.editor.string, "fix @Claude @Claude")
        undoManager.undo()
        XCTAssertEqual(field.editor.string, "fix @Claude ", "undo while a name is offered leaves none of it")
        for character in "@cl and" {
            field.type(String(character))
            endEvent()
        }
        while undoManager.canUndo { undoManager.undo() }
        XCTAssertEqual(field.editor.string, "")
    }

    func testTheOfferedNameGoesWhenTheCaretMovesTheFieldLosesTheKeysOrAnInputMethodComposes() throws {
        let field = try TypedField(session: .claude)
        defer { field.close() }
        field.type("fix @")
        field.editor.setSelectedRange(NSRange(location: 0, length: 11))
        XCTAssertEqual(field.editor.string, "fix @")
        XCTAssertEqual(field.editor.selectedRange(), NSRange(location: 0, length: 5))
        field.editor.setSelectedRange(NSRange(location: 5, length: 0))
        field.editor.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        field.type("@")
        XCTAssertEqual(field.editor.string, "fix @Claude")
        field.editor.setMarkedText("に", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(field.editor.string, "fix @に")
        field.editor.insertText("", replacementRange: NSRange(location: NSNotFound, length: 0))
        field.editor.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        field.type("@")
        XCTAssertEqual(field.editor.string, "fix @Claude")
        field.window.makeFirstResponder(nil)
        XCTAssertEqual(field.popover.field.stringValue, "fix @")
    }

    func testTheSameWordsStyledAgainAreEqualSoARowDoesNotFade() {
        XCTAssertEqual(CommentWords.styled("ask @Claude", color: .labelColor, session: .claude),
                       CommentWords.styled("ask @Claude", color: .labelColor, session: .claude))
    }

    func testTheFieldHighlightsWhatSendsTheCommentAndNothingElse() throws {
        func highlighted(_ words: NSAttributedString) -> [String] {
            var found: [String] = []
            words.enumerateAttribute(.font, in: NSRange(location: 0, length: words.length)) { font, range, _ in
                if font as? NSFont == Settings.shared.data.ui.pinTagFont { found.append((words.string as NSString).substring(with: range)) }
            }
            return found
        }
        for (typed, tags) in [("@", ["@Claude"]), ("@ fix", ["@Claude"]), ("fix @", ["@Claude"]), ("wraps @ ", ["@"]), ("wraps @ 390px", []),
                              ("@2x is blurry", []), ("ask @claude now", ["@claude"])] {
            let field = try TypedField(session: .claude)
            defer { field.close() }
            field.type(typed)
            XCTAssertEqual(highlighted(field.editor.attributedString()), tags, typed)
            field.window.makeFirstResponder(nil)
            let sends = CommentTarget.tagged(field.popover.field.stringValue, session: .claude) != nil
            XCTAssertEqual(!highlighted(field.popover.field.attributedStringValue).isEmpty, sends, typed)
        }
        let noSession = try TypedField(session: nil)
        defer { noSession.close() }
        noSession.type("@Claude fix @")
        XCTAssertEqual(noSession.editor.string, "@Claude fix @")
        XCTAssertEqual(highlighted(noSession.editor.attributedString()), [])
    }

    private func show(_ session: TagSession?, in field: TypedField) {
        field.show(session)
        runTheMainQueue()
    }

    func testAnAtTypedBeforeTheBarHasItsSessionIsOfferedTheNameUnlessTheCaretMoved() throws {
        let field = try TypedField(session: nil)
        defer { field.close() }
        field.type("fix @")
        show(.twFade, in: field)
        XCTAssertEqual(field.editor.string, "fix @tw-fade")
        XCTAssertEqual(field.sent.last, .changed("fix @", offered: "fix @tw-fade"))
        show(.inbox, in: field)
        XCTAssertEqual(field.editor.string, "fix @inbox")
        show(nil, in: field)
        XCTAssertEqual(field.editor.string, "fix @")
        XCTAssertEqual(field.sent.last, .changed("fix @"), "closing the popover posts no name of a session that went")
        field.editor.setSelectedRange(NSRange(location: 0, length: 0))
        field.editor.setSelectedRange(NSRange(location: 5, length: 0))
        show(.twFade, in: field)
        XCTAssertEqual(field.editor.string, "fix @")
    }

    func testANamePutAwayWithBackspaceStaysAwayWhenTheSessionChanges() throws {
        let field = try TypedField(session: .twFade)
        defer { field.close() }
        field.type("fix @")
        field.editor.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        show(.inbox, in: field)
        XCTAssertEqual(field.editor.string, "fix @")
    }

    func testTypingGoesOnThroughANameWithSpaces() throws {
        let field = try TypedField(session: TagSession(address: .claudeSession("a"), names: ["fix comments"]))
        defer { field.close() }
        field.type("@fix ")
        XCTAssertEqual(field.editor.string, "@fix comments")
        XCTAssertEqual(field.sent.last, .changed("@fix ", offered: "@fix comments", isOnlyTag: true))
        field.type("comments why?")
        XCTAssertEqual(field.sent.last, .changed("@fix comments why?"))
    }
}

private extension TagSession {
    static let claude = TagSession(address: .claudeSession("a"))
    static let codex = TagSession(address: .codexThread(uuid: "b"))
    static let twFade = TagSession(address: .claudeSession("c"), names: ["tw-fade"])
    static let inbox = TagSession(address: .claudeSession("d"), names: ["inbox"])
}

@MainActor
private final class TypedField {
    let popover: PinPopover
    let editor: ComposerEditor
    let window: NSWindow
    private let pin: Pin
    private let log = Log()
    var sent: [EditorCore.ComposerInput] { log.sent }

    private final class Log {
        var sent: [EditorCore.ComposerInput] = []
    }

    init(session: TagSession?) throws {
        let pin = Pin(id: UUID(), number: 1, place: .point(CGPoint(x: 10, y: 10)), comments: [Pin.Comment(text: "First")])
        self.pin = pin
        let log = log
        popover = PinPopover(pin: pin, composer: EditorCore.Composer(pin: pin.id, draft: ""), live: PinLiveComments(session: session),
                             send: { log.sent.append($0) }, zoom: { _ in })
        var content: NSView = popover.field
        while let superview = content.superview { content = superview }
        window = KeyWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = content
        window.makeFirstResponder(popover.field)
        editor = try XCTUnwrap(popover.field.currentEditor() as? ComposerEditor)
    }

    func type(_ words: String) {
        for character in words { editor.insertText(String(character), replacementRange: NSRange(location: NSNotFound, length: 0)) }
    }

    func show(_ session: TagSession?) {
        let offered = popover.field.editor.wordsWithOffer
        let composer = EditorCore.Composer(pin: pin.id, draft: popover.field.words, offered: offered)
        popover.update(pin, composer: composer, live: PinLiveComments(session: session))
    }

    func close() { window.close() }
}

private final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
}
