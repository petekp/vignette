import AVFoundation
import XCTest

@MainActor
final class LiveInkListeningTests: LiveInkListeningCase {
    func testEveryPickThatLeavesACommentEmptyListensAgain() throws {
        let press: (LiveNotePopover) throws -> Void = { note in
            let list = note.search.list.globalFrame
            XCTAssertTrue(note.pressList(at: CGPoint(x: list.midX, y: list.maxY - 16)))
        }
        let picks: [(sessions: [AgentDestination]?, pick: (LiveNotePopover) throws -> Void)] = [
            ([inbox], { try self.type("@inb\r", in: $0) }),
            ([inbox], { try self.type("@inb\t", in: $0) }),
            ([inbox], { try self.type("@inb", in: $0); try press($0) }),
            (nil, { try self.type("@inbox\r", in: $0); self.list([self.inbox], in: $0) }),
        ]
        for (sessions, pick) in picks {
            for pin in [a, nil] {
                let note = openNote(on: pin, sessions: sessions)
                try listen()
                try pick(note)
                XCTAssertFalse(isListening)
                runTheMainQueue()
                XCTAssertTrue(isListening)
                XCTAssertNotNil(note.voice)
                try say("wider")
                endListening()
                XCTAssertEqual(note.content.field.stringValue, "wider")
                XCTAssertEqual(note.target.session?.id, "i")
                if pin != nil { XCTAssertEqual(liveInk.pins.entry(a)?.words, "wider") }
            }
        }
    }

    func testAPickOfTheTargetAsItIsListensAgain() throws {
        let note = openNote(on: a, sessions: [inbox])
        try listen()
        try type("@\r", in: note)
        runTheMainQueue()
        XCTAssertEqual(note.content.field.stringValue, "")
        XCTAssertTrue(isListening)
    }

    func testAPickListensAgainOnlyForAnEmptyCommentWithTheKeysHeld() throws {
        let cases: [(name: String, act: (LiveNotePopover) throws -> Void)] = [
            ("other words", { try self.type("fix @inb\r", in: $0) }),
            ("a letter behind the Return", { try self.type("@inb\rx", in: $0) }),
            ("a letter behind the Return, deleted", { try self.type("@inb\rx\u{7F}", in: $0) }),
            ("a composed letter", { try self.type("@inb\r", in: $0); try self.compose("に", in: $0) }),
            ("Command-Return", { try self.type("@inb", in: $0); try self.type("\r", .command, in: $0) }),
            ("Esc", { try self.type("@inb\u{1B}", in: $0); try self.deleteAll(in: $0) }),
            ("deleted words", { try self.type("x", in: $0); try self.deleteAll(in: $0) }),
            ("the keys up", { self.liveInk.isInking = false; try self.type("@inb\r", in: $0) }),
            ("the keys let go after it", { try self.type("@inb\r", in: $0); self.liveInk.isInking = false }),
            ("another hold", { try self.type("@inb\r", in: $0); self.liveInk.inkings += 1 }),
            ("speech off", { self.liveInk.transcriberForHold = { nil }; try self.type("@inb\r", in: $0) }),
        ]
        for (name, act) in cases {
            let note = openNote(on: a, sessions: [inbox])
            try listen()
            try act(note)
            runTheMainQueue()
            XCTAssertFalse(isListening, name)
        }
    }

    func testKeysThatWaitedBehindAPicksReturnAreTypedAndNotListenedOver() throws {
        let note = openNote(on: a, sessions: nil)
        try listen()
        try type("@inbox\rfix this", in: note)
        list([inbox], in: note)
        runTheMainQueue()
        XCTAssertEqual(note.content.field.stringValue, "fix this")
        XCTAssertFalse(isListening)
    }

    func testAnEmptyCommentPickedWithTheKeysUpIsFilledFromTheNextHold() throws {
        let note = openNote(on: a, sessions: [inbox])
        liveInk.isInking = false
        try type("@inb\r", in: note)
        runTheMainQueue()
        XCTAssertNil(liveInk.listening)

        liveInk.isInking = true
        try listen()
        try say("wider")
        endListening()
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "wider")
        XCTAssertTrue(liveInk.pins.isAllSaid())
        XCTAssertEqual(note.target.session?.id, "i")
    }

    func testWordsSaidWhileTheAtWasTypedStayOutOfTheComment() throws {
        let note = openNote(on: a, sessions: [inbox])
        try listen()
        try type("@", in: note)
        try say("lost")
        try type("inb\r", in: note)
        runTheMainQueue()
        XCTAssertTrue(isListening)
        XCTAssertEqual(note.content.field.stringValue, "")
        try say("wider")
        endListening()
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "wider")
    }

    func testAPickListensAtOnceWhileAnotherPinGetsItsFinalWords() throws {
        let cases: [(typed: String?, heard: Bool)] = [("", true), ("x", true), ("", false), (nil, true), (nil, false)]
        for (typed, heard) in cases {
            let note = openNote(on: b, sessions: [inbox])
            try listen()
            try say("blue", heard: heard)
            try moveField(to: a, at: 1, in: note)
            try type("@inb\r", in: note)
            try say("green", at: 0.5)
            runTheMainQueue()
            XCTAssertTrue(isListening)
            if let typed { try type(typed, in: note) } else { liveInk.letGoOfNotePanel() }

            let first = try XCTUnwrap(liveInk.listenings.first)
            standIns.first?.end()
            runTheMainQueue(within: 5) { first.isDone }
            XCTAssertEqual(liveInk.pins.entry(b)?.words, "blue green")
            XCTAssertEqual(note.content.field.stringValue, typed ?? "")
            XCTAssertEqual(isListening, typed == "")
            endListening()
        }
    }

    func testTheListeningAPickBeganEndsAsTheCommentClosesOrGoes() throws {
        for pin in [a, nil] {
            let note = openNote(on: pin, sessions: [inbox])
            try type("@inb\r", in: note)
            runTheMainQueue()
            XCTAssertTrue(isListening)
            liveInk.letGoOfNotePanel()
            XCTAssertNil(liveInk.listening)
        }

        let note = openNote(on: b, sessions: [inbox])
        liveInk.pins.place(a)
        liveInk.notePlace = place(on: a)
        try type("@inb\r", in: note)
        runTheMainQueue()
        XCTAssertTrue(isListening)
        XCTAssertEqual(liveInk.pins.pressReturn().step, .open(b))
        try moveField(to: b, at: 1, in: note)
        XCTAssertNil(liveInk.pins.entry(a))
        XCTAssertNil(liveInk.listening)
    }

    func testAPinPlacedAfterAPickIsListenedToAsAnyOther() throws {
        let note = openNote(on: a, sessions: [inbox])
        try type("@inb\r", in: note)
        runTheMainQueue()
        try say("wider")
        try moveField(to: b, at: 1, in: note)
        liveInk.listenForNextPin()
        try say("blue", at: 1.2)
        XCTAssertTrue(isListening)
        endListening()
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "wider")
        XCTAssertEqual(liveInk.pins.entry(b)?.words, "blue")
    }

    func testSpeechFillsACommentWhoseTypedWordsWereDeleted() throws {
        for left in ["", " "] {
            let note = openNote(on: a)
            try type("wrong", in: note)
            try deleteAll(in: note)
            try type(left, in: note)
            try listen()
            XCTAssertNotNil(note.voice)
            try say("wider")
            endListening()
            XCTAssertEqual(note.content.field.stringValue, "wider")
            XCTAssertEqual(liveInk.pins.entry(a)?.words, "wider")
        }
    }

    func testSpeechLeavesTypedWordsAndASearchAlone() throws {
        for typed in ["fix this", "@", "@inb"] {
            let note = openNote(on: a, sessions: [inbox])
            try type(typed, in: note)
            try listen()
            try say("wider")
            XCTAssertNil(note.voice)
            endListening()
            XCTAssertEqual(note.content.field.stringValue, typed)
            XCTAssertEqual(liveInk.pins.entry(a)?.words, typed)
        }
    }

    func testALetterTypedWhileSpeechFillsAnEmptiedCommentTakesOver() throws {
        let note = openNote(on: a)
        try type("x", in: note)
        try deleteAll(in: note)
        try listen()
        try say("wider")
        try type("!", in: note)
        try say("still")
        endListening()
        XCTAssertEqual(note.content.field.stringValue, "wider!")
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "wider!")
        XCTAssertFalse(liveInk.pins.isAllSaid())
    }

    func testAComposedWordTakesOverFromSpeech() throws {
        for (said, composed, confirmed) in [("", "に", "日"), ("make", "に", "日"), ("make", "´", "é")] {
            let note = openNote(on: a)
            try listen()
            if !said.isEmpty { try say(said) }
            try compose(composed, in: note)
            XCTAssertFalse(isListening)
            try say("lost", at: 1)
            let now = CACurrentMediaTime()
            for refresh in 1...120 { note.voice?.step(to: now + Double(refresh) / 60) }
            endListening()
            let text = try XCTUnwrap(note.messageText)
            XCTAssertEqual(text.markedRange(), NSRange(location: (said as NSString).length, length: 1))
            XCTAssertEqual(note.content.field.stringValue, said + composed)

            text.insertText(confirmed, replacementRange: NSRange(location: NSNotFound, length: 0))
            XCTAssertEqual(note.content.field.stringValue, said + confirmed)
            XCTAssertEqual(liveInk.pins.entry(a)?.words, said + confirmed)
            XCTAssertFalse(liveInk.pins.isAllSaid())
        }
    }

    func testAComposedWordTakenBackCountsAsDeletedWords() throws {
        let note = openNote(on: a)
        try listen()
        try compose("に", in: note)
        try compose("", in: note)
        try say("lost")
        endListening()
        XCTAssertEqual(note.content.field.stringValue, "")
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "")

        try listen()
        try say("wider")
        endListening()
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "wider")
    }

    func testASearchComposedAfterAnAtIsLeftAlone() throws {
        let note = openNote(on: a, sessions: [inbox])
        try listen()
        try type("@", in: note)
        try compose("に", in: note)
        try say("lost")
        endListening()
        XCTAssertEqual(note.messageText?.markedRange(), NSRange(location: 1, length: 1))
        XCTAssertEqual(note.content.field.stringValue, "@に")
    }

    func testAComposedWordStaysOnItsPinWhenTheFieldMoves() throws {
        for (pin, moved) in [(a, ""), (nil, "に")] {
            let note = openNote(on: pin)
            try listen()
            try compose("に", in: note)
            try moveField(to: b, at: 1, in: note)
            if pin != nil { XCTAssertEqual(liveInk.pins.entry(a)?.words, "に") }
            XCTAssertEqual(liveInk.pins.entry(b)?.words, moved)
            XCTAssertEqual(liveInk.pins.entry(b)?.typed, !moved.isEmpty)
            XCTAssertEqual(note.messageText?.hasMarkedText(), false)
            try type("x", in: note)
            XCTAssertEqual(liveInk.pins.entry(b)?.words, moved + "x")
        }
    }

    func testSpeechGoesToTheEmptyPinOfTwoTypedOn() throws {
        let note = openNote(on: a)
        try type("typed", in: note)
        try listen()
        try say("lost")
        try moveField(to: b, at: 1, in: note)
        try type("x", in: note)
        try deleteAll(in: note)
        endListening()

        try listen()
        try say("blue")
        try moveField(to: a, at: 1, in: note)
        try say("lost", at: 1.5)
        endListening()
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "typed")
        XCTAssertEqual(liveInk.pins.entry(b)?.words, "blue")
    }

    func testSaidWordsThePersonDeletedStayGoneOnceThePinIsFilledAgain() throws {
        let note = openNote(on: a)
        try listen()
        try say("wrong")
        try moveField(to: b, at: 1, in: note)
        try say("blue", at: 1.2)
        try moveField(to: a, at: 2, in: note)
        try deleteAll(in: note)
        try moveField(to: b, at: 3, in: note)
        try moveField(to: a, at: 4, in: note)
        endListening()
        XCTAssertEqual(note.content.field.stringValue, "")
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "")

        try listen()
        try say("wider")
        endListening()
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "wider")
        XCTAssertEqual(liveInk.pins.entry(b)?.words, "blue")
    }

    func testWordsSaidByThePointerFillAnEmptiedPinAndGoAfterTheWordsOfATypedOne() throws {
        for typed in ["", "typed"] {
            let note = openNote(on: nil)
            liveInk.pins.place(a)
            liveInk.pins.type(typed, on: a)
            liveInk.pins.open(nil)
            try listen()
            try say("make")
            XCTAssertEqual(note.content.field.stringValue, "make")
            try moveField(to: a, at: 1, in: note)
            try say("this", at: 1.2)
            endListening()
            XCTAssertEqual(liveInk.pins.entry(a)?.words, typed.isEmpty ? "make this" : "typed make")
            XCTAssertEqual(note.content.field.stringValue, typed.isEmpty ? "make this" : "typed make")
        }
    }

    func testWordsSaidByThePointerInTheHoldBeforeGoAfterTheWordsOfATypedPin() throws {
        let note = openNote(on: nil)
        liveInk.pins.place(a)
        liveInk.pins.type("typed", on: a)
        liveInk.pins.open(nil)
        try listen()
        try say("make")
        endListening()
        try listen()
        try moveField(to: a, at: 1, in: note)
        endListening()
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "typed make")
    }

    func testWordsSaidByThePointerGoAfterThoseSaidOnThePinBefore() throws {
        let note = openNote(on: nil)
        liveInk.pins.place(a)
        liveInk.pins.write("old", on: a)
        liveInk.pins.open(nil)
        try listen()
        try say("new")
        try moveField(to: a, at: 1, in: note)
        endListening()
        XCTAssertEqual(liveInk.pins.entry(a)?.words, "old new")
    }
}
