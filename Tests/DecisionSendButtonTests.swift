import XCTest

final class DecisionSendButtonTests: XCTestCase {
    func testTheFirstWordsStayInPlaceAndATitleTurnedBackGoesOnFromWhereItIs() {
        let faces: [SendTitleMotion.Face] = [.title("Send"), .title("Send Start now"), .title("Change to Folded corner"), .title("Not sent"), .sending]
        for (first, second) in faces.flatMap({ first in faces.filter { $0 != first }.map { (first, $0) } }) {
            for passed in [0.004, 0.03, 0.075, 0.15, 0.6] {
                var title = SendTitleMotion(first)
                title.show(second)
                let before = SendTitleRun(title, from: 0, motion: 1, fades: 1)
                var turned = before.title(at: passed)
                turned.show(first)
                let after = SendTitleRun(turned, from: passed, motion: 1, fades: 1)
                let step = SendTitleRun.step
                XCTAssertEqual(after.title(at: passed).width, before.title(at: passed).width, accuracy: 0.001)
                let speed = before.title(at: passed + step / 10).width - before.title(at: passed).width
                XCTAssertEqual(after.title(at: passed + step / 10).width - after.title(at: passed).width, speed, accuracy: 0.15, "\(first) to \(second) at \(passed)")
                XCTAssertEqual(after.rest.items.map(\.text), SendTitleMotion(first).items.map(\.text))
                XCTAssertEqual(after.title(at: passed + 5).width, SendTitleMotion(first).width)
                for title in before.steps + after.steps {
                    for item in title.items where item.role == .lead { XCTAssertEqual(title.x(of: item), SendTitleMotion.padding) }
                }
            }
        }
    }

    func testANewTitleWaitsForTheWordsItWouldStandOn() {
        var title = SendTitleMotion(.title("Send"))
        title.show(.title("Change to Pill"))
        var together = 0
        for _ in 0..<60 {
            title.step(1.0 / 120, motion: 1, fades: 1)
            let words = title.items.filter { $0.opacity > 0.1 }.map(\.text)
            if words.contains("Send"), words.count > 1 { together += 1 }
        }
        XCTAssertEqual(together, 0)
        XCTAssertEqual(title.items.map(\.text), ["Change to", " Pill"])
    }

    func testAPickTakenBackAtOnceNeverDropsItsWords() {
        var title = SendTitleMotion(.title("Change to Pill"))
        title.show(.title("Change to Dot"))
        title.step(1.0 / 120, motion: 1, fades: 1)
        title.show(.title("Change to Pill"))
        var least: CGFloat = 1
        for _ in 0..<60 {
            title.step(1.0 / 120, motion: 1, fades: 1)
            least = min(least, title.items.filter { $0.text != " Dot" }.map(\.opacity).min() ?? 0)
        }
        XCTAssertGreaterThan(least, 0.5)
    }

    func testWithReduceMotionTheWidthIsThereAtOnceAndTheWordsFade() throws {
        var title = SendTitleMotion(.title("Send"))
        title.show(.title("Send Start now"))
        title.step(1.0 / 120, motion: 0, fades: 1)
        XCTAssertEqual(title.width, SendTitleMotion(.title("Send Start now")).width)
        XCTAssertLessThan(try XCTUnwrap(title.items.last).opacity, 0.5)
        for _ in 0..<120 { title.step(1.0 / 120, motion: 0, fades: 1) }
        XCTAssertTrue(title.isAtRest)
    }

    func testWithReduceMotionTheButtonIsNeverEmptyAndNeverHoldsTwoTitles() {
        var title = SendTitleMotion(.title("Change to Dot"))
        let before = title.width
        title.show(.title("Send"))
        for _ in 0..<120 {
            title.step(1.0 / 120, motion: 0, fades: 1)
            let shown = title.items.filter { $0.opacity > 0 }
            let words = shown.map(\.text).joined()
            XCTAssertTrue(["Change to Dot", "Send"].contains(words), words)
            XCTAssertEqual(title.width, words == "Send" ? SendTitleMotion(.title("Send")).width : before)
            XCTAssertGreaterThan(shown.map(\.opacity).min() ?? 0, 0.2)
        }
        XCTAssertTrue(title.isAtRest)
    }
}
