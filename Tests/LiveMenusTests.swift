import XCTest

final class LiveMenusTests: XCTestCase {
    private let panel = LiveMenus.Window(id: 1, pid: 10, frame: CGRect(x: 100, y: 100, width: 200, height: 100))

    private func isAwaited(withoutMenu: Set<CGWindowID>, over pin: CGRect) -> Bool {
        !LiveMenus.awaited([panel], withoutMenu: withoutMenu, over: [pin]).isEmpty
    }

    func testTheFieldPassesOverOnlyAWindowKnownToHoldNoMenuAndClearOfThePins() {
        let beside = CGRect(x: 400, y: 100, width: 28, height: 34)
        let over = CGRect(x: 290, y: 150, width: 28, height: 34)
        XCTAssertFalse(isAwaited(withoutMenu: [panel.id], over: beside))
        XCTAssertTrue(isAwaited(withoutMenu: [panel.id], over: over), "the picture shows the window")
        XCTAssertTrue(isAwaited(withoutMenu: [], over: beside), "its app has not answered")
        XCTAssertTrue(isAwaited(withoutMenu: [2], over: beside), "the answer was about another window")
    }
}
