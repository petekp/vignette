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

    func testACommentOpensBesideTheStacksColumnWithItsAreaInViewWhereverItsPinIs() {
        for screen in [CGRect(x: 0, y: 0, width: 1280, height: 775), CGRect(x: -300, y: -120, width: 2560, height: 1415)] {
            for column in [120, 214] as [CGFloat] {
                let room = CGRect(x: screen.minX, y: screen.minY, width: screen.width - column, height: screen.height)
                let editor = room.insetBy(dx: 60, dy: 60)
                for size in [CGSize(width: 340, height: 58), CGSize(width: 340, height: 420)] {
                    for pin in pins(across: editor) {
                        let place = opened(pin, size: size, room: room)
                        let comment = frame(of: place, size: size), named = "\(pin) \(size) \(room) \(place.side)"
                        XCTAssertLessThanOrEqual(comment.maxX, room.maxX, named)
                        XCTAssertGreaterThanOrEqual(comment.minX, room.minX, named)
                        if let area = pin.area {
                            let fitsBesideArea = pin.whole.maxY + size.height + 26 <= room.maxY || pin.whole.minY - size.height - 26 >= room.minY
                                || area.minX - size.width - 26 >= room.minX
                            if place.side != .right, fitsBesideArea { XCTAssertFalse(comment.insetBy(dx: 13, dy: 13).intersects(area), named) }
                        } else {
                            XCTAssertEqual(place.rect, pin.teardrop, named)
                        }
                    }
                }
            }
        }
    }

    func testACommentBesideTheStackKeepsTheOrderOfSidesAndMovesItsArrowOnlyAsFarAsTheColumnAsks() {
        let room = CGRect(x: 0, y: 0, width: 1200, height: 800), size = CGSize(width: 340, height: 130)
        func pin(_ x: CGFloat, area: CGRect? = nil, y: CGFloat = 400) -> PlacedPin {
            PlacedPin(teardrop: CGRect(x: x, y: y, width: 34, height: 34), area: area)
        }
        XCTAssertEqual(opened(pin(800), size: size, room: room).side, .right)
        XCTAssertEqual(opened(pin(801), size: size, room: room).side, .left)

        let middle = opened(pin(900, area: CGRect(x: 850, y: 434, width: 50, height: 100)), size: size, room: room)
        XCTAssertEqual(middle.side, .under)
        XCTAssertEqual(middle.tip, CGPoint(x: 917, y: 534))
        let low = opened(pin(900, area: CGRect(x: 850, y: 434, width: 50, height: 250)), size: size, room: room)
        XCTAssertEqual(low.side, .over)
        XCTAssertEqual(low.tip, CGPoint(x: 917, y: 400))

        let wide = opened(pin(1100, area: CGRect(x: 300, y: 300, width: 800, height: 134)), size: size, room: room)
        XCTAssertEqual(wide.side, .under)
        XCTAssertEqual(wide.tip, CGPoint(x: 1017, y: 434))
        let narrow = opened(pin(1100, area: CGRect(x: 1060, y: 300, width: 40, height: 134)), size: size, room: room)
        XCTAssertEqual(narrow.side, .leftOfArea)
        XCTAssertEqual(narrow.tip, CGPoint(x: 1060, y: 417))
        let whole = opened(pin(1100, area: CGRect(x: 40, y: 20, width: 1060, height: 760)), size: size, room: room)
        XCTAssertEqual(whole.side, .left)
        XCTAssertEqual(whole.tip, CGPoint(x: 1100, y: 417))
    }

    func testAnOpenCommentStaysBesideTheColumnOnItsSideAsItGrowsAndItsPinMoves() {
        let room = CGRect(x: 0, y: 0, width: 1066, height: 775)
        for side in PinPopoverPlace.Side.allCases {
            for pin in pins(across: room.insetBy(dx: 9, dy: 9)) where pin.area != nil || side != .leftOfArea {
                for height in stride(from: 58, through: 658, by: 60) {
                    let size = CGSize(width: 340, height: height)
                    let place = PinPopoverPlace(side, teardrop: pin.teardrop, area: pin.area, size: size, room: room)
                    let comment = frame(of: place, size: size), named = "\(side) \(pin) \(height)"
                    XCTAssertLessThanOrEqual(comment.maxX, room.maxX, named)
                    if side.edge == .maxY { XCTAssertLessThanOrEqual(comment.maxY, room.maxY, named) }
                    if side.edge == .minY { XCTAssertGreaterThanOrEqual(comment.minY, room.minY, named) }
                }
            }
        }
    }

    func testWithNoStackACommentHangsFromItsTeardropAndAppKitKeepsItOnTheScreen() {
        let teardrop = CGRect(x: 1100, y: 300, width: 34, height: 34), area = CGRect(x: 900, y: 334, width: 200, height: 90)
        let size = CGSize(width: 340, height: 130)
        func side(_ area: CGRect?, roomOnRight: Bool) -> PinPopoverPlace.Side {
            PinPopoverPlace.side(teardrop: teardrop, area: area, size: size, room: nil, roomOnRight: roomOnRight)
        }
        XCTAssertEqual([side(nil, roomOnRight: true), side(nil, roomOnRight: false), side(area, roomOnRight: true)], [.right, .right, .right])
        XCTAssertEqual(side(area, roomOnRight: false), .under)
        XCTAssertEqual(PinPopoverPlace(.right, teardrop: teardrop, area: area, size: size, room: nil).rect, teardrop)
        XCTAssertEqual(PinPopoverPlace(.under, teardrop: teardrop, area: area, size: size, room: nil).rect,
                       CGRect(x: 1100, y: 300, width: 34, height: 124))
    }

    private struct PlacedPin: CustomStringConvertible {
        let teardrop: CGRect
        let area: CGRect?
        var whole: CGRect { area.map(teardrop.union) ?? teardrop }
        var description: String { "teardrop \(teardrop) area \(area.map { "\($0)" } ?? "none")" }
    }

    private func pins(across editor: CGRect) -> [PlacedPin] {
        var pins: [PlacedPin] = []
        for x in [0, 0.5, 0.8, 1] as [CGFloat] {
            for y in [0, 0.5, 1] as [CGFloat] {
                let corner = CGPoint(x: editor.minX + x * (editor.width - 34), y: editor.minY + y * (editor.height - 34))
                pins.append(PlacedPin(teardrop: CGRect(origin: corner, size: CGSize(width: 34, height: 34)), area: nil))
                for share in [CGSize(width: 0.04, height: 0.05), CGSize(width: 0.4, height: 0.3), CGSize(width: 0.97, height: 0.2), CGSize(width: 0.97, height: 0.9)] {
                    let extent = CGSize(width: editor.width * share.width, height: (editor.height - 68) * share.height)
                    let area = CGRect(x: editor.minX + x * (editor.width - extent.width), y: editor.minY + 34 + y * (editor.height - 68 - extent.height),
                                      width: extent.width, height: extent.height)
                    for (tipX, tipY) in [(area.minX, area.minY - 34), (area.maxX - 34, area.minY - 34), (area.minX, area.maxY), (area.maxX - 34, area.maxY)] {
                        pins.append(PlacedPin(teardrop: CGRect(x: tipX, y: tipY, width: 34, height: 34), area: area))
                    }
                }
            }
        }
        return pins
    }

    private func opened(_ pin: PlacedPin, size: CGSize, room: CGRect) -> PinPopoverPlace {
        let side = PinPopoverPlace.side(teardrop: pin.teardrop, area: pin.area, size: size, room: room, roomOnRight: true)
        return PinPopoverPlace(side, teardrop: pin.teardrop, area: pin.area, size: size, room: room)
    }

    private func frame(of place: PinPopoverPlace, size: CGSize) -> CGRect {
        let width = size.width + 26, height = size.height + 26, tip = place.tip
        switch place.edge {
        case .maxX: return CGRect(x: tip.x, y: tip.y - height / 2, width: width, height: height)
        case .minX: return CGRect(x: tip.x - width, y: tip.y - height / 2, width: width, height: height)
        case .maxY: return CGRect(x: tip.x - width / 2, y: tip.y, width: width, height: height)
        default: return CGRect(x: tip.x - width / 2, y: tip.y - height, width: width, height: height)
        }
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
