import XCTest

final class DecisionSendButtonTests: XCTestCase {
    private func letters(_ drawn: SendTitleMotion.Drawn) -> ClosedRange<CGFloat>? {
        let from = max(0, drawn.fade?.0 ?? 0), to = min(drawn.item.width, drawn.fade?.3 ?? drawn.item.width)
        return drawn.opacity > 0.004 && from < to ? drawn.x + from ... drawn.x + to : nil
    }

    func testNoLetterLeavesTheButtonHoweverFastTheTitleChanges() {
        let faces: [SendTitleMotion.Face] = [.title("Send"), .title("Send Start now"), .title("Send again"), .title("Change to Folded corner"), .title("Change to Dot"),
                                             .title("Not sent"), .sending, .title("Delete all 14"), .title("Send 3 choices")]
        for framesPerTitle in [1, 4, 9, 17, 60] {
            for first in faces {
                for second in faces where second != first {
                    var title = SendTitleMotion(first)
                    for face in [second, first, second] {
                        title.show(face)
                        for _ in 0..<framesPerTitle {
                            title.step(1.0 / 120, motion: 1, fades: 1)
                            for drawn in title.drawn {
                                if drawn.item.role == .lead { XCTAssertEqual(drawn.x, SendTitleMotion.padding, "the first words stay in their place") }
                                guard let letters = letters(drawn) else { continue }
                                XCTAssertGreaterThanOrEqual(letters.lowerBound, 0, "\(first) to \(second): \(drawn.item.text)")
                                XCTAssertLessThanOrEqual(letters.upperBound, title.width, "\(first) to \(second): \(drawn.item.text)")
                            }
                        }
                    }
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
            let words = title.drawn.filter { $0.opacity > 0.1 }.map(\.item.text)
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
            least = min(least, title.drawn.filter { $0.item.text != " Dot" }.map(\.opacity).min() ?? 0)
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
            let shown = title.drawn.filter { $0.opacity > 0 }
            let words = shown.map(\.item.text).joined()
            XCTAssertTrue(["Change to Dot", "Send"].contains(words), words)
            XCTAssertEqual(title.width, words == "Send" ? SendTitleMotion(.title("Send")).width : before)
            XCTAssertGreaterThan(shown.map(\.opacity).min() ?? 0, 0.2)
        }
        XCTAssertTrue(title.isAtRest)
    }
}
