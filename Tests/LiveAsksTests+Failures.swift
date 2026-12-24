import XCTest

extension LiveAsksTests {
    func testAFailureSaysWhyInTheConversationAndKeepsIt() {
        var a = A()
        let mark = ink()
        let conversation = text("", agent: true)
        let id = begin(&a, on: [mark])
        _ = reduce(&a, .conversed(conversation, for: id))
        _ = reduce(&a, .arrived(.packetCame, for: id))
        XCTAssertEqual(reduce(&a, .arrived(.failed(reason: "Claude stopped.", shown: [mark.id, conversation.id]), for: id)),
                       [.removeAnswer(id, []), .notice(reply: conversation.id, reason: "Claude stopped."), .returnPins])
        XCTAssertEqual(a.ask(id)?.phase, .failed)
        XCTAssertEqual(a.noteInk, [mark.id], "the pin is unsent again")
        XCTAssertEqual(a.newInk(among: [mark]).map(\.id), [mark.id])
        XCTAssertEqual(a.answerMarks, [conversation.id], "it stays as the answer, saying why")
        XCTAssertTrue(a.isSettledAnswer(conversation.id), "which Esc can close")
        XCTAssertEqual(a.pulsing, [], "with its light off")
        XCTAssertEqual(reduce(&a, .dismissed(id)), [.ended(id), .finish([conversation.id], .dismissed)], "the × leaves the pin")
    }

    func testAnAskWhosePictureFailsLetsTheAsksBehindItGo() {
        var a = A()
        let first = ink(), second = ink(50)
        let one = begin(&a, on: [first])
        let two = begin(&a, on: [first, second])
        XCTAssertEqual(reduce(&a, .arrived(.packetCame, for: two)), [], "the first is still looking")
        XCTAssertEqual(reduce(&a, .arrived(.failed(reason: "Vignette couldn't see the screen.", shown: [first.id, second.id]), for: one)),
                       [.removeAnswer(one, []), .say(one, "Vignette couldn't see the screen."), .returnPins, .send(two)])
    }

    func testAFailureIsTakenBeforeAClearButNotAfter() {
        var a = A()
        let mark = ink()
        let id = begin(&a, on: [mark])
        _ = reduce(&a, .arrived(.packetCame, for: id))
        var stopped = a
        XCTAssertEqual(reduce(&stopped, .arrived(.failed(reason: "Claude stopped.", shown: [mark.id]), for: id)),
                       [.removeAnswer(id, []), .say(id, "Claude stopped."), .returnPins], "an ask takes a failure until it is cleared")
        _ = reduce(&a, .cleared)
        let cleared = a
        XCTAssertEqual(reduce(&a, .arrived(.failed(reason: "Claude stopped.", shown: [mark.id]), for: id)), [])
        XCTAssertEqual(a, cleared)
    }
}
