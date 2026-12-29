import SwiftUI
import XCTest

final class MotionTests: XCTestCase {
    func testScaleClampsAndReduceMotionWins() {
        XCTAssertEqual(Motion.scale(reduceMotion: false, multiplier: 1), 1)
        XCTAssertEqual(Motion.scale(reduceMotion: false, multiplier: 0.5), 0.5)
        XCTAssertEqual(Motion.scale(reduceMotion: false, multiplier: 7), 1)
        XCTAssertEqual(Motion.scale(reduceMotion: false, multiplier: -1), 0)
        XCTAssertEqual(Motion.scale(reduceMotion: false, multiplier: .nan), 1)
        XCTAssertEqual(Motion.scale(reduceMotion: true, multiplier: 1), 0)
    }

    func testScaledTweaksTouchOnlyMotion() {
        let base = UITweaks()
        let off = base.scaledForMotion(0)
        let motion: Set<String> = ["flightArc", "flightDepth", "liveInkDrawOn", "inkSettle", "inkSettleStagger", "decisionLightMove"]
        let notMotion: Set<String> = ["textDragDelay", "introFunnelFade", "liveInkFieldDelay", "backdropTopFadeHeight", "decisionLightFade", "liveInkVeilFade"]
        for bound in UITweaks.bounds {
            let named = ["Duration", "Fade", "Slide", "Delay", "stagger"].contains { bound.name.contains($0) }
            if motion.contains(bound.name) || (named && !notMotion.contains(bound.name)) {
                XCTAssertEqual(off[keyPath: bound.path], 0, "\(bound.name) is motion")
            } else {
                XCTAssertEqual(off[keyPath: bound.path], base[keyPath: bound.path], "\(bound.name) is not motion")
            }
        }
        XCTAssertEqual(base.scaledForMotion(1), base)
        XCTAssertEqual(base.scaledForMotion(0.5).slideInDuration, base.slideInDuration / 2)
    }

    // MARK: Handing a flight over

    @MainActor func testAFlightHandsOverOnlyOnceItIsThere() {
        let duration = 0.4, bounce = 0.15, screenWide: CGFloat = 1138
        let spring = Spring(duration: duration, bounce: bounce)
        func short(at t: Double) -> CGFloat { abs(1 - spring.value(target: 1.0, time: t)) * screenWide }
        XCTAssertGreaterThan(short(at: duration * 1.15), 1,
                             "the nominal end of the motion leaves a screen-wide flight points short")
        let settled = Anim.settle(duration, bounce: bounce, distance: screenWide, within: 0.5)
        XCTAssertGreaterThan(settled, duration * 1.15)
        XCTAssertLessThanOrEqual(short(at: settled), 0.5, "within a pixel by then, so nothing steps")
        XCTAssertLessThan(Anim.settle(duration, bounce: bounce, distance: 20, within: 0.5), settled,
                          "a short hop is there sooner")
        XCTAssertEqual(Anim.settle(0, bounce: bounce, distance: screenWide, within: 0.5), 0,
                       "motion off hands over in the same turn")
    }

    @MainActor func testAFlightCoversItsTargetFromTheMomentItReachesIt() {
        let duration = 0.4, bounce = 0.15
        let spring = Spring(duration: duration, bounce: bounce)
        let covers = Anim.passesTarget(duration, bounce: bounce)
        let settled = Anim.settle(duration, bounce: bounce, distance: 1138, within: 0.5)
        XCTAssertLessThan(covers, settled, "the window comes up well before the spring is done")
        for t in stride(from: covers, through: settled, by: duration / 32) {
            XCTAssertGreaterThanOrEqual(spring.value(target: 1.0, time: t), 1,
                                        "past the target at \(t) s, so the frame drawn there is behind the flight")
        }
        XCTAssertGreaterThanOrEqual(Anim.passesTarget(duration, bounce: 0),
                                    Anim.settle(duration, bounce: 0, distance: 1138, within: 0.5),
                                    "a spring that does not overshoot never covers early")
        XCTAssertEqual(Anim.passesTarget(0, bounce: bounce), 0, "motion off covers and arrives in the same turn")
        let springCovers = FlightTiming.spring.covers(duration, distance: 1138, within: 0.5)
        XCTAssertLessThanOrEqual(FlightTiming.quickSpring.covers(duration, distance: 1138, within: 0.5), springCovers + 1.0 / 120,
                                 "the quick spring brings the editor's window up no later than the spring")
        XCTAssertLessThanOrEqual(FlightTiming.quickSpring.settles(duration, distance: 1138, within: 0.5),
                                 FlightTiming.spring.settles(duration, distance: 1138, within: 0.5),
                                 "and lands no later")
        let timings = FlightTiming.Choice.allCases.map { ($0.rawValue, $0.timing) } + [("slideOut", FlightTiming.slideOut)]
        for (name, timing) in timings {
            let covered = timing.covers(duration, distance: 1138, within: 0.5)
            XCTAssertGreaterThanOrEqual(timing.settles(duration, distance: 1138, within: 0.5), covered + 0.05 - 1e-9,
                                        "\(name) lands at least three refreshes after it covers, so the stack's panel is up")
            XCTAssertEqual(timing.covers(0, distance: 1138, within: 0.5), 0)
            XCTAssertEqual(timing.settles(0, distance: 1138, within: 0.5), 0)
        }
    }

    // MARK: The flight curve

    private let leg = FlightCurve(arc: 0.2, arcMax: 1000, depth: 0.5)

    func testFlightEndsExactlyWhereTheLayoutPutIt() {
        let from = CGPoint(x: 100, y: 400), to = CGPoint(x: 500, y: 100)
        for point in [from, to] {
            XCTAssertEqual(leg.placement(at: point, from: from, to: to), FlightCurve.Placement(offset: .zero, scale: 1))
        }
        XCTAssertEqual(leg.placement(at: CGPoint(x: 540, y: 70), from: from, to: to).offset, .zero)
    }

    func testFlightBowsAndSwellsMostInTheMiddle() {
        let from = CGPoint(x: 0, y: 0), to = CGPoint(x: 400, y: 0)
        let mid = leg.placement(at: CGPoint(x: 200, y: 0), from: from, to: to)
        XCTAssertEqual(mid.offset.width, 0, accuracy: 0.001)
        XCTAssertEqual(mid.offset.height, -80, accuracy: 0.001, "0.2 of 400 points, upward")
        XCTAssertEqual(mid.scale, 1.5, accuracy: 0.001)
        let quarter = leg.placement(at: CGPoint(x: 100, y: 0), from: from, to: to)
        XCTAssertEqual(quarter.offset.height, -60, accuracy: 0.001, "three quarters of the bow")
        XCTAssertLessThan(quarter.scale, mid.scale)
    }

    func testFlightBowIsCappedAndPerpendicular() {
        let capped = FlightCurve(arc: 0.2, arcMax: 30, depth: 0)
        let from = CGPoint(x: 0, y: 0), to = CGPoint(x: 600, y: 800)
        let mid = capped.placement(at: CGPoint(x: 300, y: 400), from: from, to: to)
        XCTAssertEqual(hypot(mid.offset.width, mid.offset.height), 30, accuracy: 0.001)
        XCTAssertEqual(mid.offset.width * 600 + mid.offset.height * 800, 0, accuracy: 0.01, "square to the path")
    }

    func testAPictureLeavingTheScreenCrossesTheEdgeLevelWithItsSlot() {
        let curve = FlightCurve(ui: UITweaks())
        for (from, slot, edge) in [(CGRect(x: 96, y: 85, width: 832, height: 516), CGRect(x: 1047, y: 447, width: 188, height: 120), 1024.0),
                                   (CGRect(x: 700, y: 60, width: 330, height: 900), CGRect(x: 1751, y: 640, width: 110, height: 300), 1728)] {
            let aimed = curve.aim(leaving: from, past: edge, levelWith: slot)
            let crossing = stride(from: 0.0, through: 1, by: 0.0001).map { curve.frame(at: $0, from: from, to: aimed) }.first { $0.minX >= edge }
            XCTAssertEqual(crossing?.minY ?? 0, slot.minY, accuracy: 1)
        }
    }

    func testFlightThatTurnsAroundKeepsBowingTheSameWay() {
        for (from, to) in [(CGPoint(x: 1400, y: 900), CGPoint(x: 756, y: 460)),
                           (CGPoint(x: 1400, y: 900), CGPoint(x: 1390, y: 300))]
        {
            let mid = CGPoint(x: (from.x + to.x) / 2, y: (from.y + to.y) / 2)
            XCTAssertEqual(leg.placement(at: mid, from: from, to: to).offset,
                           leg.placement(at: mid, from: to, to: from).offset)
        }
    }

    func testRetargetedFlightBlendsAndStillLandsOnItsTarget() {
        let was = leg.placement(at: CGPoint(x: 300, y: 400), from: .zero, to: CGPoint(x: 600, y: 0))
        let now = leg.placement(at: CGPoint(x: 300, y: 400), from: .zero, to: CGPoint(x: 300, y: 400))
        XCTAssertNotEqual(was.offset, .zero, "the old path still bows where the new one ends")
        XCTAssertEqual(now, FlightCurve.Placement(offset: .zero, scale: 1), "a path's own end is flat")
        XCTAssertEqual(FlightCurve.blend(was, now, 1), now, "settled, only the new path counts")
        XCTAssertEqual(FlightCurve.blend(was, now, 0), was, "the frame it is aimed again, only the old one")
        let half = FlightCurve.blend(was, now, 0.5)
        XCTAssertEqual(half.offset.width, was.offset.width / 2, accuracy: 0.001)
        XCTAssertEqual(half.offset.height, was.offset.height / 2, accuracy: 0.001)
    }

    func testFlightIsStraightWithMotionOff() {
        let curve = FlightCurve(ui: UITweaks().scaledForMotion(0))
        let from = CGPoint(x: 0, y: 0), to = CGPoint(x: 400, y: 300)
        let mid = curve.placement(at: CGPoint(x: 200, y: 150), from: from, to: to)
        XCTAssertEqual(mid, FlightCurve.Placement(offset: .zero, scale: 1))
        XCTAssertNotEqual(FlightCurve(ui: UITweaks()).placement(at: CGPoint(x: 200, y: 150), from: from, to: to).offset, .zero,
                          "the tuned defaults do bow")
    }

    @MainActor
    func testSpringTweenSettlesWithoutOvershootAndReversesFromWhereItIs() throws {
        try XCTSkipUnless(RefreshProbe.screenRefreshes(),
                          "The screen is not refreshing, as while it is locked, so its display link never ticks.")
        var seen: [CGFloat] = []
        var onTick: (CGFloat) -> Void = { seen.append($0) }
        let tween = Tween(initial: 0) { onTick($0) }
        let done = expectation(description: "settled")
        tween.animate(to: 1, duration: 0.3) { done.fulfill() }
        wait(for: [done], timeout: 2)
        XCTAssertEqual(tween.value, 1)
        XCTAssertEqual(seen, seen.sorted(), "a critically damped spring never overshoots")
        XCTAssertLessThanOrEqual(seen.max() ?? 0, 1)

        var turn: (value: CGFloat, at: CFTimeInterval)?
        var backUp: [(value: CGFloat, at: CFTimeInterval)] = []
        let back = expectation(description: "back up")
        onTick = { value in
            let at = CACurrentMediaTime()
            if turn != nil {
                backUp.append((value, at))
            } else if value > 0, value <= 0.6 {
                turn = (value, at)
                tween.animate(to: 1, duration: 0.3) { back.fulfill() }
            }
        }
        func goDown() {
            tween.animate(to: 0, duration: 0.3) {
                guard turn == nil else { return }
                tween.set(1)
                goDown()
            }
        }
        goDown()
        wait(for: [back], timeout: 10)
        let turned = try XCTUnwrap(turn), next = try XCTUnwrap(backUp.first)
        let fastest = CGFloat(Tween.omega(settling: 0.3) / exp(1)) * CGFloat(next.at - turned.at)
        XCTAssertLessThanOrEqual(abs(next.value - turned.value), fastest + 0.05,
                                 "turned back mid-flight, the value moves on from where it was, no faster than the spring can")
        XCTAssertLessThanOrEqual(backUp.map(\.value).max() ?? 0, 1)
        XCTAssertEqual(tween.value, 1)
    }

    @MainActor
    func testSpringStepNeverPassesItsTargetHoweverLateTheTickIs() {
        let omega = 6.6 / 0.3
        for dt in [0.008, 0.016, 0.042, 0.06, 0.1, 0.4] {
            var value: CGFloat = 0, velocity: CGFloat = 0
            for _ in 0..<400 {
                (value, velocity) = Tween.spring(value: value, velocity: velocity, target: 1, omega: omega, dt: dt)
                XCTAssertLessThanOrEqual(value, 1, "a tick \(Int(dt * 1000)) ms late carried the value past its target")
            }
            XCTAssertEqual(value, 1, accuracy: 0.001, "and it still arrives")
        }
    }
}

@MainActor
private final class RefreshProbe: NSObject {
    private var ticked = false

    @objc private func tick(_ link: CADisplayLink) { ticked = true }

    static func screenRefreshes() -> Bool {
        guard let screen = NSScreen.main else { return true }
        let probe = RefreshProbe()
        let link = screen.displayLink(target: probe, selector: #selector(tick))
        link.add(to: .main, forMode: .common)
        defer { link.invalidate() }
        let deadline = Date(timeIntervalSinceNow: 0.5)
        while !probe.ticked && Date() < deadline {
            RunLoop.main.run(until: Date(timeIntervalSinceNow: 0.02))
        }
        return probe.ticked
    }
}
