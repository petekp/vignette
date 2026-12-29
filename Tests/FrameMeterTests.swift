import XCTest

final class FrameMeterTests: XCTestCase {
    private let refresh = 1.0 / 120

    private func counts(_ add: (FrameMeter) -> Void) -> FrameMeter.Counts {
        let meter = FrameMeter("test", by: .display, screenRate: 120)
        add(meter)
        return meter.take().counts
    }

    func testAFrameEverySecondRefreshIsHalfTheRateAndEachIsLate() {
        let counts = counts { meter in
            for frame in 0...20 { meter.add(10 + Double(frame) * 2 * refresh, behind: 5 * refresh) }
        }
        XCTAssertEqual(counts.rate, 60, accuracy: 0.01)
        XCTAssertEqual(counts.late, 20)
        XCTAssertEqual(counts.behind / Double(counts.timed), 5 * refresh, accuracy: 0.0001)
    }

    func testTheTimeAtRestBetweenTwoMovementsIsNoLateFrame() {
        let counts = counts { meter in
            for start in [10.0, 12.0] {
                for frame in 0...10 { meter.add(start + Double(frame) * refresh, moves: frame < 10) }
            }
        }
        XCTAssertEqual(counts.rate, 120, accuracy: 0.01)
        XCTAssertEqual(counts.late, 0)
        XCTAssertEqual(counts.longest, refresh, accuracy: 0.0001)
    }

    func testAFrameToldOfAfterALaterOneMakesNoLongGapAfterIt() {
        let counts = counts { meter in
            for frame in [0, 1, 3, 2, 4, 5] { meter.add(10 + Double(frame) * refresh) }
        }
        XCTAssertEqual(counts.rate, 120, accuracy: 0.01)
        XCTAssertEqual(counts.outOfOrder, 1)
        XCTAssertEqual(counts.longest, 2 * refresh, accuracy: 0.0001)
    }

    func testAFrameTheDisplayNeverShowedIsNotCounted() {
        let counts = counts { meter in
            for time in [10, 10 + refresh, 0, 10 + 3 * refresh] { meter.add(time) }
        }
        XCTAssertEqual(counts.frames, 3)
        XCTAssertEqual(counts.late, 1)
        XCTAssertEqual(counts.longest, 2 * refresh, accuracy: 0.0001)
    }
}
