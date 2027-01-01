import AppKit
import XCTest

final class LiveBoxTests: XCTestCase {
    private let id = UUID(), window: CGWindowID = 42
    private let area = CGRect(x: 100, y: 100, width: 200, height: 120)
    private let screen = CGRect(x: 0, y: 0, width: 1440, height: 900)
    private var place: Pin.Place { .area(area, tip: .bottomRight) }

    private func drag(_ part: LiveBox.Part, from start: Pin.Place? = nil, in room: CGRect = CGRect(x: 0, y: 0, width: 600, height: 400)) -> LiveBoxDrag {
        LiveBoxDrag(part: part, start: start ?? place, grab: CGPoint(x: 150, y: 150), room: room)
    }

    private func frame(_ drag: LiveBoxDrag, by x: CGFloat, _ y: CGFloat) -> CGRect? {
        guard case .area(let frame, _) = drag.place(at: CGPoint(x: 150 + x, y: 150 + y)).place else { return nil }
        return frame
    }

    func testABoxMovesWholeAndStopsAtItsWindowsEdge() {
        XCTAssertEqual(frame(drag(.inside), by: 40, -30), CGRect(x: 140, y: 70, width: 200, height: 120))
        XCTAssertEqual(frame(drag(.marker), by: 900, 900), CGRect(x: 400, y: 280, width: 200, height: 120))
        XCTAssertEqual(frame(drag(.inside), by: -900, 0), CGRect(x: 0, y: 100, width: 200, height: 120))
    }

    func testAnEdgeAndACornerGoWithThePointerUntilTheBoxIsAsSmallAsItMayBe() {
        XCTAssertEqual(frame(drag(.side(.left)), by: -60, 50), CGRect(x: 40, y: 100, width: 260, height: 120))
        XCTAssertEqual(frame(drag(.side(.topLeft)), by: 40, -50), CGRect(x: 140, y: 50, width: 160, height: 170))
        XCTAssertEqual(frame(drag(.side(.right)), by: -900, 0), CGRect(x: 100, y: 100, width: LiveBoxDrag.smallest, height: 120))
    }

    func testABoxThatBeganPastALimitKeepsWhatItHad() {
        let small = Pin.Place.area(CGRect(x: 590, y: 100, width: 30, height: 10), tip: .bottomRight)
        XCTAssertEqual(frame(drag(.inside, from: small), by: 50, 0), CGRect(x: 590, y: 100, width: 30, height: 10))
        XCTAssertEqual(frame(drag(.side(.top), from: small), by: 0, 50), CGRect(x: 590, y: 100, width: 30, height: 10))
    }

    func testALimitGivesALittleHoweverFarTheHandGoes() {
        let near = drag(.inside).place(at: CGPoint(x: 160 - 120, y: 150)).give.left, far = drag(.inside).place(at: CGPoint(x: -5000, y: 150)).give.left
        XCTAssertLessThan(near, 0)
        XCTAssertLessThan(far, near)
        XCTAssertGreaterThan(far, -10)
        XCTAssertEqual(drag(.inside).place(at: CGPoint(x: 170, y: 150)).give, .zero)
    }

    private func box(isOpen: Bool = true, takesInside: Bool = true) -> LiveBox {
        LiveBox(id: id, place: place, marker: CGRect(x: 300, y: 190, width: 30, height: 30), window: window, isOpen: isOpen, takesInside: takesInside)
    }

    func testAPressInsideIsTheAppsUnlessTheCommentHasTheKeys() {
        XCTAssertEqual(box().part(at: CGPoint(x: 200, y: 160)), .inside)
        XCTAssertNil(box(takesInside: false).part(at: CGPoint(x: 200, y: 160)))
        XCTAssertEqual(box(takesInside: false).part(at: CGPoint(x: 101, y: 160)), .side(.left))
        XCTAssertEqual(box(takesInside: false).part(at: CGPoint(x: 101, y: 101)), .side(.topLeft))
        XCTAssertEqual(box(takesInside: false).part(at: CGPoint(x: 303, y: 217)), .marker, "over the corner it covers")
    }

    private func info(_ id: CGWindowID, _ owner: String, layer: CGWindowLevelKey, _ frame: CGRect, pid: pid_t = 10) -> [String: Any] {
        [kCGWindowNumber as String: id, kCGWindowOwnerPID as String: pid, kCGWindowOwnerName as String: owner,
         kCGWindowLayer as String: Int(CGWindowLevelForKey(layer)), kCGWindowAlpha as String: 1.0, kCGWindowBounds as String: frame.dictionaryRepresentation]
    }

    func testAPressOnABoxIsTheBoxsUnlessSomethingElseIsInFrontThere() {
        let point = CGPoint(x: 200, y: 160), over = CGRect(x: 150, y: 120, width: 100, height: 100), vignette: pid_t = 99
        let app = info(window, "Safari", layer: .normalWindow, CGRect(x: 0, y: 0, width: 800, height: 600))
        let watch = LiveBoxTap.Watch(boxes: [box()], ownWindows: [7], screens: [screen], visible: [screen])
        func isTheBoxs(_ above: [String: Any]?, _ watch: LiveBoxTap.Watch) -> Bool {
            LiveBoxTap.owner(of: point, in: watch, windows: { [above, app].compactMap { $0 } }, own: vignette)?.id == id
        }
        XCTAssertTrue(isTheBoxs(nil, watch))
        XCTAssertTrue(isTheBoxs(info(2, "Window Server", layer: .cursorWindow, over), watch), "the pointer, which is a window while the screen is recorded")
        XCTAssertTrue(isTheBoxs(info(14, "Dock", layer: .dockWindow, screen), watch))
        XCTAssertTrue(isTheBoxs(info(8, "Vignette", layer: .floatingWindow, over, pid: vignette), watch), "a window of Vignette's that takes no press")
        XCTAssertFalse(isTheBoxs(info(7, "Vignette", layer: .floatingWindow, over, pid: vignette), watch))
        XCTAssertFalse(isTheBoxs(info(3, "Mail", layer: .normalWindow, over), watch))
        XCTAssertFalse(isTheBoxs(info(3, "UserNotificationCenter", layer: .modalPanelWindow, over), watch))
        XCTAssertFalse(isTheBoxs(info(3, "Safari", layer: .popUpMenuWindow, CGRect(x: 600, y: 300, width: 100, height: 100)), watch), "the press closes the menu")
        var underThePopover = watch
        underThePopover.popovers = [over]
        XCTAssertFalse(isTheBoxs(nil, underThePopover))
    }

    private func event(_ type: CGEventType, at point: CGPoint) throws -> CGEvent {
        try XCTUnwrap(CGEvent(mouseEventSource: nil, mouseType: type, mouseCursorPosition: point, mouseButton: .left))
    }

    func testTheTapKeepsAPressItTookWithItsDragsAndItsReleaseAndNoOther() throws {
        let link = LiveBoxTap.Link(), inside = CGPoint(x: 200, y: 160), elsewhere = CGPoint(x: 700, y: 500)
        link.watch = LiveBoxTap.Watch(boxes: [box()], screens: [screen], visible: [screen])
        let app = info(window, "Safari", layer: .normalWindow, CGRect(x: 0, y: 0, width: 800, height: 600))
        func take(_ type: CGEventType, at point: CGPoint, with flags: CGEventFlags = []) throws -> (isKept: Bool, input: LiveBoxTap.Input?) {
            let event = try event(type, at: point)
            event.flags = flags
            return link.take(event, of: type, windows: { [app] }, own: 99)
        }
        func takesNone(_ types: [CGEventType], at point: CGPoint, with flags: CGEventFlags = []) throws -> Bool {
            try types.allSatisfy { let taken = try take($0, at: point, with: flags); return !taken.isKept && taken.input == nil }
        }

        guard case .pressed(id, .inside, inside, _)? = try take(.leftMouseDown, at: inside).input else { return XCTFail("the press") }
        XCTAssertTrue(link.holdsPress)
        XCTAssertTrue(try take(.leftMouseDragged, at: elsewhere).isKept)
        XCTAssertEqual(link.last, elsewhere)
        let release = try take(.leftMouseUp, at: elsewhere)
        XCTAssertTrue(release.isKept)
        guard case .released(elsewhere)? = release.input else { return XCTFail("the release") }
        XCTAssertFalse(link.holdsPress)

        XCTAssertTrue(try takesNone([.leftMouseUp], at: inside), "a release with no press before it")
        XCTAssertTrue(try takesNone([.leftMouseDown, .leftMouseDragged, .leftMouseUp], at: elsewhere))
        XCTAssertTrue(try takesNone([.leftMouseDown, .leftMouseUp], at: inside, with: .maskControl), "a right click")

        XCTAssertTrue(try take(.leftMouseDown, at: inside).isKept)
        XCTAssertTrue(try takesNone([.leftMouseDown, .leftMouseDragged, .leftMouseUp], at: elsewhere), "a press after a release that never came")
        XCTAssertTrue(try take(.leftMouseDown, at: inside).isKept)
        link.forgetPress()
        XCTAssertTrue(try takesNone([.leftMouseDragged, .leftMouseUp], at: inside), "a press let go of")
    }

    private let frameTime = 1.0 / 120

    private func settle(_ motion: inout LiveBoxMotion, each: (LiveBoxMotion) -> Void = { _ in }) {
        for _ in 0..<240 {
            motion.step(dt: frameTime, at: place, edge: .right)
            each(motion)
        }
    }

    func testABoxLetGoPastALimitGoesOnFromWhereItWasAndRests() {
        var motion = LiveBoxMotion()
        motion.isSelected = true
        for step in 1...20 {
            motion.give = LiveBoxSides(left: CGFloat(step) * -0.3, right: CGFloat(step) * -0.3)
            motion.step(dt: frameTime, at: place, edge: .right)
        }
        let held = motion.sides.left
        motion.letGo()
        XCTAssertEqual(motion.sides.left, held, accuracy: 0.001)
        motion.step(dt: frameTime, at: place, edge: .right)
        XCTAssertLessThan(motion.sides.left, held, "it was on its way out")
        settle(&motion)
        XCTAssertTrue(motion.isAtRest)
        XCTAssertEqual(motion.look.handles, 1)
    }

    func testAJumpBeforeTheLastOneRestsAddsToItAndNoMore() {
        func left(jumpingAt frames: [Int]) -> [CGFloat] {
            var motion = LiveBoxMotion(), place = place
            return (0..<40).map { frame in
                if frames.contains(frame) {
                    place = place.offsetBy(CGVector(dx: 10, dy: 0))
                    motion.jumped(by: LiveBoxSides(left: -10, right: -10))
                }
                motion.step(dt: frameTime, at: place, edge: .right)
                return motion.sides.left
            }
        }
        for (both, each) in zip(left(jumpingAt: [0, 5]), zip(left(jumpingAt: [0]), left(jumpingAt: [5]))) {
            XCTAssertEqual(both, each.0 + each.1, accuracy: 0.1)
        }
    }

    func testThePopoverFallsBehindTheMarkerButNeverOntoIt() {
        for way: CGFloat in [-1, 1] {
            var motion = LiveBoxMotion(), furthest: CGFloat = 0
            for step in 0..<60 {
                motion.step(dt: frameTime, at: place.offsetBy(CGVector(dx: way * CGFloat(step) * 30, dy: 0)), edge: .right)
                furthest = max(furthest, abs(motion.behind.dx))
                XCTAssertGreaterThanOrEqual(motion.behind.dx, -LiveBoxMotion.mostToward)
            }
            XCTAssertGreaterThan(furthest, 0)
        }
    }

    func testWithReduceMotionABoxIsWhereItBelongsAtOnce() {
        var motion = LiveBoxMotion()
        motion.isReduced = true
        motion.isSelected = true
        motion.isLifted = true
        motion.jumped(by: LiveBoxSides(left: 40, top: 20, right: 40, bottom: 20))
        settle(&motion) { XCTAssertEqual($0.sides, .zero); XCTAssertEqual($0.look.lift, 0); XCTAssertEqual($0.behind, .zero) }
    }
}
