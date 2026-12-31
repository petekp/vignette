import XCTest

final class LivePinTideTests: XCTestCase {
    func testLightHasNoSeamRoundTheRimAndNeverStepsOverTime() {
        for (lap, unevenness) in [(2.4, 0.8), (2.4, 0), (1, 1), (8, 1)] {
            var ui = UITweaks()
            ui.thinkingPinLap = lap
            ui.thinkingPinUnevenness = unevenness
            let tide = LivePinTide(ui)
            var shown = tide.strengths(at: 0), widestGap = 0.0, largestStep = 0.0, brightest = 0.0, faintest = 1.0
            for frame in 1...Int(60 * 120) {
                let next = tide.strengths(at: Double(frame) / 120)
                widestGap = zip(next, next.dropFirst() + next.prefix(1)).reduce(widestGap) { max($0, abs($1.0 - $1.1)) }
                largestStep = zip(next, shown).reduce(largestStep) { max($0, abs($1.0 - $1.1)) }
                brightest = next.reduce(brightest, max)
                faintest = next.reduce(faintest, min)
                shown = next
            }
            XCTAssertLessThan(widestGap, 0.15, "lap \(lap), unevenness \(unevenness)")
            XCTAssertLessThan(largestStep, 0.16 / lap, "lap \(lap), unevenness \(unevenness)")
            XCTAssertGreaterThan(brightest, 0.8)
            XCTAssertGreaterThan(faintest, 0)
        }
    }

    @MainActor
    func testEachPieceStartsOnThePictureTheOneBeforeItEndsOn() async throws {
        let tide = LivePinTide(UITweaks())
        let first = await tide.masks(over: 3), second = await tide.masks(over: 4)
        XCTAssertEqual(first.count, LivePinTide.shown.count)
        for (ends, starts) in zip(first, second) {
            let end = try XCTUnwrap(ends.last?.dataProvider?.data as Data?), start = try XCTUnwrap(starts.first?.dataProvider?.data as Data?)
            XCTAssertEqual(end, start)
            XCTAssertNotEqual(ends.first?.dataProvider?.data as Data?, end)
        }
    }
}
