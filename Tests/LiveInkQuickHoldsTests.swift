import AVFoundation
import XCTest

@MainActor
final class LiveInkQuickHoldsTests: LiveInkListeningCase {
    private var sent: [String] { liveInk.pins.sent.map(\.words) }

    private func holdAgain() throws {
        liveInk.listening?.finish()
        liveInk.isInking = true
        try listen()
    }

    private func firstWordsCome() throws {
        let first = try XCTUnwrap(liveInk.listenings.first)
        first.finish()
        standIns.first?.end()
        runTheMainQueue(within: 5) { first.isDone }
        XCTAssertTrue(first.isDone)
    }

    func testEachOfThreeQuickHoldsKeepsItsOwnWords() throws {
        let c = UUID()
        let note = openNote(on: a)
        try listen()
        try say("wider", heard: false)
        try holdAgain()
        try moveField(to: b, at: 0, in: note)
        try say("blue", heard: false)
        try holdAgain()
        try moveField(to: c, at: 0, in: note)
        try say("gone", heard: false)
        try firstWordsCome()
        XCTAssertEqual(liveInk.pins.unsent.map(\.words), ["wider", "", ""])
        XCTAssertEqual(note.content.field.stringValue, "")
        XCTAssertTrue(isListening)
        endListening()
        XCTAssertEqual(liveInk.pins.unsent.map(\.words), ["wider", "blue", "gone"])
        XCTAssertEqual(note.content.field.stringValue, "gone")
        XCTAssertTrue(liveInk.listenings.isEmpty)
    }

    func testOnlyOneRecognitionRunsAtATime() throws {
        let note = openNote(on: a)
        try listen()
        let first = try XCTUnwrap(transcriber)
        first.said = [SpokenWord(text: "wider", start: 0, duration: 0.2)]
        first.finalWordsAreLate = true
        try holdAgain()
        try moveField(to: b, at: 0, in: note)
        try say("blue", heard: false)
        let second = try XCTUnwrap(transcriber)
        liveInk.listening?.finish()
        standIns.forEach { $0.end() }
        runTheMainQueueBlocksDue(within: 0.2)
        XCTAssertFalse(second.recognizing)
        first.finalWordsAreLate = false
        endListening()
        XCTAssertTrue(second.recognizing)
        XCTAssertEqual(liveInk.pins.unsent.map(\.words), ["wider", "blue"])
    }

    func testASecondHoldOnTheSameCommentAddsToIt() throws {
        for heard in [true, false] {
            let note = openNote(on: a)
            try listen()
            try say("make", heard: heard)
            try holdAgain()
            try say("this", heard: false)
            endListening()
            XCTAssertEqual(liveInk.pins.entry(a)?.words, "make this")
            XCTAssertEqual(note.content.field.stringValue, "make this")
        }
    }

    func testWordsHeardBeforeAnyPinGoToThePinTheNextHoldPlaces() throws {
        for heard in [true, false] {
            let note = openNote(on: nil)
            try listen()
            try say("make", heard: heard)
            try holdAgain()
            try say("this", heard: false)
            try moveField(to: a, at: 1, in: note)
            endListening()
            XCTAssertEqual(liveInk.pins.entry(a)?.words, "make this")
        }
    }

    func testWordsThatComeLateLeaveAFirstPinTypedOnOrGoneAlone() throws {
        let cases: [(name: String, act: (LiveNotePopover) throws -> Void, words: String?)] = [
            ("typed", { try self.type("x", in: $0) }, "x"),
            ("typed and emptied", { try self.type("x\u{7F}", in: $0) }, ""),
            ("gone", { _ in _ = self.liveInk.pins.left([self.a]) }, nil),
        ]
        for (name, act, words) in cases {
            let note = openNote(on: a)
            try listen()
            try say("wider", heard: false)
            liveInk.listening?.finish()
            try act(note)
            try holdAgain()
            try moveField(to: b, at: 0, in: note)
            try say("blue", heard: false)
            endListening()
            XCTAssertEqual(liveInk.pins.entry(a)?.words, words, name)
            XCTAssertEqual(liveInk.pins.entry(b)?.words, "blue", name)
        }
    }

    func testTheFieldShowsNoWaveformForAnotherPinsWords() throws {
        let note = openNote(on: a)
        try listen()
        try say("wider", heard: false)
        liveInk.listening?.finish()
        try moveField(to: b, at: 1, in: note)
        XCTAssertNil(note.voice)
        try firstWordsCome()
        XCTAssertEqual(note.content.field.stringValue, "")
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "wider")
    }

    func testClosingTheFieldOfTheSecondHoldKeepsTheFirstOnesWords() throws {
        for inking in [true, false] {
            let note = openNote(on: a)
            try listen()
            try say("wider", heard: false)
            try holdAgain()
            try moveField(to: b, at: 0, in: note)
            liveInk.isInking = inking
            liveInk.closeField()
            XCTAssertEqual(isListening, inking)
            endListening()
            XCTAssertEqual(liveInk.pins.unsent.map(\.words), ["wider"])
            XCTAssertEqual(sent, [])
        }
    }

    func testAPinWhoseWindowClosedStaysOnlyIfItsLastWordsCome() throws {
        for words in ["wider", ""] {
            let note = openNote(on: a)
            try listen()
            if !words.isEmpty { try say(words, heard: false) }
            try moveField(to: b, at: 1, in: note)
            try say("blue", at: 1.2, heard: false)
            liveInk.windowClosed(on: [Mark(id: a, geometry: .ellipse(CGRect(x: 10, y: 10, width: 40, height: 20)))])
            XCTAssertNotNil(liveInk.pins.entry(a))
            endListening()
            XCTAssertEqual(liveInk.pins.unsent.map(\.words), [words, "blue"].filter { !$0.isEmpty })
        }
    }

    func testReturnAndLettingGoSendBothHoldsWords() throws {
        for press in [{ self.liveInk.pressReturn(command: false) }, { self.liveInk.pressReturn(command: true) }, {}] {
            let note = openNote(on: a)
            try listen()
            try say("wider", heard: false)
            try holdAgain()
            try moveField(to: b, at: 0, in: note)
            putInSight([a, b])
            try say("blue", heard: false)
            liveInk.isInking = false
            press()
            try firstWordsCome()
            XCTAssertEqual(sent, [])
            endListening()
            XCTAssertEqual(sent, ["wider", "blue"])
        }
    }

    func testSpeechTurnedOffForTheSecondHoldKeepsTheFirstOnesWords() throws {
        let problem = TranscriberFailure(reason: "Not allowed", detail: "")
        let answers: [Result<Transcriber, TranscriberFailure>?] = [nil, .failure(problem)]
        for answer in answers {
            let note = openNote(on: a)
            try listen()
            try say("wider", heard: false)
            liveInk.listening?.finish()
            liveInk.transcriberForHold = { answer }
            liveInk.listen()
            XCTAssertFalse(isListening)
            try moveField(to: b, at: 1, in: note)
            endListening()
            XCTAssertEqual(liveInk.pins.unsent.map(\.words), ["wider", ""])
        }
    }

    func testSoundKeptForItsTurnIsPassedOnInOrderAndBounded() throws {
        let transcriber = try standIn()
        let sound = KeptSound()
        func hear(_ frames: AVAudioFrameCount) throws {
            let buffer = try XCTUnwrap(AVAudioPCMBuffer(pcmFormat: transcriber.format, frameCapacity: frames))
            buffer.frameLength = frames
            sound.append(buffer)
        }
        try hear(1)
        try hear(2)
        try hear(AVAudioFrameCount(KeptSound.mostBytes))
        XCTAssertEqual(transcriber.framesHeard, [])
        sound.pass(to: transcriber)
        try hear(3)
        XCTAssertEqual(transcriber.framesHeard, [1, 2, 3])
    }

    func testStoppingTheAskThatWentAsTheTalkingEndedGivesTheCommentBackWithItsWords() throws {
        _ = openNote(on: a)
        putInSight([a])
        try listen()
        try say("wider")
        liveInk.isInking = false
        endListening()
        XCTAssertEqual(sent, ["wider"])
        _ = liveInk.asks.reduce(.drew(a))
        guard case .began(let ask, _, _, _) = liveInk.asks.begin(among: liveInk.shownMarks, following: nil) else { return XCTFail("no ask began") }
        liveInk.cancelAsk(ask)
        XCTAssertEqual(sent, [])
        XCTAssertEqual(liveInk.pins.unsent.map(\.words), ["wider"])
    }
}
