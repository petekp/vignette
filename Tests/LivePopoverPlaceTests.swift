import AppKit
import XCTest

final class LivePopoverPlaceTests: XCTestCase {
    func testACommentChangesSidesOnlyWithoutRoomAndReturnsOnlyWithRoomToSpare() {
        let screen = CGRect(x: 0, y: 25, width: 1500, height: 875), size = CGSize(width: 280, height: 90)
        func side(_ x: CGFloat, _ y: CGFloat, now: PopoverPlace.Edge, wanted: PopoverPlace.Edge = .right, clearOf pins: [CGRect] = []) -> PopoverPlace.Edge {
            PopoverPlace.side(size, hungFrom: CGRect(x: x - 14, y: y - 14, width: 28, height: 28), now: now, wanted: wanted, on: screen) { pins }
        }
        let lastRight = 1500 - PopoverPlace.windowMargin - size.width - ReplyContent.arrowLength - 14
        XCTAssertEqual(side(lastRight, 400, now: .right), .right)
        XCTAssertEqual(side(lastRight + 2, 400, now: .right), .left)
        XCTAssertEqual(side(lastRight - PopoverPlace.returnRoom + 2, 400, now: .left), .left)
        XCTAssertEqual(side(lastRight - PopoverPlace.returnRoom - 2, 400, now: .left), .right)
        XCTAssertEqual(side(100, 400, now: .left, wanted: .left), .right)

        let lastLow = 900 - PopoverPlace.windowMargin - PopoverPlace.arrowRoom
        XCTAssertEqual(side(700, lastLow - 1, now: .right), .right, "it slides up along its side first")
        XCTAssertEqual(side(700, lastLow + 2, now: .right), .above)
        XCTAssertEqual(side(700, lastLow - 10, now: .above), .above)
        XCTAssertEqual(side(700, 40, now: .right), .below)
        XCTAssertEqual(side(700, 40, now: .above, wanted: .above), .below)

        let pinOnTheLeft = CGRect(x: lastRight - 150, y: 390, width: 28, height: 28)
        XCTAssertEqual(side(lastRight + 2, 400, now: .right, clearOf: [pinOnTheLeft]), .above)
    }

    func testACommentInACornerKeepsItsArrowOnItsPinAndDoesNotGoBackAndForth() {
        let screen = CGRect(x: 0, y: 25, width: 1500, height: 875), size = CGSize(width: 280, height: 90)
        for wanted in PopoverPlace.Edge.allCases {
            var now = wanted, changes = 0
            for step in 0...240 {
                let point = CGPoint(x: 1380 + CGFloat(step) * 0.5, y: 780 + CGFloat(step) * 0.5)
                let at = CGRect(x: point.x - 14, y: point.y - 14, width: 28, height: 28)
                let next = PopoverPlace.side(size, hungFrom: at, now: now, wanted: wanted, on: screen)
                if next != now { changes += 1 }
                now = next
                XCTAssertEqual(PopoverPlace.side(size, hungFrom: at.offsetBy(dx: -1, dy: -1), now: now, wanted: wanted, on: screen), now)
                XCTAssertFalse(PopoverPlace.body(size, hungFrom: at, edge: now, on: screen).intersects(at))
            }
            XCTAssertLessThanOrEqual(changes, 2, "\(wanted)")
        }
    }

    @MainActor
    func testACommentThatRunsOutOfRoomStaysOnItsSideUntilItFadesOver() throws {
        let visible = try XCTUnwrap(NSScreen.main).visibleFrame
        let window = NSPanel(contentRect: CGRect(x: visible.maxX - 500, y: visible.midY, width: 300, height: 200), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        let popover = HangingPopover()
        popover.content = NSView()
        popover.resize(to: CGSize(width: 200, height: 80))
        popover.open(animated: false)
        defer { popover.close(animated: false); window.close() }
        let at = CGRect(x: 140.5, y: 90, width: 20, height: 20)
        popover.hang(from: window.contentView ?? NSView(), at: at, place: PopoverPlace(at: at, edge: .right, body: .zero, foot: .zero), animated: false)
        let shown = try XCTUnwrap(popover.window), size = popover.size
        let lastRight = visible.maxX - PopoverPlace.windowMargin - size.width - ReplyContent.arrowLength - at.maxX

        window.setFrameOrigin(CGPoint(x: lastRight.rounded(.up), y: visible.midY))
        shown.setFrameOrigin(CGPoint(x: shown.frame.minX, y: shown.frame.minY + 2))
        let halfAPointPast = shown.frame.minX
        popover.keepOnScreen { [] }
        XCTAssertEqual(shown.frame.minX, halfAPointPast)

        window.setFrameOrigin(CGPoint(x: lastRight.rounded(.up) + 20, y: visible.midY))
        let past = shown.frame.minX
        popover.keepOnScreen { [] }
        popover.resize(to: CGSize(width: size.width, height: size.height + 40))
        XCTAssertEqual(shown.frame.minX, past)

        let end = Date(timeIntervalSinceNow: 2)
        while popover.side == .right, Date() < end { RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02)) }
        XCTAssertEqual(popover.side, .left)
        XCTAssertEqual(popover.size.height, size.height + 40)
        XCTAssertLessThanOrEqual(try XCTUnwrap((popover.window as? PopoverPanel)?.bodyOnScreen).maxX, visible.maxX)
    }

    @MainActor
    func testACommentOpenedAgainWhileItsPopoverClosesTurnsThatOneRound() throws {
        let window = NSPanel(contentRect: CGRect(x: 300, y: 300, width: 300, height: 200), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        defer { window.close() }
        let host = try XCTUnwrap(window.contentView), at = CGRect(x: 140, y: 90, width: 20, height: 20)
        func comment(on pin: Mark.ID, at rect: CGRect) -> LiveNotePopover {
            let place = PopoverPlace(anchor: pin, at: rect, edge: .right, body: .zero, foot: .zero), note = LiveNotePopover(at: place)
            note.hang(from: host, at: rect, place: place, takingKeys: false)
            note.reveal()
            return note
        }
        let pin = UUID(), first = comment(on: pin, at: at)
        first.dismiss()
        let again = comment(on: pin, at: at)
        XCTAssertTrue(again.hanging === first.hanging)
        XCTAssertTrue(again.isShown)
        again.dismiss()
        let other = comment(on: UUID(), at: at.offsetBy(dx: 0, dy: 60))
        XCTAssertFalse(other.hanging === again.hanging)
        other.close()
    }

    @MainActor
    func testAPopoverUnderItsAppsSheetStaysOutOfSightUntilTheSheetHasBeenGoneAWhile() {
        let window = NSPanel(contentRect: CGRect(x: 300, y: 300, width: 300, height: 200), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.orderFrontRegardless()
        let popover = HangingPopover()
        popover.content = NSView()
        popover.resize(to: CGSize(width: 200, height: 80))
        popover.open(animated: false)
        defer { popover.close(animated: false); window.close() }
        let at = CGRect(x: 140, y: 90, width: 20, height: 20)
        popover.hang(from: window.contentView ?? NSView(), at: at, place: PopoverPlace(at: at, edge: .right, body: .zero, foot: .zero), animated: false)
        popover.panel.pointer = { [panel = popover.panel] in panel.bodyOnScreen.map { CGPoint(x: $0.midX, y: $0.midY) } ?? .zero }
        let sheet = HangingPopover.Over(frames: [CGRect(x: -5000, y: -5000, width: 10_000, height: 10_000)])

        popover.hide(under: sheet, inUse: true, now: 10)
        XCTAssertFalse(popover.isHidden)
        popover.hide(under: sheet, inUse: false, now: 10)
        XCTAssertTrue(popover.isHidden)
        XCTAssertEqual(popover.window?.ignoresMouseEvents, true)
        popover.hide(under: HangingPopover.Over(), inUse: false, now: 10.4)
        XCTAssertTrue(popover.isHidden)
        popover.hide(under: HangingPopover.Over(isUnsure: true), inUse: false, now: 10.4)
        popover.hide(under: HangingPopover.Over(), inUse: false, now: 10.8)
        XCTAssertTrue(popover.isHidden, "a key in the app starts the wait again")
        popover.hide(under: HangingPopover.Over(), inUse: false, now: 10.9)
        XCTAssertFalse(popover.isHidden)
        XCTAssertEqual(popover.window?.ignoresMouseEvents, false)
        popover.hide(under: sheet, inUse: false, now: 11)
        popover.hide(under: sheet, inUse: true, now: 11.1)
        XCTAssertFalse(popover.isHidden)

        let other = NSView(frame: window.contentView?.bounds ?? .zero)
        window.contentView?.addSubview(other)
        popover.hide(under: sheet, inUse: false, now: 12)
        popover.hang(from: other, at: at, place: PopoverPlace(at: at, edge: .right, body: .zero, foot: .zero), animated: false)
        XCTAssertFalse(popover.isHidden, "it left the window under the sheet")
    }
}
