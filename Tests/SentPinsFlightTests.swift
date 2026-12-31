import XCTest

@MainActor
final class SentPinsFlightTests: XCTestCase {
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
    private let cards = [CGRect(x: 1307, y: 779, width: 188, height: 120), CGRect(x: 1390, y: 700, width: 105, height: 190)]

    private func leaving(circles: Double) -> SentPinsLeaving {
        var leaving = SentPinsLeaving.standard
        leaving.circles = circles
        return leaving
    }

    private func flight(from start: CGPoint, to card: CGRect, _ leaving: SentPinsLeaving) -> SentPinsFlight {
        let look = Settings.shared.data.ui.markStyle, side = look.pin.side
        let tint = PinGel.Tint.pin(.person, resolved: false, over: .zero, backdrop: nil, markStyle: look)
        let pin = SentPinsFlight.Pin(number: 1, square: CGRect(x: start.x - side / 2, y: start.y - side / 2, width: side, height: side),
                                     tip: PinGel.Corner(right: false, bottom: true), area: nil, tint: tint)
        return SentPinsFlight([pin], landing: CGPoint(x: card.minX - 16, y: card.minY + 15), landingTint: tint, style: look.pin,
                              in: .init(bounds: screen, card: card), leaving: leaving)
    }

    private func pin(_ flight: SentPinsFlight, at time: Double) -> CGRect { flight.look(at: time).melted[0].rect }

    func testAPinThatGoesRoundItsCardComesInFrontOnlyWhereItIsClearOfTheCard() {
        var wentRound = 0
        for card in cards {
            for x in stride(from: 900.0, through: 1490, by: 59) {
                for y in stride(from: 420.0, through: 960, by: 45) {
                    let flight = flight(from: CGPoint(x: x, y: y), to: card, leaving(circles: 1))
                    guard flight.isBehind(at: 0) else { continue }
                    wentRound += 1
                    let step = 1.0 / 120
                    var time = 0.0
                    while flight.isBehind(at: time + step), time < flight.length { time += step }
                    XCTAssertFalse(pin(flight, at: time).intersects(card), "from \(x), \(y)")
                    XCTAssertFalse(pin(flight, at: time + step).intersects(card), "from \(x), \(y)")
                    XCTAssertFalse(flight.isBehind(at: flight.length), "from \(x), \(y)")
                }
            }
        }
        XCTAssertGreaterThan(wentRound, 100)
    }

    func testAPinMovesInTheFirstFrameAndSlowsAllTheWayWhenItGoesStraight() {
        let flight = flight(from: CGPoint(x: 180, y: 200), to: cards[0], leaving(circles: 1))
        XCTAssertFalse(flight.isBehind(at: 0))
        let leaves = SentPinsMotion.gathers, step = 1.0 / 60
        func far(_ time: Double) -> CGFloat {
            let (from, to) = (pin(flight, at: time), pin(flight, at: time + step))
            return hypot(to.midX - from.midX, to.midY - from.midY)
        }
        let steps = (0..<15).map { far(leaves + Double($0) * step) }
        XCTAssertGreaterThan(steps[0], 40)
        for (one, next) in zip(steps, steps.dropFirst()) { XCTAssertLessThan(next, one) }
    }
}
