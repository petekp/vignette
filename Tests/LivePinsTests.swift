import XCTest

final class LivePinsTests: XCTestCase {
    private let a = UUID(), b = UUID(), c = UUID()

    private func placed(_ words: [(Mark.ID, String)]) -> LivePins {
        var pins = LivePins()
        for (id, text) in words {
            pins.place(id)
            pins.write(text, on: id)
        }
        return pins
    }

    func testEachPinTakesTheNextNumberAndTheField() {
        var pins = LivePins()
        pins.place(a)
        pins.write("wider", on: a)
        pins.place(b)
        XCTAssertEqual(pins.unsent.map(\.number), [1, 2])
        XCTAssertEqual(pins.open, b)
        XCTAssertEqual(pins.entry(a)?.words, "wider")
    }

    func testAPinThatGoesUnsentGivesItsNumberBack() {
        var pins = placed([(a, "a draft"), (b, "")])
        XCTAssertEqual(pins.closeField()?.id, b)
        XCTAssertEqual(pins.nextNumber(), 2)
        pins.place(c)
        XCTAssertEqual(pins.unsent.map(\.number), [1, 2])
        _ = pins.pressReturn()
        XCTAssertEqual(pins.nextNumber(), 2)
    }

    func testASentPinsNumberIsUsedAgainOnlyOnceNoPinIsLeft() {
        var pins = placed([(a, "one"), (b, "two")])
        _ = pins.pressReturn()
        _ = pins.left([b])
        XCTAssertEqual(pins.nextNumber(), 3, "an answer may name pin 2 while pin 1 is on the screen")
        _ = pins.left([a])
        XCTAssertEqual(pins.nextNumber(), 1)
        pins.place(c)
        XCTAssertEqual(pins.nextNumber(), 2)
    }

    func testPinsOutOfSightUseNoNumberAndTakeAnotherWhenTheyComeBackBesideOthers() {
        var pins = placed([(a, "first"), (b, "second")])
        XCTAssertEqual(pins.nextNumber(waiting: [a, b]), 1)
        XCTAssertEqual(pins.nextNumber(waiting: [b]), 2)
        pins.place(c, waiting: [a, b])
        XCTAssertEqual(pins.entry(c)?.number, 1)
        XCTAssertEqual(pins.comeBack([a, b], waiting: []).map(\.id), [a, b])
        XCTAssertEqual(pins.unsent.map(\.id), [c, a, b])
        XCTAssertEqual(pins.unsent.map(\.number), [1, 2, 3])
        XCTAssertEqual(pins.entry(a)?.words, "first")
        XCTAssertEqual(pins.comeBack([b], waiting: []), [], "a number nobody else has stays")
    }

    func testAPinBackInSightLeavesASentPinAndAnyAnAnswerMayNameTheirNumbers() {
        var pins = placed([(a, "a draft")])
        for id in [b, c] {
            pins.place(id, waiting: [a])
            pins.write("asked", on: id)
        }
        XCTAssertEqual(pins.pressReturn(waiting: [a]).step, .send([b, c]))
        _ = pins.left([b])
        XCTAssertEqual(pins.comeBack([a], waiting: []).map(\.number), [3])
        XCTAssertEqual(pins.sent.map(\.number), [2])
    }

    func testAPinStillOutOfSightKeepsItsNumberUntilItComesBack() {
        var pins = placed([(a, "first"), (b, "second")])
        pins.place(c, waiting: [a, b])
        XCTAssertEqual(pins.comeBack([a], waiting: [b]).map(\.number), [2])
        XCTAssertEqual(pins.comeBack([b], waiting: []).map(\.number), [3])
    }

    func testThereIsNoPinPastTheMostThereMayBe() {
        var pins = LivePins()
        for _ in 0..<Pin.maxCount { pins.place(UUID()) }
        XCTAssertNil(pins.nextNumber())
        pins.place(a)
        XCTAssertEqual(pins.unsent.count, Pin.maxCount)
        XCTAssertNil(pins.entry(a))
    }

    func testReturnVisitsThePinsWithoutWordsThenSendsThemAll() {
        var pins = placed([(a, ""), (b, ""), (c, "third")])
        XCTAssertEqual(pins.pressReturn(), LivePins.Turn(step: .open(a)))
        pins.write("first", on: a)
        XCTAssertEqual(pins.pressReturn().step, .open(b))
        pins.write("second", on: b)
        XCTAssertEqual(pins.pressReturn().step, .send([a, b, c]))
        XCTAssertNil(pins.open)
        XCTAssertTrue(pins.unsent.isEmpty)
    }

    func testReturnWithoutWordsTakesThePinAndSendsNothing() {
        var pins = placed([(a, "first"), (b, "second"), (c, "  ")])
        let turn = pins.pressReturn()
        XCTAssertEqual(turn.removed.map(\.id), [c])
        XCTAssertEqual(turn.step, .open(b))
        var lone = placed([(a, "")])
        XCTAssertEqual(lone.pressReturn().step, .close)
        XCTAssertTrue(lone.unsent.isEmpty)
    }

    func testCommandReturnSendsThePinsWithWordsAndTheOthersGo() {
        var pins = placed([(a, "first"), (b, ""), (c, "third")])
        let turn = pins.pressCommandReturn()
        XCTAssertEqual(turn.removed.map(\.id), [b])
        XCTAssertEqual(turn.step, .send([a, c]))
        var empty = placed([(a, ""), (b, "")])
        XCTAssertEqual(empty.pressCommandReturn().step, .open(a))
    }

    func testReturnReachesThePinsItSendsTakesAwayOrGoesOnToForWords() {
        let visits = placed([(a, ""), (b, "second")])
        XCTAssertEqual(visits.reached(byReturn: false), [a])
        XCTAssertEqual(visits.reached(byReturn: true), [a, b])
        XCTAssertEqual(visits.reached(byReturn: false, waiting: [a]), [b])
        XCTAssertEqual(placed([(a, ""), (b, "")]).reached(byReturn: false), [b])
        XCTAssertEqual(placed([(a, "first"), (b, "second")]).reached(byReturn: false), [a, b])
    }

    func testPinsOutOfSightAreNeitherVisitedNorSent() {
        var pins = placed([(a, ""), (b, "second")])
        XCTAssertEqual(pins.button(waiting: [a]), .plain)
        XCTAssertTrue(pins.isAllSaid(waiting: [a]))
        XCTAssertEqual(pins.pressReturn(waiting: [a]).step, .send([b]))
        XCTAssertEqual(pins.unsent.map(\.id), [a])
    }

    func testTheButtonSaysWhatReturnDoes() {
        XCTAssertEqual(placed([(a, "one")]).button(), .plain)
        XCTAssertEqual(placed([(a, ""), (b, "two")]).button(), .next)
        XCTAssertEqual(placed([(a, "one"), (b, "two")]).button(), .send(2))
        XCTAssertEqual(placed([(a, "one"), (b, "")]).button(), .plain)
    }

    func testOnlyPinsWhoseWordsWereAllSaidGoAsThePersonStopsTalking() {
        var pins = placed([(a, "one"), (b, "two")])
        XCTAssertTrue(pins.isAllSaid())
        pins.type("two, wider", on: b)
        XCTAssertFalse(pins.isAllSaid())
        XCTAssertFalse(LivePins().isAllSaid())
    }

    func testSaidPinsGoOnlyWhenSomethingJustSaidWentToOne() {
        var pins = placed([(a, "old")])
        XCTAssertFalse(pins.goAsTalkingStops(heard: [:]))
        XCTAssertFalse(pins.goAsTalkingStops(heard: [a: ""]))
        XCTAssertFalse(pins.goAsTalkingStops(heard: [b: "new"]))
        XCTAssertTrue(pins.goAsTalkingStops(heard: [a: "old"]))
        pins.type("old, wider", on: a)
        XCTAssertFalse(pins.goAsTalkingStops(heard: [a: "old"]))
    }

    func testOnlyAPinWhoseTypedWordsWereAllDeletedTakesSpeechAgain() {
        var pins = placed([(a, ""), (b, "")])
        pins.type("@inbox", on: a)
        XCTAssertFalse(pins.takeSpeech(on: a))
        XCTAssertEqual(pins.entry(a)?.typed, true)
        pins.type(" ", on: a)
        XCTAssertTrue(pins.takeSpeech(on: a))
        XCTAssertEqual(pins.entry(a)?.typed, false)
        XCTAssertFalse(pins.takeSpeech(on: b))
    }

    func testAPinGivenBackWithNoFieldOnItIsNotSentWithTheSaidOnes() {
        var pins = placed([(a, "one")])
        _ = pins.pressReturn()
        pins.place(b)
        pins.write("two", on: b)
        pins.giveBack([a], openingField: false)
        XCTAssertTrue(pins.isAllSaid(waiting: pins.givenBack))
        XCTAssertEqual(pins.pressCommandReturn(waiting: pins.givenBack).step, .send([b]))
        XCTAssertEqual(pins.entry(a)?.words, "one")
    }

    func testWordsHeardOnAPinGivenBackSendNoOther() {
        var pins = placed([(a, "one")])
        _ = pins.pressReturn()
        pins.place(b)
        pins.write("two", on: b)
        pins.giveBack([a], openingField: false)
        XCTAssertFalse(pins.goAsTalkingStops(heard: [a: "one"], waiting: pins.givenBack))
        XCTAssertTrue(pins.goAsTalkingStops(heard: [a: "one", b: "two"], waiting: pins.givenBack))
    }

    func testPinsSentTogetherAreQuotedAfterTheirNumbers() {
        XCTAssertEqual(placed([(a, " one ")]).quote([a]), "one")
        XCTAssertEqual(placed([(a, "one"), (b, "two")]).quote([a, b]), "1. one\n2. two")
    }

    func testClosingTheFieldTakesOnlyAPinWithoutWords() {
        var pins = placed([(a, "first"), (b, "")])
        XCTAssertEqual(pins.closeField()?.id, b)
        pins.open(a)
        XCTAssertNil(pins.closeField())
        XCTAssertEqual(pins.unsent.map(\.id), [a])
        XCTAssertNil(pins.open)
    }

    func testEscWithTheFieldClosedTakesOnlyPinsInSightWithoutWords() {
        var pins = placed([(a, "first"), (b, " "), (c, "")])
        pins.open(nil)
        XCTAssertEqual(pins.discardTakenByEsc(waiting: [c]).map(\.id), [b])
        XCTAssertEqual(pins.unsent.map(\.id), [a, c])
        XCTAssertEqual(pins.discardTakenByEsc().map(\.id), [c])
        XCTAssertEqual(pins.discardTakenByEsc(), [])
        XCTAssertEqual(pins.entry(a)?.words, "first")
    }

    func testTheFieldGoesToTheNewestPinLeftWhenItsPinLeaves() {
        var pins = placed([(a, "first"), (b, "second"), (c, "")])
        XCTAssertEqual(pins.left([c]).step, .open(b))
        XCTAssertNil(pins.left([a]).step, "the field's pin stayed")
        XCTAssertEqual(pins.left([b]).step, .close)
    }

    func testAPinWithWordsAndTheFieldsPinStayWhenTheirWindowCloses() {
        var pins = placed([(a, "first"), (b, ""), (c, "")])
        XCTAssertEqual(pins.staying(of: [a, b, c], asking: []), [a, c])
        XCTAssertEqual(pins.staying(of: [b], asking: []), [])
        XCTAssertEqual(pins.staying(of: [b], asking: [], owed: [b]), [b])
        pins.write("third", on: c)
        pins.open(b)
        XCTAssertEqual(pins.staying(of: [a, b, c], asking: []), [a, b, c])
        _ = pins.pressCommandReturn()
        XCTAssertEqual(pins.staying(of: [a, b, c], asking: [a]), [a], "only a pin whose ask is under way can come back unsent")
    }

    func testAPinKeptPastItsWindowForgetsTheAnswerMarkItTook() {
        let taken = LivePins.Taken(mark: Mark(geometry: .ellipse(CGRect(x: 0, y: 0, width: 40, height: 20))), window: 42)
        var pins = LivePins()
        pins.place(a, taking: taken)
        pins.write("first", on: a)
        XCTAssertEqual(pins.forgetTaken(by: [b]), [])
        XCTAssertEqual(pins.forgetTaken(by: [a]), [taken.mark.id])
        XCTAssertNil(pins.entry(a)?.taken)
    }

    func testAStoppedAskGivesItsPinsBackWithTheirWordsAndWhatTheyTook() {
        let taken = LivePins.Taken(mark: Mark(geometry: .ellipse(CGRect(x: 0, y: 0, width: 40, height: 20))), window: 42)
        var pins = LivePins()
        pins.place(a, taking: taken)
        pins.write("first", on: a)
        _ = pins.pressReturn()
        pins.place(b)
        var failed = pins
        failed.giveBack([a], openingField: false)
        XCTAssertEqual(failed.unsent.map(\.id), [a, b])
        XCTAssertEqual(failed.open, b, "a failed ask leaves the field where it is")
        pins.giveBack([a], openingField: true)
        XCTAssertEqual(pins.unsent.map(\.id), [a, b])
        XCTAssertEqual(pins.entry(pins.open)?.words, "first")
        pins.type("", on: a)
        XCTAssertEqual(pins.discardTakenByEsc().first?.taken, taken)
        XCTAssertEqual(pins.nextNumber(), 1)
    }

    func testAPinAFailedAskGaveBackIsMarkedSoUntilTheFieldOpensOnIt() {
        var pins = LivePins()
        for id in [a, b] {
            pins.place(id)
            pins.write("words", on: id)
        }
        _ = pins.pressReturn()
        var stopped = pins
        pins.giveBack([a, b], openingField: false)
        XCTAssertEqual(pins.givenBack, [a, b])
        pins.open(a)
        XCTAssertEqual(pins.givenBack, [b])
        stopped.giveBack([a], openingField: false)
        stopped.giveBack([a, b], openingField: true)
        XCTAssertEqual(stopped.givenBack, [a], "stopping one ask leaves what another gave back")
        stopped.open(a)
        XCTAssertEqual(stopped.givenBack, [])
    }

    func testAPressIsAClickUntilItHasGoneAsFarAsADrag() {
        var press = LivePinPress(at: CGPoint(x: 100, y: 100))
        press.move(to: CGPoint(x: 103, y: 102), dragDistance: 4)
        XCTAssertNil(press.area)
        press.move(to: CGPoint(x: 60, y: 130), dragDistance: 4)
        XCTAssertEqual(press.area, .area(CGRect(x: 60, y: 100, width: 40, height: 30), tip: .bottomLeft))
        press.move(to: CGPoint(x: 101, y: 130), dragDistance: 4)
        XCTAssertEqual(press.area, .area(CGRect(x: 100, y: 100, width: 1, height: 30), tip: .bottomLeft), "a tremor keeps the corner")
        press.move(to: CGPoint(x: 100, y: 130), dragDistance: 4)
        XCTAssertEqual(press.area, .area(CGRect(x: 100, y: 100, width: 1, height: 30), tip: .bottomLeft), "a box with no width is still drawn")
        XCTAssertEqual(press.placed(smallest: 4), .point(CGPoint(x: 100, y: 100)))
    }
}
