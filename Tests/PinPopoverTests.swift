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
}

private final class ClickedWindow: NSWindow {
    private var key = false
    override var isKeyWindow: Bool { key }
    override func makeKey() { key = true }
}

private final class KeyWindow: NSWindow {
    override var isKeyWindow: Bool { true }
}
