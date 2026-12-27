import AppKit
import SwiftUI
import XCTest

@MainActor
final class SetupPagerTests: XCTestCase {
    private var windows: [NSWindow] = []

    override func tearDown() async throws {
        windows.forEach { $0.contentView = nil }
        windows = []
    }

    private func put(_ view: NSView) -> NSWindow {
        let window = NSWindow(contentRect: NSRect(origin: .zero, size: SetupView.pageSize), styleMask: [.titled], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        windows.append(window)
        return window
    }

    private func pager(start: SetupModel.Page = .welcome) -> SetupPager {
        let pager = SetupPager(model: SetupModel(callbacks: .init(), scope: .whole, start: start))
        pager.show(start, forward: true, duration: 0)
        _ = put(pager)
        wait(0.05)
        return pager
    }

    private func shown(in pager: SetupPager) -> Set<SetupModel.Page> { Set(hosts(in: pager).filter(\.state.isShown).map(\.shows)) }

    private func hosts(in pager: SetupPager) -> [SetupPageHost] { pager.subviews.compactMap { $0 as? SetupPageHost } }

    private func drawn(in pager: SetupPager) -> [SetupModel.Page: CGFloat] {
        Dictionary(uniqueKeysWithValues: hosts(in: pager).filter { !$0.isHidden }.map { ($0.shows, $0.offset) })
    }

    private func up(in pager: SetupPager) -> [SetupModel.Page] { hosts(in: pager).filter(\.isUp).map(\.shows) }

    private func wait(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

    private var width: CGFloat { SetupView.pageSize.width }

    func testEveryPageIsReadyAndOnlyTheOneShownIsUp() {
        let pager = pager()
        XCTAssertEqual(Set(hosts(in: pager).map(\.shows)), [.welcome, .shortcut, .liveInk, .liveInkSetup, .agents])
        XCTAssertEqual(drawn(in: pager), [.welcome: 0])
        XCTAssertEqual(up(in: pager), [.welcome])
        XCTAssertEqual(shown(in: pager), [.welcome])
    }

    func testForwardAndBackSlideToOppositeSides() {
        let forward = pager(start: .shortcut)
        forward.show(.liveInk, forward: true, duration: 0.45)
        XCTAssertEqual(drawn(in: forward), [.shortcut: -width, .liveInk: 0])
        let back = pager(start: .shortcut)
        back.show(.welcome, forward: false, duration: 0.45)
        XCTAssertEqual(drawn(in: back), [.shortcut: width, .welcome: 0])
    }

    func testBackInTheMiddleOfASlideKeepsThePageItComesBackTo() {
        let pager = pager()
        pager.show(.shortcut, forward: true, duration: 0.2)
        pager.show(.welcome, forward: false, duration: 0.2)
        XCTAssertEqual(drawn(in: pager), [.welcome: 0, .shortcut: width])
        XCTAssertEqual(up(in: pager), [.welcome])
        wait(1)
        XCTAssertEqual(drawn(in: pager), [.welcome: 0])
    }

    func testTwoPagesOnInOneSlideLeavesOnlyTheLast() {
        let pager = pager()
        pager.show(.shortcut, forward: true, duration: 0.2)
        pager.show(.liveInk, forward: true, duration: 0.2)
        XCTAssertEqual(drawn(in: pager), [.welcome: -width, .shortcut: -width, .liveInk: 0])
        wait(1)
        XCTAssertEqual(drawn(in: pager), [.liveInk: 0])
    }

    func testAPageSlidingOutTakesNoPressAndIsHiddenFromVoiceOver() throws {
        let pager = pager()
        wait(0.2)
        let welcome = try XCTUnwrap(hosts(in: pager).first { $0.shows == .welcome })
        func takesAPress() -> Bool {
            stride(from: welcome.frame.minX, to: welcome.frame.maxX, by: 10).contains { x in
                stride(from: 0, to: welcome.frame.height, by: 10).contains { welcome.hitTest(NSPoint(x: x, y: $0)) != nil }
            }
        }
        XCTAssertTrue(takesAPress())
        XCTAssertFalse(welcome.isAccessibilityHidden())
        pager.show(.shortcut, forward: true, duration: 0.45)
        XCTAssertFalse(takesAPress())
        XCTAssertTrue(welcome.isAccessibilityHidden())
    }

    func testAPageSlidingInTakesPressesOnlyAsItReachesItsPlace() throws {
        let pager = pager()
        wait(0.2)
        let shortcut = try XCTUnwrap(hosts(in: pager).first { $0.shows == .shortcut })
        func takesAPress() -> Bool {
            stride(from: 0, to: width, by: 10).contains { x in
                stride(from: 0, to: shortcut.frame.height, by: 10).contains { shortcut.hitTest(NSPoint(x: x, y: $0)) != nil }
            }
        }
        pager.show(.shortcut, forward: true, duration: 0.45)
        XCTAssertFalse(takesAPress())
        wait(0.1)
        XCTAssertFalse(takesAPress())
        wait(0.6)
        XCTAssertTrue(takesAPress())
    }

    func testWhatAPageRunsStopsOnlyOnceItHasSlidOut() {
        let pager = pager()
        pager.show(.shortcut, forward: true, duration: 0.2)
        wait(0.05)
        XCTAssertEqual(shown(in: pager), [.welcome, .shortcut])
        wait(1)
        XCTAssertEqual(shown(in: pager), [.shortcut])
    }

    func testWithMotionOffThePagesSwapAtOnce() {
        let pager = pager()
        pager.show(.shortcut, forward: true, duration: 0)
        XCTAssertEqual(drawn(in: pager), [.shortcut: 0])
        wait(0.05)
        XCTAssertEqual(shown(in: pager), [.shortcut])
    }

    func testClosingTheWindowStopsWhatThePageRuns() {
        let pager = pager()
        windows.last?.contentView = nil
        XCTAssertEqual(shown(in: pager), [])
    }

    func testStartAndStopFollowThePageThoughItsViewIsHidden() {
        let state = SetupPageState()
        var events: [String] = []
        let view = Text("Page").whileShown { events.append("start") } stop: { events.append("stop") }
        let host = NSHostingView(rootView: view.environment(\.setupPageState, state))
        host.isHidden = true
        _ = put(host)
        host.layoutSubtreeIfNeeded()
        wait(0.1)
        XCTAssertEqual(events, [])
        state.isShown = true
        XCTAssertEqual(events, ["start"])
        state.isShown = false
        XCTAssertEqual(events, ["start", "stop"])
        state.isShown = true
        XCTAssertEqual(events, ["start", "stop", "start"])
    }
}
