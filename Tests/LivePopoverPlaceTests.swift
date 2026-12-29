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
}
