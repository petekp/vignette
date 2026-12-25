import AppKit
import XCTest

@MainActor
final class PinPopoverTests: XCTestCase {
    func testAKeyboardPressOnATrashThatWentDeletesNothingAndTheFieldTakesTheFocus() throws {
        let kept = Pin.Comment(text: "Second")
        var pin = Pin(id: UUID(), number: 1, place: .point(CGPoint(x: 10, y: 10)), comments: [Pin.Comment(text: "First"), kept])
        let composer = EditorCore.Composer(pin: pin.id, draft: "")
        var sent: [EditorCore.ComposerInput] = []
        let popover = PinPopover(pin: pin, composer: composer, live: PinLiveComments(), send: { sent.append($0) }, zoom: { _ in })
        var content: NSView = popover.field
        while let superview = content.superview { content = superview }
        let keyWindow = KeyWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: .borderless, backing: .buffered, defer: false)
        keyWindow.isReleasedWhenClosed = false
        keyWindow.contentView = content
        defer { keyWindow.close() }
        let firstRow = try XCTUnwrap(popover.commentRows[pin.comments[0].id])
        let trash = try XCTUnwrap(firstRow.subviews.compactMap { $0 as? RowButton }.last)
        XCTAssertTrue(keyWindow.makeFirstResponder(trash))

        trash.performClick(nil)
        XCTAssertEqual(sent, [.delete(0)])
        pin.comments = [kept]
        popover.update(pin, composer: composer, live: PinLiveComments())
        XCTAssertNotNil(popover.field.currentEditor(), "the field has the keys")

        trash.performClick(nil)
        XCTAssertEqual(sent, [.delete(0)], "a second press deletes nothing")
    }

    func testTheKeyboardReachesTheFirstCommentOfAThreadCutShortToClearItsArea() throws {
        let pin = Pin(id: UUID(), number: 1, place: .point(CGPoint(x: 10, y: 10)), comments: (0..<40).map { Pin.Comment(text: "Comment \($0)") })
        let popover = PinPopover(pin: pin, composer: EditorCore.Composer(pin: pin.id, draft: "", takesKeys: false),
                                 live: PinLiveComments(), send: { _ in }, zoom: { _ in })
        let host = NSWindow(contentRect: NSRect(x: 100, y: 60, width: 1200, height: 760), styleMask: .borderless, backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        let view = FlippedView()
        host.contentView = view
        defer { host.close() }
        popover.window.animates = false
        popover.open(.init(screen: view.bounds, frame: view.bounds, teardrop: CGRect(x: 1100, y: 386, width: 34, height: 34), orientation: .upRight,
                           pin: CGPoint(x: 1100, y: 420), area: CGRect(x: 100, y: 420, width: 1000, height: 300)), over: view)
        defer { popover.close() }
        popover.column.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(popover.column.cutTop, 0)
        RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.4))
        func trash(_ index: Int) throws -> RowButton {
            try XCTUnwrap(popover.commentRows[pin.comments[index].id]?.subviews.compactMap { $0 as? RowButton }.last)
        }
        func isShown(_ view: NSView) -> Bool { popover.column.shows(view.convert(CGPoint(x: view.bounds.midX, y: view.bounds.midY), to: nil)) }
        XCTAssertTrue(isShown(try trash(39)), "it opens at the newest")
        XCTAssertFalse(isShown(try trash(0)))

        XCTAssertTrue(popover.window.panel.makeFirstResponder(try trash(0)))
        XCTAssertTrue(isShown(try trash(0)))
        for index in [20, 10] {
            XCTAssertTrue(popover.window.panel.makeFirstResponder(try trash(index)))
            XCTAssertTrue(isClearOfTheFade(try trash(index), in: popover.column))
        }
    }

    func testTheCommentTheKeyboardIsOnStaysInViewAsItsThreadIsCutShorter() throws {
        let pin = Pin(id: UUID(), number: 1, place: .point(CGPoint(x: 10, y: 10)), comments: (0..<40).map { Pin.Comment(text: "Comment \($0)") })
        let popover = PinPopover(pin: pin, composer: EditorCore.Composer(pin: pin.id, draft: "", takesKeys: false),
                                 live: PinLiveComments(), send: { _ in }, zoom: { _ in })
        let host = NSWindow(contentRect: NSRect(x: 100, y: 60, width: 1200, height: 760), styleMask: .borderless, backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        let view = FlippedView()
        host.contentView = view
        defer { host.close() }
        func around(toolbarHeight: CGFloat) -> PinPopoverPlace.Surroundings {
            .init(screen: view.bounds, frame: view.bounds, teardrop: CGRect(x: 1100, y: 466, width: 34, height: 34), orientation: .upRight,
                  pin: CGPoint(x: 1100, y: 500), blocks: [CGRect(x: 0, y: 0, width: 1200, height: toolbarHeight)])
        }
        popover.window.animates = false
        popover.open(around(toolbarHeight: 100), over: view)
        defer { popover.close() }
        popover.column.layoutSubtreeIfNeeded()
        let cut = popover.column.cutTop
        let row = try XCTUnwrap(pin.comments.lazy.compactMap { popover.commentRows[$0.id] }.first { self.isClearOfTheFade($0, in: popover.column) })
        XCTAssertTrue(popover.window.panel.makeFirstResponder(try XCTUnwrap(row.subviews.compactMap { $0 as? RowButton }.last)))

        popover.window.follow(around(toolbarHeight: 320), slides: false)
        popover.column.layoutSubtreeIfNeeded()
        XCTAssertGreaterThan(popover.column.cutTop, cut)
        XCTAssertTrue(isClearOfTheFade(row, in: popover.column))
    }

    func testAPressOrAScrollOverAShortenedCommentIsForWhatIsUnderIt() throws {
        let pin = Pin(id: UUID(), number: 1, place: .point(CGPoint(x: 10, y: 10)), comments: (0..<40).map { Pin.Comment(text: "Comment \($0)") })
        let popover = PinPopover(pin: pin, composer: EditorCore.Composer(pin: pin.id, draft: "", takesKeys: false),
                                 live: PinLiveComments(), send: { _ in }, zoom: { _ in })
        let host = NSWindow(contentRect: NSRect(x: 100, y: 60, width: 1200, height: 760), styleMask: .borderless, backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        let view = FlippedView()
        host.contentView = view
        defer { host.close() }
        func around(toolbarHeight: CGFloat) -> PinPopoverPlace.Surroundings {
            .init(screen: view.bounds, frame: view.bounds, teardrop: CGRect(x: 1100, y: 466, width: 34, height: 34), orientation: .upRight,
                  pin: CGPoint(x: 1100, y: 500), blocks: [CGRect(x: 0, y: 0, width: 1200, height: toolbarHeight)])
        }
        let panel = popover.window.panel
        var pointer = CGPoint.zero
        panel.pointer = { pointer }
        popover.window.animates = false
        popover.open(around(toolbarHeight: 100), over: view)
        defer { popover.close() }
        XCTAssertGreaterThan(popover.column.cutTop, 0)
        let moved = try XCTUnwrap(NSEvent.mouseEvent(with: .mouseMoved, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                                                     context: nil, eventNumber: 0, clickCount: 0, pressure: 0))
        func passes(at point: CGPoint) -> Bool {
            pointer = point
            panel.mouseMoved(with: moved)
            return panel.ignoresMouseEvents
        }
        let frame = panel.frame, bodyTop = frame.maxY - popover.column.cutTop
        for x in stride(from: frame.minX + 40, through: frame.maxX - 40, by: 20) {
            for y in stride(from: bodyTop + 1, to: frame.maxY, by: 9) { XCTAssertTrue(passes(at: CGPoint(x: x, y: y)), "over it at \(x), \(y)") }
            for y in stride(from: frame.minY + 1, to: bodyTop, by: 9) { XCTAssertFalse(passes(at: CGPoint(x: x, y: y)), "on it at \(x), \(y)") }
        }
        XCTAssertFalse(passes(at: CGPoint(x: frame.midX, y: frame.maxY + 10)), "past the panel")

        pointer = CGPoint(x: frame.midX, y: bodyTop + 10)
        let press = try XCTUnwrap(NSEvent.mouseEvent(with: .otherMouseDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: panel.windowNumber,
                                                     context: nil, eventNumber: 0, clickCount: 1, pressure: 1))
        panel.sendEvent(press)
        XCTAssertTrue(panel.ignoresMouseEvents, "a press that began on it ended over it")

        XCTAssertFalse(passes(at: CGPoint(x: frame.midX, y: bodyTop - 10)))
        popover.window.follow(around(toolbarHeight: 320), slides: false)
        XCTAssertTrue(panel.ignoresMouseEvents, "it got shorter under a still pointer")
        popover.window.follow(around(toolbarHeight: 100), slides: false)
        XCTAssertFalse(panel.ignoresMouseEvents, "it grew back under it")
    }

    private func isClearOfTheFade(_ view: NSView, in column: PinPopoverColumn) -> Bool {
        let shown = view.convert(view.bounds, to: nil)
        return column.shows(CGPoint(x: shown.midX, y: shown.maxY + PinPopoverColumn.fadeHeight))
    }

    func testAClickOnACommentInAPopoverOpenedWithoutTheKeysGivesTheFieldTheKeys() throws {
        let pin = Pin(id: UUID(), number: 1, place: .point(CGPoint(x: 10, y: 10)), comments: [Pin.Comment(text: "First")])
        let popover = PinPopover(pin: pin, composer: EditorCore.Composer(pin: pin.id, draft: "", takesKeys: false),
                                 live: PinLiveComments(), send: { _ in }, zoom: { _ in })
        var content: NSView = popover.field
        while let superview = content.superview { content = superview }
        let popoverWindow = ClickedWindow(contentRect: NSRect(x: 0, y: 0, width: 400, height: 300), styleMask: .borderless, backing: .buffered, defer: false)
        popoverWindow.isReleasedWhenClosed = false
        popoverWindow.contentView = content
        defer { popoverWindow.close() }

        popover.update(pin, composer: EditorCore.Composer(pin: pin.id, editing: 0, draft: "First"), live: PinLiveComments())

        XCTAssertNotNil(popover.field.currentEditor(), "the field has the keys")
    }

    func testAnAtOffersTheAgentsNameWhichIsNoneOfTheCommentsWords() throws {
        let field = try TypedField(agent: .claude)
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
        XCTAssertFalse(field.sent.contains { if case .changed(let words, _) = $0 { return words.contains("Claude") } else { return false } })
    }

    func testSpaceAcceptsTheNameOnlyAtTheStartOfTheComment() throws {
        let start = try TypedField(agent: .claude), later = try TypedField(agent: .claude)
        defer { start.close(); later.close() }
        start.type("@ fix this")
        XCTAssertEqual(start.sent.last, .changed("@Claude fix this"))
        later.type("wraps @ 390px")
        XCTAssertEqual(later.sent.last, .changed("wraps @ 390px"))
        XCTAssertEqual(later.editor.string, "wraps @ 390px")
    }

    func testTabAcceptsTheNameAndReturnAcceptsItAndPosts() throws {
        let field = try TypedField(agent: .codex)
        defer { field.close() }
        field.type("@c")
        field.editor.doCommand(by: #selector(NSResponder.insertTab(_:)))
        XCTAssertEqual(field.sent.last, .changed("@Codex "))
        XCTAssertNotNil(field.popover.field.currentEditor(), "the focus stays in the field")
        field.type("and @")
        XCTAssertEqual(field.editor.string, "@Codex and @Codex")
        field.editor.doCommand(by: #selector(NSResponder.insertNewline(_:)))
        XCTAssertEqual(Array(field.sent.suffix(2)), [.changed("@Codex and @Codex"), .post])
    }

    func testEscAcceptsAHalfTypedNameAndBackspaceTakesItOutOfWhatClosingPosts() throws {
        let field = try TypedField(agent: .claude)
        defer { field.close() }
        field.type("fix @cl")
        field.editor.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        XCTAssertEqual(field.sent.last, .changed("fix @cl"))
        field.type("a")
        field.editor.doCommand(by: #selector(NSResponder.cancelOperation(_:)))
        XCTAssertEqual(Array(field.sent.suffix(2)), [.changed("fix @Claude"), .close])
    }

    func testBackspaceTakesTheOfferedNameFirst() throws {
        let field = try TypedField(agent: .claude)
        defer { field.close() }
        field.type("@")
        field.editor.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        XCTAssertEqual(field.editor.string, "@")
        field.editor.doCommand(by: #selector(NSResponder.deleteBackward(_:)))
        XCTAssertEqual(field.editor.string, "")
        XCTAssertEqual(field.sent.last, .changed(""))
    }

    func testUndoTakesAnAcceptedNameBackInOneStep() throws {
        let field = try TypedField(agent: .claude)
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
        let field = try TypedField(agent: .claude)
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
        XCTAssertEqual(CommentWords.styled("ask @Claude", color: .labelColor, agent: .claude),
                       CommentWords.styled("ask @Claude", color: .labelColor, agent: .claude))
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
            let field = try TypedField(agent: .claude)
            defer { field.close() }
            field.type(typed)
            XCTAssertEqual(highlighted(field.editor.attributedString()), tags, typed)
            field.window.makeFirstResponder(nil)
            let sends = CommentTarget.tagged(field.popover.field.stringValue, agent: .claude) != nil
            XCTAssertEqual(!highlighted(field.popover.field.attributedStringValue).isEmpty, sends, typed)
        }
        let noSession = try TypedField(agent: nil)
        defer { noSession.close() }
        noSession.type("@Claude fix @")
        XCTAssertEqual(noSession.editor.string, "@Claude fix @")
        XCTAssertEqual(highlighted(noSession.editor.attributedString()), [])
    }
}

@MainActor
private final class TypedField {
    let popover: PinPopover
    let editor: ComposerEditor
    let window: NSWindow
    private let log = Log()
    var sent: [EditorCore.ComposerInput] { log.sent }

    private final class Log {
        var sent: [EditorCore.ComposerInput] = []
    }

    init(agent: AgentClient?) throws {
        let pin = Pin(id: UUID(), number: 1, place: .point(CGPoint(x: 10, y: 10)), comments: [Pin.Comment(text: "First")])
        var live = PinLiveComments()
        live.agent = agent
        let log = log
        popover = PinPopover(pin: pin, composer: EditorCore.Composer(pin: pin.id, draft: ""), live: live,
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

    func close() { window.close() }
}

private final class ClickedWindow: NSWindow {
    private var key = false
    override var isKeyWindow: Bool { key }
    override func makeKey() { key = true }
}

private final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
}
