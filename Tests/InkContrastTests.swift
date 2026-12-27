import CoreGraphics
import XCTest

final class InkContrastTests: XCTestCase {
    func testTheInkTakesTheColourThatStandsOutAndOneColourAStroke() {
        let contrast = InkContrast(ice: CGColor(srgbRed: 0, green: 0.522, blue: 1, alpha: 1),
                                   deep: CGColor(srgbRed: 0.02, green: 0.1, blue: 0.57, alpha: 1))
        XCTAssertFalse(contrast.deepWins(behind: 0), "ice on black")
        XCTAssertTrue(contrast.deepWins(behind: 1), "deep blue on white")
        XCTAssertFalse(contrast.deepWins(behind: 0.3))
        XCTAssertTrue(contrast.deepWins(behind: 0.4))
    }

    func testGelsEdgeAnswersWhatItLiesOnAndHoldsNearTheLine() {
        XCTAssertEqual(InkContrast.ground(behind: 0), 0)
        XCTAssertEqual(InkContrast.ground(behind: 0.5), 1, "content between dark and white takes the full edge")
        XCTAssertEqual(InkContrast.ground(behind: 1), 0.5)
        XCTAssertEqual(InkContrast.ground(behind: 0.36, was: 0, margin: 0.25), 0, "near the line, what it lay on holds")
        XCTAssertEqual(InkContrast.ground(behind: 0.34, was: 1, margin: 0.25), 1)
        XCTAssertEqual(InkContrast.ground(behind: 0.6, was: 0, margin: 0.25), 1)
        XCTAssertEqual(InkContrast.ground(behind: 1, was: 0, margin: 4), 0.5, "white content counts as white at any margin")
        XCTAssertEqual(InkContrast.ground(behind: 0, was: 1, margin: 4), 0, "black content counts as dark at any margin")

        XCTAssertEqual(InkContrast.ground(dark: 0, between: 0, white: 0), 0, "with nothing read, dark content")
        XCTAssertEqual(InkContrast.ground(dark: 97, between: 3, white: 0), 0, "a line that only touches light content keeps its edge")
        XCTAssertEqual(InkContrast.ground(dark: 0, between: 0, white: 10), 0.5)
        XCTAssertEqual(InkContrast.ground(dark: 0, between: 5, white: 5), 1)
    }

    func testANewColourFadesAndOneMidFadeTurnsItRoundWithoutAJump() {
        let frame = 1.0 / 120
        var fade = InkColourFade(at: 0, now: 0)
        XCTAssertFalse(fade.isFading)
        var shown = fade.step(to: 0, toward: 1, settling: 0.5)
        XCTAssertEqual(shown, 0, "the new colour starts fading from where the line is")
        var now = 0.0
        var steps: [CGFloat] = []
        while now < 0.1 {
            now += frame
            let next = fade.step(to: now, toward: 1, settling: 0.5)
            steps.append(next - shown)
            shown = next
        }
        XCTAssertGreaterThan(shown, 0.2)
        XCTAssertLessThan(shown, 0.6, "a tenth of a second in, it is still on its way")
        XCTAssertLessThan(steps.max() ?? 1, 0.05, "no frame jumps")

        let turned = shown
        now += frame
        shown = fade.step(to: now, toward: 0, settling: 0.5)
        XCTAssertLessThan(abs(shown - turned), 0.05, "the reversal starts from where it was")
        now += frame
        let carried = fade.step(to: now, toward: 0, settling: 0.5)
        XCTAssertGreaterThan(carried, shown, "it keeps its speed for a moment before it turns round")
        shown = carried
        while now < 1 {
            now += frame
            let next = fade.step(to: now, toward: 0, settling: 0.5)
            XCTAssertLessThan(abs(next - shown), 0.05, "no frame jumps")
            shown = next
        }
        XCTAssertEqual(shown, 0)
        XCTAssertFalse(fade.isFading)
    }

    func testAColourThatChangesAfterTheLineWentUndrawnStillFades() {
        var fade = InkColourFade(at: 0, now: 0)
        XCTAssertEqual(fade.step(to: 30, toward: 1, settling: 0.5), 0)
        XCTAssertLessThan(fade.step(to: 30 + 1.0 / 60, toward: 1, settling: 0.5), 0.1)
        XCTAssertTrue(fade.isFading)
    }

    func testWithoutMotionANewColourShowsAtOnce() {
        var fade = InkColourFade(at: 0, now: 0)
        XCTAssertEqual(fade.step(to: 1, toward: 1, settling: 0), 1)
        XCTAssertFalse(fade.isFading)
    }
}
