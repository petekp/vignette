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
        let captured = LiveCapturedInk(ink: [mark], windows: [window: frame], showsMenu: false)
        XCTAssertEqual(captured.marks(for: [mark], windows: [window: frame]), [mark])
        XCTAssertNil(captured.marks(for: [mark], windows: [window: frame.offsetBy(dx: 280, dy: 30)]))
        XCTAssertNil(captured.marks(for: [mark], windows: [window: CGRect(origin: frame.origin, size: CGSize(width: 500, height: 400))]))
        XCTAssertNil(captured.marks(for: [mark], windows: [:]), "the window closed")
        XCTAssertNil(captured.marks(for: [mark, pin(at: .zero)], windows: [window: frame]), "another pin came")
    }

    func testACaptureOfAMenuKeepsThePinsWhereTheyWereWithTheirWordsNow() {
        let then = pin(at: CGPoint(x: 400, y: 350))
        let offset = CGVector(dx: 280, dy: 30)
        var now = LiveWindows.translated(then, by: offset)
        now.livePin?.words = "this item"
        let captured = LiveCapturedInk(ink: [then], windows: [window: frame], showsMenu: true)
        let marks = captured.marks(for: [now], windows: [window: frame.offsetBy(dx: offset.dx, dy: offset.dy)])
        XCTAssertEqual(marks?.first?.livePin?.tip, CGPoint(x: 400, y: 350))
        XCTAssertEqual(marks?.first?.livePin?.words, "this item")
    }
}
