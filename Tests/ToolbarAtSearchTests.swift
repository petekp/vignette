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
}
