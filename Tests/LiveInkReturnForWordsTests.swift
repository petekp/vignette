import XCTest

@MainActor
final class LiveInkReturnForWordsTests: LiveInkListeningCase {
    private func openNoteWithWordsOnTheirWay(others: [Mark.ID] = []) throws -> LiveNotePopover {
        let note = openNote(on: a)
        liveInk.isInking = false
        others.forEach { liveInk.pins.place($0) }
        liveInk.pins.open(a)
        putInSight([a] + others)
        try listen()
        try say("wider", heard: false)
        return note
    }

    private var sent: [String] { liveInk.pins.sent.map(\.words) }

    func testReturnSendsWordsStillOnTheirWay() throws {
        for command in [false, true] {
            _ = try openNoteWithWordsOnTheirWay()
            liveInk.listening?.finish()
            liveInk.pressReturn(command: command)
            liveInk.pressReturn(command: command)
            XCTAssertEqual(sent, [])
            XCTAssertNotNil(liveInk.pins.entry(a))
            endListening()
            XCTAssertEqual(sent, ["wider"])
        }
    }

    func testReturnWhileThePersonSpeaksWaitsForEveryPin() throws {
        for command in [false, true] {
            let note = try openNoteWithWordsOnTheirWay()
            try moveField(to: b, at: 1, in: note)
            putInSight([a, b])
            try say("blue", at: 1.2, heard: false)
            liveInk.pressReturn(command: command)
            XCTAssertFalse(isListening)
            endListening()
            XCTAssertEqual(sent, ["wider", "blue"])
        }
    }

    func testCommandReturnAfterAReturnTakesItsPlace() throws {
        _ = try openNoteWithWordsOnTheirWay(others: [b])
        liveInk.pressReturn(command: false)
        liveInk.pressReturn(command: true)
        endListening()
        XCTAssertEqual(sent, ["wider"])
        XCTAssertNil(liveInk.pins.entry(b))
    }

    func testReturnDoesNotWaitForWordsThePersonTyped() throws {
        let note = try openNoteWithWordsOnTheirWay()
        try type("blue", in: note)
        XCTAssertTrue(liveInk.isListening)
        liveInk.pressReturn(command: false)
        XCTAssertEqual(sent, ["blue"])
    }

    func testAReturnThatWaitsIsTakenBack() throws {
        let cases: [(name: String, act: (LiveNotePopover) throws -> Void)] = [
            ("typing", { try self.type("x", in: $0) }),
            ("the field closing", { _ in self.liveInk.closeField() }),
            ("the next pin", { try self.moveField(to: self.b, at: 1, in: $0) }),
        ]
        for (name, act) in cases {
            let note = try openNoteWithWordsOnTheirWay()
            liveInk.isInking = true
            liveInk.pressReturn(command: true)
            try act(note)
            standIns.forEach { $0.end() }
            runTheMainQueue(within: 5) { !self.liveInk.isListening }
            XCTAssertEqual(sent, [], name)
        }
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "wider")
    }

    func testAReturnTakenBackWithEscLeavesTheWordsUnsentInTheField() throws {
        let note = try openNoteWithWordsOnTheirWay()
        liveInk.pressReturn(command: false)
        XCTAssertTrue(liveInk.escapeSnapshot.returnWaits)
        liveInk.takeBackReturn()
        XCTAssertFalse(liveInk.escapeSnapshot.returnWaits)
        endListening()
        XCTAssertEqual(sent, [])
        XCTAssertEqual(note.content.field.stringValue, "wider")
        liveInk.pressReturn(command: false)
        XCTAssertEqual(sent, ["wider"])
    }

    private func holdAgainWhileReturnWaits() throws -> LiveNotePopover {
        let note = try openNoteWithWordsOnTheirWay()
        liveInk.pressReturn(command: false)
        liveInk.isInking = true
        try listen()
        try say("next", heard: false)
        liveInk.pressReturn(command: false)
        XCTAssertTrue(isListening)
        return note
    }

    func testAHoldBegunWhileReturnWaitsIsHeardForTheNextPin() throws {
        let note = try holdAgainWhileReturnWaits()
        standIns.first?.end()
        runTheMainQueue(within: 5) { !self.sent.isEmpty }
        XCTAssertEqual(sent, ["wider"])
        XCTAssertTrue(isListening)
        try moveField(to: b, at: 1, in: note)
        endListening()
        XCTAssertEqual(liveInk.pins.entry(b)?.words, "next")
    }

    func testAHoldBegunWhileReturnWaitsGoesOnInTheFieldAfterEsc() throws {
        _ = try holdAgainWhileReturnWaits()
        liveInk.takeBackReturn()
        endListening()
        XCTAssertEqual(sent, [])
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "wider next")
    }

    func testAReturnWhosePinsLeftSightKeepsTheWordsInTheField() throws {
        let note = try openNoteWithWordsOnTheirWay()
        liveInk.pressReturn(command: false)
        liveInk.windows.windows = [:]
        endListening()
        XCTAssertEqual(sent, [])
        XCTAssertEqual(liveInk.pins.open, a)
        XCTAssertEqual(note.content.field.stringValue, "wider")
    }

    func testReturnInTheCommentByThePointerWaitsForItsWords() throws {
        let note = openNote(on: nil)
        var asked: [String] = []
        note.onAsk = { words, _, _ in asked.append(words) }
        try listen()
        try say("make this", heard: false)
        liveInk.pressReturn(command: false)
        XCTAssertEqual(asked, [])
        endListening()
        XCTAssertEqual(asked, ["make this"])
    }
}
