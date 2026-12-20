import XCTest

final class LiveInkHoldTests: XCTestCase {
    private let lift = Date(timeIntervalSinceReferenceDate: 1000)

    private func agentMark() -> Mark {
        var mark = Mark(geometry: .ellipse(CGRect(x: 0, y: 0, width: 40, height: 20)))
        mark.agent = true
        return mark
    }

    func testALiftWithInkPendingStartsTheWait() {
        var hold = LiveInkHold()
        let id = UUID()
        hold.drew(id)
        XCTAssertNil(hold.commitsAt, "the pen is still down")
        XCTAssertEqual(hold.lifted(at: lift, seconds: 2), lift.addingTimeInterval(2))
        XCTAssertTrue(hold.isPending(id))
    }

    func testALiftWithNothingPendingWaitsForNothing() {
        var hold = LiveInkHold()
        XCTAssertNil(hold.lifted(at: lift, seconds: 2))
        hold.drew(UUID())
        _ = hold.commit()
        XCTAssertNil(hold.lifted(at: lift, seconds: 2), "committed ink does not wait again")
    }

    func testAPressStopsTheWaitAndTheNextLiftStartsItAfresh() {
        var hold = LiveInkHold()
        hold.drew(UUID())
        _ = hold.lifted(at: lift, seconds: 2)
        XCTAssertTrue(hold.pressed(), "a wait was running, so its fill goes back")
        XCTAssertNil(hold.commitsAt)
        XCTAssertFalse(hold.pressed(), "a second press has no wait to stop")
        let later = lift.addingTimeInterval(1.5)
        XCTAssertEqual(hold.lifted(at: later, seconds: 2), later.addingTimeInterval(2))
    }

    func testCommitHandsOverEveryPendingMarkOldestFirst() {
        var hold = LiveInkHold()
        let first = UUID(), second = UUID()
        hold.drew(first)
        hold.drew(second)
        _ = hold.lifted(at: lift, seconds: 2)
        XCTAssertEqual(hold.commit().marks, [first, second])
        XCTAssertTrue(hold.pending.isEmpty)
        XCTAssertNil(hold.commitsAt)
        XCTAssertEqual(hold.ink, [first, second], "committed ink is still this hold's, for Esc")
    }

    func testLaterStrokesArePendingAfterACommit() {
        var hold = LiveInkHold()
        let first = UUID(), second = UUID()
        hold.drew(first)
        _ = hold.commit()
        hold.drew(second)
        XCTAssertEqual(hold.lifted(at: lift, seconds: 2), lift.addingTimeInterval(2))
        XCTAssertEqual(hold.takeBack().marks, [second])
        XCTAssertEqual(hold.ink, [first], "taking back leaves the committed ink")
    }

    func testTakingBackAPickBringsBackTheAgentsMark() {
        var hold = LiveInkHold()
        let original = LiveInkHold.Picked(mark: agentMark(), window: 42)
        let copy = UUID()
        hold.drew(copy, picking: original)
        let back = hold.takeBack()
        XCTAssertEqual(back.marks, [copy])
        XCTAssertEqual(back.picked, [original])
        XCTAssertTrue(hold.picked.isEmpty)
    }

    func testCommittingAPickHandsOverTheAgentsMarkToRemove() {
        var hold = LiveInkHold()
        let original = LiveInkHold.Picked(mark: agentMark(), window: nil)
        hold.drew(UUID(), picking: original)
        XCTAssertEqual(hold.commit().picked, [original])
        XCTAssertTrue(hold.takeBack().picked.isEmpty, "a committed pick is not taken back")
    }

    func testAnErasedMarkLeavesTheHoldForGood() {
        var hold = LiveInkHold()
        let kept = UUID(), erased = UUID()
        hold.drew(kept)
        hold.drew(erased, picking: LiveInkHold.Picked(mark: agentMark(), window: nil))
        hold.removed([erased])
        XCTAssertEqual(hold.pending, [kept])
        XCTAssertFalse(hold.ink.contains(erased))
        XCTAssertTrue(hold.takeBack().picked.isEmpty, "an erased pick does not bring its agent's mark back")
    }

    func testErasingTheLastPendingMarkEndsTheWait() {
        var hold = LiveInkHold()
        let id = UUID()
        hold.drew(id)
        _ = hold.lifted(at: lift, seconds: 2)
        hold.removed([id])
        XCTAssertNil(hold.commitsAt)
        XCTAssertNil(hold.lifted(at: lift, seconds: 2), "a tap's lift with nothing pending starts no wait")
    }

    func testNoWaitCommitsAtTheLift() {
        var hold = LiveInkHold()
        hold.drew(UUID())
        XCTAssertEqual(hold.lifted(at: lift, seconds: 0), lift)
        XCTAssertEqual(hold.lifted(at: lift, seconds: -1), lift, "a negative wait is none")
    }

    func testTheFillRunsThroughTheNewestMarkFirstInProportionToLength() {
        let times = LiveInkHold.fillTimes(lengths: [300, 100], over: 2)
        XCTAssertEqual(times.map(\.start), [0, 1.5])
        XCTAssertEqual(times.map(\.duration), [1.5, 0.5])
    }

    func testAMarkWithNoLengthTakesNoTimeOfTheFill() {
        let times = LiveInkHold.fillTimes(lengths: [0, 200], over: 2)
        XCTAssertEqual(times.map(\.start), [0, 0])
        XCTAssertEqual(times.map(\.duration), [0, 2])
        XCTAssertEqual(LiveInkHold.fillTimes(lengths: [0], over: 2).map(\.duration), [0])
    }
}
