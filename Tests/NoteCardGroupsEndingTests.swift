import XCTest

final class NoteCardGroupsEndingTests: XCTestCase, NoteCardGroupsTesting {
    let t0 = Date(timeIntervalSinceReferenceDate: 0)

    func testALateAnswerForTheThirdNoteLandsOnTheSharedCard() {
        let ids = ["r1", "r2", "r3"]
        var waits = NoteCardGroups()
        sendAll(&waits, ids, to: onWindow(1), delivered: false)
        _ = endAll(&waits, ids)
        _ = waits.handle(.looked(ids, changed: ["r2"], replied: []), at: t0 + 5)
        for (n, id) in ["r3", "r1", "r2"].enumerated() {
            XCTAssertEqual(waits.handle(.answer(id), at: t0 + 10 + Double(n)), [.note(id, .drawReplyOnResultCard)])
        }

        for id in ids { _ = waits.handle(.delivered(id, failed: false), at: t0 + 20) }
        XCTAssertEqual(waits.handle(.answer("r1"), at: t0 + 5 + TurnWatch.turnLimit + 1), [.note("r1", .drawReplyOnSentPicture)])
        for id in ids { XCTAssertNil(waits[id], "\(id) is let go once no answer can still come") }
    }

    func testNothingChangedMakesNoCardAndOnlyTheNewestNoteSaysDoneAloud() {
        let ids = ["r1", "r2", "r3"]
        var waits = NoteCardGroups()
        sendAll(&waits, ids, to: onWindow(1), delivered: false)
        _ = endAll(&waits, ids)
        XCTAssertEqual(waits.handle(.looked(ids, changed: [], replied: []), at: t0 + 5),
                       each(["r1", "r2"], .sayDoneQuietly) + [.note("r3", .sayDone)])
        XCTAssertEqual(waits.handle(.answer("r2"), at: t0 + 10), [.note("r2", .drawReplyOnSentPicture)])
    }

    func testAChangeInTheWindowInFrontMakesNoCard() {
        let ids = ["r1", "r2", "r3"]
        var waits = NoteCardGroups()
        sendAll(&waits, ids, to: onWindow(1), delivered: false)
        _ = endAll(&waits, ids)
        XCTAssertEqual(waits.handle(.looked(ids, changed: ["r2"], replied: ["r3"], inFront: true), at: t0 + 5),
                       [.note("r1", .windowInFront), .note("r1", .sayDoneQuietly), .note("r2", .windowInFront), .note("r2", .sayDone),
                        .note("r3", .replyIsTheResult)])
        XCTAssertEqual(waits.handle(.answer("r1"), at: t0 + 10), [.note("r1", .drawReplyOnFreshCapture)])

        var unchanged = NoteCardGroups()
        sendAll(&unchanged, ["a"], to: onWindow(1))
        _ = endAll(&unchanged, ["a"])
        XCTAssertEqual(unchanged.handle(.looked(["a"], changed: [], replied: [], inFront: true), at: t0 + 5), [.note("a", .sayDone)],
                       "nothing changed, so the window's place says nothing")
    }

    func testAReplyIsItsOwnResultAndNeverPartOfTheCard() {
        let ids = ["r1", "r2", "r3"]
        var waits = NoteCardGroups()
        sendAll(&waits, ids, to: onWindow(1), delivered: false)
        _ = endAll(&waits, ids)
        XCTAssertEqual(waits.handle(.looked(ids, changed: Set(ids), replied: ["r1"]), at: t0 + 5),
                       [.makeResultCard(for: ["r2", "r3"]), .note("r1", .replyIsTheResult)])
        XCTAssertEqual(waits.handle(.answer("r1"), at: t0 + 10), [.note("r1", .drawReplyOnSentPicture)])

        var allReplied = NoteCardGroups()
        sendAll(&allReplied, ids, to: onWindow(1))
        _ = endAll(&allReplied, ids)
        XCTAssertEqual(allReplied.handle(.looked(ids, changed: Set(ids), replied: Set(ids)), at: t0 + 5),
                       each(ids, .replyIsTheResult))
    }

    func testANoteWhoseSendFailedDuringTheLookIsLeftOut() {
        let ids = ["r1", "r2", "r3"]
        var waits = NoteCardGroups()
        sendAll(&waits, ids, to: onWindow(1), delivered: false)
        _ = endAll(&waits, ids)
        XCTAssertEqual(waits.handle(.delivered("r1", failed: true), at: t0 + 4), [])
        XCTAssertEqual(waits.handle(.looked(ids, changed: ["r1", "r2"], replied: []), at: t0 + 5),
                       [.makeResultCard(for: ["r2", "r3"])])
    }

    func testAReplyToTheOnlyNoteThatChangedMakesNoCard() {
        let ids = ["r1", "r2", "r3"]
        var waits = NoteCardGroups()
        sendAll(&waits, ids, to: onWindow(1))
        _ = endAll(&waits, ids)
        XCTAssertEqual(waits.handle(.looked(ids, changed: ["r1"], replied: ["r1"]), at: t0 + 5),
                       [.note("r1", .replyIsTheResult), .note("r2", .sayDoneQuietly), .note("r3", .sayDone)])
    }

    func testANoteWhoseRegionCouldNotBeComparedSaysDoneQuietlyAndIsNotPartOfTheCard() {
        let ids = ["r1", "r2", "r3"]
        var waits = NoteCardGroups()
        sendAll(&waits, ids, to: onWindow(1), delivered: false)
        _ = endAll(&waits, ids)
        XCTAssertEqual(waits.handle(.looked(ids, changed: ["r1", "r3"], replied: [], uncompared: ["r1"]), at: t0 + 5),
                       [.makeResultCard(for: ["r3", "r2"]), .note("r1", .sayDoneQuietly)])
        XCTAssertEqual(waits.handle(.answer("r1"), at: t0 + 10), [.note("r1", .drawReplyOnSentPicture)])
        XCTAssertEqual(waits.handle(.answer("r2"), at: t0 + 10), [.note("r2", .drawReplyOnResultCard)])
    }

    func testWhenTheSharedCardCannotBeWrittenTheNewestNoteItAnsweredSaysDoneAloudAndTheRestInPlace() {
        let ids = ["r1", "r2", "r3"]
        var waits = NoteCardGroups()
        sendAll(&waits, ids, to: onWindow(1), delivered: false)
        _ = endAll(&waits, ids)
        XCTAssertEqual(waits.handle(.looked(ids, changed: ["r2"], replied: ["r1"]), at: t0 + 5),
                       [.makeResultCard(for: ["r2", "r3"]), .note("r1", .replyIsTheResult)])
        XCTAssertEqual(waits.handle(.cardFailed(["r3", "r2"]), at: t0 + 6), [.note("r2", .sayDoneQuietly), .note("r3", .sayDone)])
        XCTAssertEqual(waits.handle(.answer("r3"), at: t0 + 7), [.note("r3", .drawReplyOnSentPicture)])
        XCTAssertEqual(waits.handle(.cardFailed(["r2"]), at: t0 + 8), [], "a note says Done once")
    }

    func testACardThatCannotBeWrittenForThreeNotesSaysDoneAloudOnce() {
        let ids = ["r1", "r2", "r3"]
        var waits = NoteCardGroups()
        sendAll(&waits, ids, to: onWindow(1))
        _ = endAll(&waits, ids)
        XCTAssertEqual(waits.handle(.looked(ids, changed: ["r1"], replied: []), at: t0 + 5), [.makeResultCard(for: ids)])
        XCTAssertEqual(waits.handle(.cardFailed(["r1", "r2", "r3"]), at: t0 + 6),
                       each(["r1", "r2"], .sayDoneQuietly) + [.note("r3", .sayDone)])
    }

    func testAResizedWindowNoteSaysDoneQuietlyWhateverItsPlaceInTheGroup() {
        let ids = ["r1", "r2", "r3"]
        var waits = NoteCardGroups()
        sendAll(&waits, ids, to: onWindow(1))
        _ = endAll(&waits, ids)
        XCTAssertEqual(waits.handle(.looked(ids, changed: ["r1"], replied: [], uncompared: ["r3"]), at: t0 + 5),
                       [.makeResultCard(for: ["r1", "r2"]), .note("r3", .sayDoneQuietly)])
    }
}
