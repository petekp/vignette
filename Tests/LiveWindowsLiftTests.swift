import AppKit
import XCTest

final class LiveWindowsLiftTests: XCTestCase {
    func testAnOverlayLiftedAsTheKeysGoBackStaysUpWhileNothingCoversItsWindow() {
        let lift = LiveWindows.Lift(cause: .keysBack, since: 10)
        XCTAssertFalse(lift.ends(coveredByAnotherApp: false, marksCoveredBy: [], at: 10.02), "the app brings its window forward about 20 ms later")
        XCTAssertFalse(lift.ends(coveredByAnotherApp: false, marksCoveredBy: [], at: 10 + LiveWindows.Lift.limit))
        XCTAssertTrue(lift.ends(coveredByAnotherApp: false, marksCoveredBy: [], at: 10 + LiveWindows.Lift.limit + 0.01))
        XCTAssertTrue(lift.ends(coveredByAnotherApp: true, marksCoveredBy: [], at: 10.02), "another app's window over it covers its marks at once")
    }

    func testAnOverlayLiftedAsItsAppComesForwardGoesDownOnceTheAppHasRaisedItsWindow() {
        let lift = LiveWindows.Lift(cause: .activating, since: 10)
        XCTAssertFalse(lift.ends(coveredByAnotherApp: true, marksCoveredBy: [], at: 10.1))
        XCTAssertTrue(lift.ends(coveredByAnotherApp: false, marksCoveredBy: [], at: 10.1))
        XCTAssertTrue(lift.ends(coveredByAnotherApp: true, marksCoveredBy: [], at: 10 + LiveWindows.Lift.limit + 0.01))
    }

    func testAnOverlayOverTheVeilStaysUntilAWindowThatWasNotOverItsMarksIs() {
        let lift = LiveWindows.Lift(cause: .overVeil(coveredBy: [7]), since: 10)
        XCTAssertFalse(lift.ends(coveredByAnotherApp: true, marksCoveredBy: [], at: 60))
        XCTAssertFalse(lift.ends(coveredByAnotherApp: true, marksCoveredBy: [7], at: 60), "the box was drawn over it")
        XCTAssertTrue(lift.ends(coveredByAnotherApp: false, marksCoveredBy: [7, 8], at: 10.01))
    }

    func testAClearOverlayStaysUpUntilAWindowCoversIt() {
        let lift = LiveWindows.Lift(cause: .clear, since: 10)
        XCTAssertFalse(lift.ends(coveredByAnotherApp: false, marksCoveredBy: [], at: 60))
        XCTAssertTrue(lift.ends(coveredByAnotherApp: false, marksCoveredBy: [7], at: 10.01))
    }

    @MainActor
    func testAnOverlayFloatsOnlyWhileNoWindowCoversItAndSinksBeforeOneComesForward() {
        let windows = LiveWindows(), host = titled(.normal), tracked = track(UUID(), on: host, in: windows, asAnotherApps: true)
        let other = titled(.normal)
        defer { [other, tracked.overlay, host].forEach { $0.close() } }
        windows.floatIfClear(tracked, now: CACurrentMediaTime())
        XCTAssertNil(tracked.lift)

        other.orderOut(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        windows.floatIfClear(tracked, now: CACurrentMediaTime())
        XCTAssertEqual(tracked.lift?.cause, .clear)
        host.orderFrontRegardless()
        XCTAssertTrue(isOver(tracked.overlay, host))

        windows.sinkClear { _ in true }
        windows.floatIfClear(tracked, now: CACurrentMediaTime())
        XCTAssertNil(tracked.lift)
        other.orderFrontRegardless()
        XCTAssertTrue(isOver(other, tracked.overlay))
        XCTAssertTrue(isOver(tracked.overlay, host))
    }

    @MainActor
    func testTheFrontWindowsOverlayFloatsAsTheKeysGoBackToAnAppThatIsNotInFront() {
        let windows = LiveWindows()
        let back = titled(.normal), front = titled(.normal, x: 600)
        let behind = track(UUID(), on: back, in: windows, asAnotherApps: true), before = track(UUID(), on: front, in: windows, asAnotherApps: true)
        defer { [before.overlay, behind.overlay, front, back].forEach { $0.close() } }
        XCTAssertNotEqual(NSWorkspace.shared.frontmostApplication, .current)
        windows.keysGoingBack(to: .current)
        XCTAssertEqual(before.lift?.cause, .keysBack)
        XCTAssertNil(behind.lift)
        front.orderFrontRegardless()
        XCTAssertTrue(isOver(before.overlay, front))
    }

    @MainActor
    func testAnOverlayFloatsOnAsVignetteTakesTheKeysUnlessOneOfItsTitledWindowsLiesOverIt() {
        let windows = LiveWindows(), own = ProcessInfo.processInfo.processIdentifier
        let page = NSWindow(contentRect: CGRect(x: 200, y: 200, width: 300, height: 200), styleMask: [.borderless], backing: .buffered, defer: false)
        page.isReleasedWhenClosed = false
        page.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        let tracked = track(UUID(), on: page, in: windows, asAnotherApps: true, pid: own + 1)
        windows.floatIfClear(tracked, now: CACurrentMediaTime())
        windows.activated(own)
        XCTAssertEqual(tracked.lift?.cause, .clear)
        let settings = titled(.normal)
        defer { [settings, tracked.overlay, page].forEach { $0.close() } }
        windows.activated(own)
        XCTAssertNil(tracked.lift)
    }

    @MainActor
    func testAKeyInAnAppPutsItsOverlayUnderTheWindowItOpensNext() {
        let windows = LiveWindows(), host = titled(.normal), tracked = track(UUID(), on: host, in: windows, asAnotherApps: true)
        windows.floatIfClear(tracked, now: CACurrentMediaTime())
        windows.keyPressed(in: tracked.pid + 1)
        XCTAssertEqual(tracked.lift?.cause, .clear)
        windows.keyPressed(in: tracked.pid)
        windows.floatIfClear(tracked, now: CACurrentMediaTime())
        XCTAssertNil(tracked.lift)
        let list = titled(.normal)
        defer { [list, tracked.overlay, host].forEach { $0.close() } }
        XCTAssertTrue(isOver(list, tracked.overlay))
        XCTAssertTrue(isOver(tracked.overlay, host))
    }

    @MainActor
    func testAnOverlayWhoseWindowIsAwayIsNotOrderedInAsItGoesBack() {
        let windows = LiveWindows(), host = titled(.normal), tracked = track(UUID(), on: host, in: windows, asAnotherApps: true)
        defer { [tracked.overlay, host].forEach { $0.close() } }
        windows.floatIfClear(tracked, now: CACurrentMediaTime())
        host.animationBehavior = .none
        [host, tracked.overlay].forEach { $0.orderOut(nil) }
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        XCTAssertTrue(tracked.onScreen)
        windows.sinkClear { _ in true }
        XCTAssertNil(tracked.lift)
        XCTAssertEqual(tracked.overlay.level, .normal)
        XCTAssertFalse(tracked.overlay.isVisible)
    }

    @MainActor
    func testAFloatingOverlayThatIsNotOnTheScreenWithItsWindowComesBack() {
        let windows = LiveWindows(), host = titled(.normal), tracked = track(UUID(), on: host, in: windows, asAnotherApps: true)
        defer { [tracked.overlay, host].forEach { $0.close() } }
        windows.floatIfClear(tracked, now: CACurrentMediaTime())
        XCTAssertEqual(tracked.lift?.cause, .clear)
        tracked.overlay.orderOut(nil)
        RunLoop.main.run(until: Date().addingTimeInterval(0.5))
        assertATickReadsAgain(windows) { windows.keepInPlace(tracked, now: CACurrentMediaTime()) }
        XCTAssertTrue(isOver(tracked.overlay, host))
    }

    @MainActor
    func testOverlaysFloatInTheOrderOfTheirWindows() {
        let windows = LiveWindows()
        let back = titled(.normal), front = titled(.normal, x: 600)
        let behind = track(UUID(), on: back, in: windows, asAnotherApps: true), before = track(UUID(), on: front, in: windows, asAnotherApps: true)
        defer { [before.overlay, behind.overlay, front, back].forEach { $0.close() } }
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        windows.floatIfClear(before, now: CACurrentMediaTime())
        assertATickReadsAgain(windows) { windows.floatIfClear(behind, now: CACurrentMediaTime()) }
        XCTAssertEqual([before, behind].map { $0.lift?.cause }, [.clear, .clear])
        XCTAssertTrue(isOver(before.overlay, behind.overlay))
        XCTAssertTrue(isOver(behind.overlay, front))
    }

    @MainActor
    func testAMarkPlacedOnAWindowThatHasJustMovedKeepsItsPlaceOnIt() {
        let windows = LiveWindows(), host = titled(.normal), tracked = track(UUID(), on: host, in: windows, asAnotherApps: true)
        defer {
            windows.stop()
            [tracked.overlay, host].forEach { $0.close() }
        }
        windows.askedForTree = [tracked.pid]
        let moved = tracked.frame.offsetBy(dx: 30, dy: 50), onWindow = CGRect(x: 100, y: 90, width: 40, height: 20)
        let mark = Mark(id: UUID(), geometry: .ellipse(onWindow.offsetBy(dx: moved.minX, dy: moved.minY)))
        windows.pin(mark, to: LiveWindows.Target(id: tracked.id, pid: tracked.pid, app: nil, frame: moved))
        XCTAssertEqual(tracked.pins.last?.mark.geometry, .ellipse(onWindow))
        XCTAssertEqual(tracked.frame, moved)
        XCTAssertEqual(tracked.overlay.frame, StateReport.flipped(moved))
    }

    func testOnlyAnOrdinaryWindowOverAMarkCoversIt() {
        let mark = CGRect(x: 100, y: 100, width: 80, height: 60), over = CGRect(x: 150, y: 120, width: 300, height: 200)
        func window(_ id: CGWindowID, pid: pid_t = 2, layer: Int = 0, alpha: Double = 1, _ frame: CGRect) -> [String: Any] {
            [kCGWindowNumber as String: id, kCGWindowOwnerPID as String: pid, kCGWindowLayer as String: layer,
             kCGWindowAlpha as String: alpha, kCGWindowBounds as String: frame.dictionaryRepresentation]
        }
        let windows = [
            window(1, over), window(2, CGRect(x: 180, y: 160, width: 300, height: 200)), window(3, layer: 3, over), window(4, alpha: 0, over),
            window(5, pid: 1, over), window(6, pid: 1, over), window(7, CGRect(x: 100, y: 100, width: 300, height: 28)),
            window(8, CGRect(x: 100, y: 100, width: 300, height: 41)),
        ]
        XCTAssertEqual(LiveWindows.windows(windows, covering: [mark], own: 1, ownTitled: [6]), [1, 6, 8])
        XCTAssertEqual(LiveWindows.windows(windows, covering: [], own: 1, ownTitled: [6]), [])
    }

    func testATeardropIsSeenWhileAnyPartOfItShowsPastTheWindowsInFront() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982), drop = CGRect(x: 100, y: 100, width: 30, height: 30)
        func isSeen(past covers: [CGRect]) -> Bool { LiveWindows.isSeen(drop, past: covers, on: [screen]) }
        XCTAssertTrue(isSeen(past: []))
        XCTAssertFalse(isSeen(past: [CGRect(x: 0, y: 0, width: 400, height: 400)]))
        XCTAssertTrue(isSeen(past: [CGRect(x: 110, y: 0, width: 400, height: 400)]))
        XCTAssertFalse(isSeen(past: [CGRect(x: 103, y: 0, width: 400, height: 400)]), "a sliver cannot be made out")
        XCTAssertFalse(isSeen(past: [CGRect(x: 0, y: 0, width: 115, height: 400), CGRect(x: 115, y: 0, width: 400, height: 400)]))
        XCTAssertFalse(LiveWindows.isSeen(drop.offsetBy(dx: 0, dy: 1000), past: [], on: [screen]))
    }

    func testACommentIsSeenByItsBoxOrItsTeardrop() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982), markStyle = UITweaks().markStyle, style = markStyle.pin
        let pin = LivePin(number: 1, at: .area(CGRect(x: 400, y: 300, width: 300, height: 200), tip: .bottomRight), on: screen, markStyle: markStyle)
        func isSeen(past covers: [CGRect], on screen: CGRect) -> Bool {
            LiveWindows.parts(of: pin, style).contains { LiveWindows.isSeen($0, past: covers, on: [screen]) }
        }
        let overTheCorner = CGRect(x: 600, y: 400, width: 400, height: 400)
        XCTAssertFalse(LiveWindows.isSeen(pin.square(style), past: [overTheCorner], on: [screen]))
        XCTAssertTrue(isSeen(past: [overTheCorner], on: screen), "the rest of the box shows")
        XCTAssertTrue(isSeen(past: [CGRect(x: 300, y: 200, width: 380, height: 280)], on: screen), "only the teardrop's corner shows")
        XCTAssertFalse(isSeen(past: [CGRect(x: 300, y: 200, width: 600, height: 500)], on: screen))
        XCTAssertTrue(isSeen(past: [], on: CGRect(x: 0, y: 0, width: 600, height: 982)), "the box reaches past the screen's edge")
        XCTAssertFalse(isSeen(past: [], on: CGRect(x: 0, y: 0, width: 390, height: 982)))
        XCTAssertFalse(isSeen(past: [CGRect(x: 380, y: 280, width: 400, height: 100), CGRect(x: 380, y: 360, width: 400, height: 200)], on: screen))
    }

    func testEveryWindowInFrontHidesAPinButAClearPanelOverTheScreen() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982), over = CGRect(x: 100, y: 100, width: 300, height: 200)
        func window(_ id: CGWindowID, pid: pid_t = 2, layer: Int = 0, _ frame: CGRect) -> [String: Any] {
            [kCGWindowNumber as String: id, kCGWindowOwnerPID as String: pid, kCGWindowLayer as String: layer,
             kCGWindowBounds as String: frame.dictionaryRepresentation]
        }
        func covers(_ window: [String: Any]) -> Bool { !LiveWindows.hiding(in: [window], own: 1, ownTitled: [6], screens: [screen]).isEmpty }
        XCTAssertTrue(covers(window(1, over)))
        XCTAssertTrue(covers(window(2, screen)), "an app in full screen")
        XCTAssertTrue(covers(window(3, layer: 3, over)))
        XCTAssertFalse(covers(window(4, layer: 3, screen)))
        XCTAssertFalse(covers(window(5, pid: 1, over)))
        XCTAssertTrue(covers(window(6, pid: 1, over)))
    }

    @MainActor
    func testAnOverlayRaisedOverTheVeilComesOverALaterPanelAndGoesBackAboveItsWindow() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let pin = UUID(), windows = LiveWindows()
        let host = titled(.normal), tracked = track(pin, on: host, in: windows)
        let first = LiveVeilPanel(screen: screen)
        defer { [first, tracked.overlay, host].forEach { $0.close() } }

        windows.riseOverVeil(pin, and: [pin])
        XCTAssertTrue(isOver(tracked.overlay, first))
        let later = LiveVeilPanel(screen: screen)
        defer { later.close() }
        XCTAssertTrue(isOver(later, tracked.overlay))
        assertATickReadsAgain(windows) { windows.riseOverVeil(pin, and: [pin]) }
        XCTAssertTrue(isOver(tracked.overlay, later))
        host.orderFrontRegardless()
        XCTAssertTrue(isOver(tracked.overlay, later))

        assertATickReadsAgain(windows) { windows.sinkFromVeil() }
        XCTAssertFalse(tracked.isOverVeil)
        XCTAssertTrue(isOver(later, tracked.overlay))
        XCTAssertTrue(isOver(tracked.overlay, host))
    }

    @MainActor
    func testAnOverlayOnAFloatingWindowStaysOverThatWindowWhileTheVeilShows() {
        let pin = UUID(), windows = LiveWindows()
        let host = titled(.floating), tracked = track(pin, on: host, in: windows)
        defer { [tracked.overlay, host].forEach { $0.close() } }
        windows.riseOverVeil(pin, and: [pin])
        XCTAssertTrue(isOver(tracked.overlay, host))
        windows.sinkFromVeil()
        XCTAssertTrue(isOver(tracked.overlay, host))
    }

    @MainActor
    func testACommentOnAWindowOpenedAgainWhileItsPopoverClosesTurnsThatOneRound() throws {
        let liveInk = LiveInk(mayInk: { true }), host = titled(.normal), id = UUID(), style = UITweaks().markStyle
        let tracked = track(id, on: host, in: liveInk.windows)
        liveInk.windows.reader.onScreen = { WindowList.describe([tracked.id]) }
        defer { [tracked.overlay, host].forEach { $0.close() } }
        XCTAssertNotEqual(tracked.frame.origin, .zero)
        let pin = LivePin(number: 1, at: .point(CGPoint(x: 60, y: 60)), on: CGRect(origin: .zero, size: tracked.frame.size), markStyle: style)
        tracked.pins = [LiveWindows.Placed(mark: Mark(id: id, pin, markStyle: style))]
        liveInk.windows.show(markStyle: style, textStyle: UITweaks().textStyle, drawingOn: [], pulsing: [])
        _ = liveInk.pins.restore([LivePins.Entry(id: id, number: 1, words: "Make this blue")])
        liveInk.openField(on: id)
        let first = try XCTUnwrap(liveInk.note)
        XCTAssertTrue(first.isShown)
        liveInk.closeField()
        XCTAssertNil(liveInk.note)
        liveInk.openField(on: id)
        let again = try XCTUnwrap(liveInk.note)
        XCTAssertTrue(again.hanging === first.hanging)
        XCTAssertTrue(again.isShown)
        again.close()
    }

    @MainActor
    private func titled(_ level: NSWindow.Level, x: CGFloat = 200) -> NSWindow {
        let window = NSWindow(contentRect: CGRect(x: x, y: 200, width: 300, height: 200), styleMask: [.titled], backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.level = level
        window.orderFrontRegardless()
        RunLoop.main.run(until: Date().addingTimeInterval(0.1))
        return window
    }

    @MainActor
    private func track(_ pin: Mark.ID, on host: NSWindow, in windows: LiveWindows, asAnotherApps: Bool = false,
                       pid: pid_t = ProcessInfo.processInfo.processIdentifier) -> LiveWindows.Tracked {
        let id = CGWindowID(host.windowNumber), frame = StateReport.flipped(host.frame)
        let tracked = LiveWindows.Tracked(id: id, pid: pid, app: nil, frame: frame, host: asAnotherApps ? nil : host)
        tracked.pins = [LiveWindows.Placed(mark: Mark(id: pin, geometry: .ellipse(CGRect(x: 40, y: 60, width: 40, height: 20))))]
        tracked.overlay.place(over: frame, extent: frame)
        windows.windows[id] = tracked
        windows.orderAbove(tracked)
        return tracked
    }

    @MainActor
    private func assertATickReadsAgain(_ windows: LiveWindows, after step: () -> Void, line: UInt = #line) {
        let readBefore: [String: Any] = [:]
        windows.isTicking = true
        defer { (windows.isTicking, windows.tickList) = (false, nil) }
        windows.tickList = WindowList.onScreen() + [readBefore]
        step()
        XCTAssertFalse(windows.windowList().contains(where: \.isEmpty), line: line)
    }

    @MainActor
    private func isOver(_ window: NSWindow, _ other: NSWindow) -> Bool {
        let frontToBack = (NSWindow.windowNumbers(options: []) ?? []).map(\.intValue)
        guard let front = frontToBack.firstIndex(of: window.windowNumber), let back = frontToBack.firstIndex(of: other.windowNumber) else { return false }
        return front < back
    }
}
