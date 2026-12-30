import XCTest

@MainActor
final class PinLiftTests: XCTestCase {
    private let id = UUID()
    private var tip = CGPoint(x: 200, y: 200)
    private var now: CFTimeInterval = 0

    private func offPointer() -> PinLift {
        now = CACurrentMediaTime()
        let lift = PinLift.offPointer(id, at: tip, scale: 1, whole: 34)
        lift.move(to: tip, facing: .upRight, pointer: tip)
        lift.pointerIsBare()
        return lift
    }

    private func move(_ lift: PinLift, to tip: CGPoint, facing: PinTeardrop.Orientation = .upRight, pointer: CGPoint) {
        self.tip = tip
        lift.move(to: tip, facing: facing, pointer: pointer)
    }

    private func drawnTip(_ lift: PinLift) -> CGPoint { tip.moved(by: lift.offset) }

    private func step(_ lift: PinLift, frames: Int) {
        for _ in 0..<frames {
            now += 1.0 / 120
            lift.step(at: now)
        }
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
}
