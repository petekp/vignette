import XCTest

@MainActor
final class PinLiftTests: XCTestCase {
    private let id = UUID()
    private var tip = CGPoint(x: 200, y: 200)
    private var now: CFTimeInterval = 0

    private func offPointer() -> PinLift {
        now = CACurrentMediaTime()
        let lift = PinLift.offPointer(id, at: tip, scale: 1, whole: 34)
        lift.move(to: tip, facing: .upRight, pointer: tip, from: tip)
        lift.pointerIsBare()
        return lift
    }

    private func move(_ lift: PinLift, to tip: CGPoint, facing: PinTeardrop.Orientation = .upRight, pointer: CGPoint, from start: CGPoint? = nil) {
        self.tip = tip
        lift.move(to: tip, facing: facing, pointer: pointer, from: start ?? tip)
    }

    private func drawnTip(_ lift: PinLift) -> CGPoint { tip.moved(by: lift.offset) }

    private func step(_ lift: PinLift, frames: Int) {
        for _ in 0..<frames {
            now += 1.0 / 120
            lift.step(at: now)
        }
    }

    private func skipWithoutMotion() throws {
        try XCTSkipIf(Settings.shared.motionScale == 0, "Reduce Motion is on, so the marker is in its place at once")
    }

    private func assertClose(_ a: CGPoint, _ b: CGPoint, within distance: CGFloat = 0.001, line: UInt = #line) {
        XCTAssertLessThanOrEqual(hypot(a.x - b.x, a.y - b.y), distance, line: line)
    }

    func testAMarkerStartsOverThePointersAndGoesWithTheHand() {
        let lift = offPointer()
        XCTAssertEqual(lift.size, 10.0 / 34, accuracy: 0.001)
        assertClose(drawnTip(lift), CGPoint(x: 204, y: 196))
        move(lift, to: CGPoint(x: 240, y: 260), pointer: CGPoint(x: 240, y: 260))
        assertClose(drawnTip(lift), CGPoint(x: 244, y: 256))
    }

    func testAPlaceThatChangesMidwayMovesNothingAtOnceAndIsReached() {
        let lift = offPointer(), pointer = CGPoint(x: 230, y: 206)
        move(lift, to: pointer, pointer: pointer)
        lift.grow()
        step(lift, frames: 5)
        let before = drawnTip(lift)
        move(lift, to: CGPoint(x: 200, y: 200), pointer: pointer)
        assertClose(drawnTip(lift), before)
        lift.letGo()
        step(lift, frames: 240)
        assertClose(drawnTip(lift), CGPoint(x: 200, y: 200))
        XCTAssertEqual(lift.size, 1)
        XCTAssertNil(PinLift.of(id))
    }

    func testAMarkerInPlaceTurnsWhenTheDragGoesOverToAnotherSide() {
        let lift = offPointer()
        lift.grow()
        step(lift, frames: 240)
        XCTAssertTrue(lift.isInPlace)
        let before = lift.direction
        move(lift, to: tip, facing: .downRight, pointer: tip)
        XCTAssertEqual(lift.direction, before)
        XCTAssertFalse(lift.isInPlace)
        now = CACurrentMediaTime()
        step(lift, frames: 8)
        XCTAssertGreaterThan(lift.direction.dx, 0.7)
        step(lift, frames: 240)
        XCTAssertEqual(lift.direction.dy, 0.7071, accuracy: 0.001)
    }

    func testAMarkerThatWasInPlaceBeforeTheButtonCameUpIsOverAtOnce() {
        let lift = offPointer()
        lift.grow()
        step(lift, frames: 240)
        XCTAssertNotNil(PinLift.of(id))
        lift.letGo()
        XCTAssertNil(PinLift.of(id))
    }

    func testHalfATurnAtTheScreensEdgeGoesOverTheBox() throws {
        try skipWithoutMotion()
        for (first, last, start) in [(PinTeardrop.Orientation.upRight, PinTeardrop.Orientation.downLeft, CGPoint(x: 100, y: 120)),
                                     (.downRight, .upLeft, CGPoint(x: 300, y: 120)), (.upRight, .downLeft, CGPoint(x: 300, y: 280))] {
            let lift = offPointer(), inward = CGVector(dx: start.x - tip.x, dy: start.y - tip.y)
            move(lift, to: tip, facing: first, pointer: tip, from: start)
            lift.grow()
            step(lift, frames: 240)
            move(lift, to: tip, facing: last, pointer: tip, from: start)
            now = CACurrentMediaTime()
            var mostOverBox: CGFloat = -1
            for _ in 0..<240 {
                step(lift, frames: 1)
                mostOverBox = max(mostOverBox, (lift.direction.dx * inward.dx + lift.direction.dy * inward.dy) / hypot(inward.dx, inward.dy))
            }
            XCTAssertGreaterThan(mostOverBox, 0.95)
            XCTAssertTrue(lift.isInPlace)
            lift.letGo()
            step(lift, frames: 2)
        }
    }

    func testALateFrameMovesTheMarkerNoFurtherThanASixtiethOfASecondDoes() throws {
        try skipWithoutMotion()
        let lift = offPointer(), start = CGPoint(x: 200, y: 200), pointer = CGPoint(x: 500, y: 202)
        move(lift, to: pointer, pointer: pointer)
        lift.grow()
        step(lift, frames: 240)
        move(lift, to: start, pointer: pointer)
        lift.letGo()
        now = CACurrentMediaTime() + 0.2
        lift.step(at: now)
        XCTAssertGreaterThan(drawnTip(lift).x, 470)
        step(lift, frames: 240)
        assertClose(drawnTip(lift), start)
    }

    func testAClicksMarkerCountsAsGrowingUntilItIsNearlyWhole() throws {
        try skipWithoutMotion()
        let lift = offPointer()
        lift.letGo()
        step(lift, frames: 6)
        XCTAssertTrue(PinLift.isOneGrowing)
        step(lift, frames: 240)
        XCTAssertFalse(PinLift.isOneGrowing)
    }

    func testThePointersNextMarkerWaitsUntilTheCommentsHasFaded() {
        var growth = PointerMarkerGrowth()
        growth.step(isAway: true, at: 1, settling: 0.3)
        growth.wait(until: 1.1)
        growth.step(isAway: false, at: 1.09, settling: 0.3)
        XCTAssertEqual(growth.share, 0)
        for frame in 0..<120 { growth.step(isAway: false, at: 1.1 + Double(frame) / 120, settling: 0.3) }
        XCTAssertEqual(growth.share, 1)
    }
}
