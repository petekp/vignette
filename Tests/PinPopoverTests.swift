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
        let frame = panel.frame, body = try XCTUnwrap(panel.bodyOnScreen), bodyTop = body.maxY
        for x in stride(from: body.minX + 24, through: body.maxX - 24, by: 20) {
            for y in stride(from: bodyTop + 1, to: frame.maxY, by: 9) { XCTAssertTrue(passes(at: CGPoint(x: x, y: y)), "over it at \(x), \(y)") }
            for y in stride(from: body.minY + 1, to: bodyTop, by: 9) { XCTAssertFalse(passes(at: CGPoint(x: x, y: y)), "on it at \(x), \(y)") }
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
}

private final class ClickedWindow: NSWindow {
    private var key = false
    override var isKeyWindow: Bool { key }
    override func makeKey() { key = true }
}

private final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
}
