import XCTest

@MainActor
final class InkGelWarmthTests: XCTestCase {
    func testNoClearRunsOnceTheHoldEnds() throws {
        try XCTSkipIf(InkGel.metal == nil, "no Metal device")
        let warmth = LiveInk.gelWarmth
        defer { warmth.letGo() }
        let endings: [(String, (LiveInk) -> Void)] = [
            ("the keys up", { $0.chordChanged(.ended) }),
            ("another key", { $0.chordChanged(.interrupted) }),
            ("esc", { $0.cancelHold() }),
            ("sleep or another Space", { $0.cutInkingShort(because: "test") }),
        ]
        for (name, end) in endings {
            let liveInk = LiveInk(mayInk: { true })
            liveInk.isInking = true
            let before = warmth.clears
            warmth.keep()
            RunLoop.main.run(until: Date().addingTimeInterval(InkGelWarmth.every * 1.5))
            XCTAssertEqual(warmth.clears, before + 2, name)
            end(liveInk)
            XCTAssertFalse(liveInk.isInking, name)
            let ended = warmth.clears
            RunLoop.main.run(until: Date().addingTimeInterval(InkGelWarmth.every * 2.5))
            XCTAssertEqual(warmth.clears, ended, name)
        }
    }
}
