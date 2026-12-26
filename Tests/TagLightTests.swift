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
}
