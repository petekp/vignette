import CoreGraphics
import XCTest

@MainActor
final class LiveCapturedInkTests: XCTestCase {
    private let window: CGWindowID = 42
    private let frame = CGRect(x: 100, y: 100, width: 600, height: 400)

    private func pin(at point: CGPoint, words: String = "") -> Mark {
        let style = UITweaks().markStyle
        var pin = LivePin(number: 1, at: .point(point), on: CGRect(x: 0, y: 0, width: 1440, height: 900), markStyle: style)
        pin.words = words
        return Mark(pin, markStyle: style)
    }

    func testACaptureIsUsedOnlyWhileItsWindowsStandWhereTheyStood() {
        let mark = pin(at: CGPoint(x: 400, y: 350))
        let captured = LiveCapturedInk(ink: [mark], new: [mark.id], windows: [window: frame], showsMenu: false)
        let other = pin(at: .zero)
        XCTAssertEqual(captured.marks(for: [mark], fresh: [mark.id], windows: [window: frame]), [mark])
        XCTAssertNil(captured.marks(for: [mark], fresh: [mark.id], windows: [window: frame.offsetBy(dx: 280, dy: 30)]))
        XCTAssertNil(captured.marks(for: [mark], fresh: [mark.id], windows: [window: CGRect(origin: frame.origin, size: CGSize(width: 500, height: 400))]))
        XCTAssertNil(captured.marks(for: [mark, other], fresh: [mark.id, other.id], windows: [window: frame]), "another pin came")
    }

    func testACaptureMadeWhileAnAskHadAPinIsNotUsedOnceThePinIsBack() {
        let sent = pin(at: CGPoint(x: 900, y: 350)), mark = pin(at: CGPoint(x: 400, y: 350))
        let captured = LiveCapturedInk(ink: [sent, mark], new: [mark.id], windows: [window: frame], showsMenu: false)
        XCTAssertNotNil(captured.marks(for: [sent, mark], fresh: [mark.id], windows: [window: frame]))
        XCTAssertNil(captured.marks(for: [sent, mark], fresh: [sent.id, mark.id], windows: [window: frame]))
    }

    func testTheCaptureOfAWindowThatClosedIsStillUsedThoughAPinHasGone() {
        let mark = pin(at: CGPoint(x: 400, y: 350)), empty = pin(at: CGPoint(x: 300, y: 200)), later = pin(at: .zero)
        var captured = LiveCapturedInk(ink: [mark, empty], new: [mark.id, empty.id], windows: [window: frame], showsMenu: false)
        XCTAssertNil(captured.marks(for: [mark], fresh: [mark.id], windows: [:]))
        captured.windowClosed(under: [later.id])
        XCTAssertNil(captured.marks(for: [mark], fresh: [mark.id], windows: [:]), "another pin's window closed")
        captured.windowClosed(under: [mark.id])
        XCTAssertEqual(captured.marks(for: [mark], fresh: [mark.id], windows: [:]), [mark])
        XCTAssertNil(captured.marks(for: [mark, later], fresh: [mark.id, later.id], windows: [:]), "it does not show the later pin")
        XCTAssertEqual(captured.marks(for: [mark, later], fresh: [mark.id], windows: [:]), [mark], "the later pin is another ask's")
        XCTAssertNil(captured.marks(for: [mark], fresh: [], windows: [:]), "the ask is not about the pins it was made for")
    }

    func testACaptureOfAMenuKeepsThePinsWhereTheyWereWithTheirWordsNow() {
        let then = pin(at: CGPoint(x: 400, y: 350))
        let offset = CGVector(dx: 280, dy: 30)
        var now = LiveWindows.translated(then, by: offset)
        now.livePin?.words = "this item"
        let captured = LiveCapturedInk(ink: [then], new: [then.id], windows: [window: frame], showsMenu: true)
        let marks = captured.marks(for: [now], fresh: [now.id], windows: [window: frame.offsetBy(dx: offset.dx, dy: offset.dy)])
        XCTAssertEqual(marks?.first?.livePin?.tip, CGPoint(x: 400, y: 350))
        XCTAssertEqual(marks?.first?.livePin?.words, "this item")
    }

    func testAPinMovedSinceAnOrdinaryCaptureNeedsANewOne() {
        let then = pin(at: CGPoint(x: 400, y: 350)), now = LiveWindows.translated(then, by: CGVector(dx: 30, dy: 0))
        let captured = LiveCapturedInk(ink: [then], new: [then.id], windows: [window: frame], showsMenu: false)
        XCTAssertNil(captured.marks(for: [now], fresh: [now.id], windows: [window: frame]))
    }

    func testAPinMovesWithinTheCaptureOfAMenuWhichKeepsTheOthersWhereTheyWere() {
        let style = UITweaks().markStyle, moved = pin(at: CGPoint(x: 400, y: 350)), other = pin(at: CGPoint(x: 300, y: 200))
        var captured = LiveCapturedInk(ink: [moved, other], new: [moved.id, other.id], windows: [window: frame], showsMenu: true)
        let area = LivePacket.Plan.area(CGRect(x: 50, y: 50, width: 500, height: 300), windows: [window], alone: [])
        XCTAssertEqual(captured.room(for: moved.id, on: window, of: frame.size, in: .window(window)), CGRect(x: 0, y: 0, width: 600, height: 400))
        XCTAssertEqual(captured.room(for: moved.id, on: window, of: frame.size, in: area), CGRect(x: 0, y: 0, width: 450, height: 250))
        XCTAssertNil(captured.room(for: moved.id, on: 43, of: frame.size, in: .window(window)), "the picture does not show that window")
        captured.move(moved.id, to: .point(CGPoint(x: 20, y: 30)), on: window, markStyle: style)
        let marks = captured.marks(for: [moved, other], fresh: [moved.id, other.id], windows: [window: frame.offsetBy(dx: 200, dy: 0)])
        XCTAssertEqual(marks?.compactMap { $0.livePin?.tip }, [CGPoint(x: 120, y: 130), CGPoint(x: 300, y: 200)])
    }
}
