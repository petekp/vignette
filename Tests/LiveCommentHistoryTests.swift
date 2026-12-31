import XCTest

final class LiveCommentHistoryTests: XCTestCase {
    private let a = UUID(), b = UUID()
    private var history = LiveCommentHistory()

    private func comment(_ id: Mark.ID, _ words: String, caret: Int? = nil) -> LiveCommentHistory.Comment {
        let mark = Mark(id: id, geometry: .ellipse(CGRect(x: 10, y: 10, width: 40, height: 20)))
        let entry = LivePins.Entry(id: id, number: id == a ? 1 : 2, words: words)
        return .init(pin: LiveInk.SentPin(mark: mark, window: nil, origin: .zero, entry: entry, tint: nil), caret: caret)
    }

    private func now(_ words: KeyValuePairs<Mark.ID, String>, field: Mark.ID? = nil, sent: KeyValuePairs<Mark.ID, String> = [:]) {
        history.record(unsent: words.map { comment($0.key, $0.value, caret: $0.key == field ? $0.value.count : nil) }, there: Set(words.map(\.key)),
                       asked: sent.map { comment($0.key, $0.value) }, field: field)
    }

    private func type(_ words: String..., on pin: Mark.ID) { words.forEach { now([pin: $0], field: pin) } }

    private func undo() -> [Mark.ID: String?]? {
        history.undo().map { Dictionary(uniqueKeysWithValues: $0.map { ($0.id, $0.before?.words) }) }
    }

    func testAPinAndItsFirstWordsAreOneStep() {
        type("", "m", "make it", "make it blue", on: a)
        XCTAssertFalse(history.hasStep)
        now([a: "make it blue"])
        XCTAssertEqual(history.count, 1)
        XCTAssertEqual(undo(), [a: nil])
        XCTAssertFalse(history.hasStep)
    }

    func testAPinThatNeverHadWordsLeavesNoStep() {
        type("", on: a)
        now([a: ""])
        now([:])
        type("", " ", on: a)
        now([:])
        XCTAssertFalse(history.hasStep)
    }

    func testASittingIsOneStepAndOneThatChangedNothingIsNone() {
        now([a: "blue"])
        type("blue", "blu", "bl", "bl u", "red", on: a)
        now([a: "red"])
        type("red", "red ", on: a)
        now([a: "red "])
        XCTAssertEqual(history.count, 2)
        XCTAssertEqual(undo(), [a: "blue"])
        now([a: "blue"])
        XCTAssertEqual(undo(), [a: nil])
    }

    func testAnEmptiedCommentThatGoesComesBackWithTheWordsItHadBeforeTheyWereDeleted() {
        for deleting in [["make it", "make", ""], [""]] {
            history = LiveCommentHistory()
            type("make it blue", on: a)
            deleting.forEach { type($0, on: a) }
            now([:])
            XCTAssertEqual(history.undo()?.first?.before?.caret, 12)
            now([a: "make it blue"])
            XCTAssertEqual(undo(), [a: nil])
        }
    }

    func testWordsChangedBeforeTheCommentWasEmptiedAreAStepOfTheirOwn() {
        now([a: "blue"])
        type("blue", "blue and", "blue and red", "", on: a)
        now([:])
        XCTAssertEqual(undo(), [a: "blue and red"])
        now([a: "blue and red"])
        XCTAssertEqual(undo(), [a: "blue"])
        now([a: "blue"])
        XCTAssertEqual(undo(), [a: nil])
    }

    func testAnEmptiedCommentThatStaysAndThenGoesComesBackInOneStep() {
        now([a: "blue"])
        type("blue", "", on: a)
        now([a: ""])
        type("", on: a)
        now([:])
        XCTAssertEqual(undo(), [a: "blue"])
        now([a: "blue"])
        XCTAssertEqual(undo(), [a: nil])
    }

    func testWordsRecognisedAfterTheFieldLeftJoinTheirStep() {
        type("", on: a)
        now([a: "", b: ""], field: b)
        now([a: "make", b: ""], field: b)
        now([a: "make this", b: ""], field: b)
        now([a: "make this wider"])
        XCTAssertEqual(history.count, 1)
        now([:])
        XCTAssertEqual(undo(), [a: "make this wider"])
    }

    func testACommentThatGoesWhileItIsBeingWrittenComesBackWithItsWords() {
        type("", "make it blue", on: a)
        now([:])
        XCTAssertEqual(undo(), [a: "make it blue"])
        now([a: "make it blue"])
        XCTAssertEqual(undo(), [a: nil])
    }

    func testCommentsThatGoTogetherAreOneStep() {
        now([a: "blue"])
        now([a: "blue", b: "red"])
        now([:])
        XCTAssertEqual(undo(), [a: "blue", b: "red"])
        now([a: "blue", b: "red"])
        XCTAssertEqual(history.count, 2)
    }

    func testASentCommentsStepsWaitUntilItIsUnsentAgain() {
        now([a: "blue"])
        type("blue", "blue and", on: a)
        now([b: "red"], sent: [a: "blue and"])
        XCTAssertEqual(undo(), [b: nil])
        now([:], sent: [a: "blue and"])
        XCTAssertFalse(history.hasStep)
        now([:])
        XCTAssertFalse(history.hasStep)
        now([a: "blue and"], field: a)
        now([a: "blue and"])
        XCTAssertEqual(history.count, 2)
        XCTAssertEqual(undo(), [a: "blue"])
    }

    func testCommentsWhoseStepsWentWithTheOldestStaySent() {
        let sent = (0..<LiveCommentHistory.mostSteps + 20).map { _ in UUID() }
        for id in sent {
            type("blue", on: id)
            now([id: "blue"])
            now([:], sent: [id: "blue"])
            now([:])
        }
        now([a: "red"])
        for _ in 0..<3 { now([a: "red"]) }
        XCTAssertEqual(history.count, 1)
        XCTAssertEqual(undo(), [a: nil])
        XCTAssertFalse(history.hasStep)
    }

    func testTheOldestStepsGoPastTheMostThereMayBe() {
        for number in 0...LiveCommentHistory.mostSteps {
            type("\(number)", on: a)
            now([a: "\(number)"])
        }
        XCTAssertEqual(history.count, LiveCommentHistory.mostSteps)
    }
}
