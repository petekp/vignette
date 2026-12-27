import XCTest

final class SpokenTurnsTests: XCTestCase {
    private let a = UUID(), b = UUID()

    private func words(_ spoken: [(String, TimeInterval)]) -> [SpokenWord] {
        spoken.map { SpokenWord(text: $0.0, start: $0.1, duration: 0.2) }
    }

    func testEachWordGoesToThePinThatHadTheFieldAsItBegan() {
        var turns = SpokenTurns()
        turns.turn(to: a, at: 0.5)
        turns.turn(to: b, at: 2)
        let said = words([("Make", 0), ("this", 0.6), ("wider", 1.9), ("and", 2), ("this", 2.4), ("blue", 2.8)])
        XCTAssertEqual(turns.texts(of: said), [a: "Make this wider", b: "and this blue"])
    }

    func testWordsSaidWithTheFieldClosedOrOnAPinWithWordsGoToNoPin() {
        var turns = SpokenTurns()
        turns.turn(to: a, at: 0)
        turns.turn(to: nil, at: 1)
        turns.turn(to: b, at: 2)
        XCTAssertEqual(turns.texts(of: words([("wider", 0.2), ("hm", 1.2), ("blue", 2.2)])), [a: "wider", b: "blue"])
    }

    func testAPinTheFieldCameBackToTakesTheWordsOfBothTurns() {
        var turns = SpokenTurns()
        turns.turn(to: a, at: 0)
        turns.turn(to: b, at: 1)
        turns.turn(to: a, at: 2)
        XCTAssertEqual(turns.texts(of: words([("wider", 0.2), ("blue", 1.2), ("please", 2.2)])), [a: "wider please", b: "blue"])
        XCTAssertFalse(turns.isEmpty)
        XCTAssertTrue(SpokenTurns().isEmpty)
    }

    func testWordsWithoutTimesGoToTheFirstPinTheFieldWentToWhileListening() {
        let said = [SpokenWord(text: "this", start: 0, duration: 0), SpokenWord(text: "blue", start: 0, duration: 0)]
        var turns = SpokenTurns()
        turns.turn(to: a, at: 0, carriedOver: true)
        XCTAssertEqual(turns.texts(of: said), [a: "this blue"])
        turns.turn(to: b, at: 1)
        XCTAssertEqual(turns.texts(of: said), [a: "", b: "this blue"])
        XCTAssertEqual(turns.texts(of: words([("this", 0.2), ("blue", 1.2)])), [a: "this", b: "blue"])
    }

    func testAPinTakesNothingSaidBeforeItsWordsWereDeleted() {
        var turns = SpokenTurns()
        turns.turn(to: a, at: 0)
        turns.turn(to: b, at: 1)
        turns.forget(a)
        turns.turn(to: a, at: 2)
        XCTAssertEqual(turns.texts(of: words([("wrong", 0.2), ("blue", 1.2), ("wider", 2.2)])), [a: "wider", b: "blue"])
    }
}
