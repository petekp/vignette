import XCTest

final class TagLightTests: XCTestCase {
    func testLightNeverStepsWhenItIsTurnedOnAndOffAtOddMoments() {
        let places = (0...48).map { Double($0) / 48 }
        for rate in [60.0, 120.0] {
            var light = TagLight(), shown = places.map { light.level(at: $0) }, largestStep = 0.0, brightest = 0.0
            var turns = 0, nextTurn = 0.4
            for frame in 0..<Int(120 * rate) {
                let time = Double(frame) / rate
                if time > nextTurn {
                    light.turn(on: !light.isOn)
                    nextTurn += [0.07, 0.9, 2.3, 0.2, 7.1][turns % 5]
                    turns += 1
                }
                let motion = (40..<50).contains(time) ? 0.0 : (80..<90).contains(time) ? 0.5 : 1
                light.step(1 / rate, speed: 2.2, motion: motion)
                let next = places.map { light.level(at: $0) }
                largestStep = zip(next, shown).reduce(largestStep) { max($0, abs($1.0 - $1.1)) }
                brightest = next.reduce(brightest, max)
                shown = next
            }
            XCTAssertLessThan(largestStep, 5 / rate)
            XCTAssertGreaterThan(brightest, 0.9)
            XCTAssertLessThanOrEqual(brightest, 1)
        }
    }

    @MainActor
    func testATagGlowsAtEveryWidthItsCommentWrapsAt() throws {
        let session = TagSession(address: AgentAddress(client: .claude, id: "s"), names: ["Inbox"])
        let words = CommentWords.posted("@Inbox make this heading tighter, and keep the icon where it is.", color: .black, muted: false, session: session)
        let label = NSTextField(wrappingLabelWithString: "")
        let cell = try XCTUnwrap(label.cell as? NSTextFieldCell)
        for width in 280...300 {
            let size = CGSize(width: width, height: 32)
            let tag = try XCTUnwrap(TagLayers.make(for: words, in: cell, size: size, scale: 2).first)
            let glow = try XCTUnwrap(tag.glow.mask?.contents.map { $0 as! CGImage })
            let bytes = try XCTUnwrap(glow.dataProvider?.data) as Data
            XCTAssertTrue(bytes.contains { $0 > 0 }, "no glow at \(width) points")
        }
    }
}
