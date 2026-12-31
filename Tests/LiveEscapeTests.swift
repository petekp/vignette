import XCTest

final class LiveEscapeTests: XCTestCase {
    private func everything() -> LiveEscape.Snapshot {
        LiveEscape.Snapshot(isOn: true, note: .hasKeys, replyFieldOpen: true, askCanBeCancelled: true, tourRunning: true,
                            answerShown: true, marksShown: true, pointerOnInk: true)
    }

    func testEscBacksOutOneStepAtATimeInOrder() {
        var state = everything()
        state.pressing = true
        state.sessionListOpen = true
        state.composing = true
        XCTAssertEqual(LiveEscape.next(state), .cancelPress)
        state.pressing = false
        XCTAssertNil(LiveEscape.next(state), "the input method takes Esc while it composes")
        state.composing = false
        XCTAssertEqual(LiveEscape.next(state), .closeSessionList)
        state.sessionListOpen = false
        state.returnWaits = true
        XCTAssertEqual(LiveEscape.next(state), .takeBackReturn)
        state.returnWaits = false
        XCTAssertEqual(LiveEscape.next(state), .closeField)
        state.note = .none
        state.pinsUnsent = true
        state.pointerOnPin = true
        XCTAssertEqual(LiveEscape.next(state), .discardPins)
        state.composing = true
        XCTAssertNil(LiveEscape.next(state), "the input method takes Esc in Reply's field too")
        state.composing = false
        state.pinsUnsent = false
        let steps: [(LiveEscape.Step, WritableKeyPath<LiveEscape.Snapshot, Bool>)] = [
            (.closeReplyField, \.replyFieldOpen), (.cancelAsk, \.askCanBeCancelled),
            (.endTour, \.tourRunning), (.closeAnswer, \.answerShown), (.clearInk, \.marksShown),
        ]
        for (step, field) in steps {
            XCTAssertEqual(LiveEscape.next(state), step)
            state[keyPath: field] = false
        }
        XCTAssertNil(LiveEscape.next(state), "with nothing left, Esc is the app's again")
    }

    func testEscIsTheAppsWhileTheNoteIsUpWithoutTheKeys() {
        var state = everything()
        state.note = .withoutKeys
        XCTAssertNil(LiveEscape.next(state))
    }

    func testEscClearsInkAloneAndNothingElse() {
        XCTAssertEqual(LiveEscape.next(LiveEscape.Snapshot(isOn: true, marksShown: true, pointerOnInk: true)), .clearInk)
        XCTAssertNil(LiveEscape.next(LiveEscape.Snapshot(isOn: true, pointerOnInk: true)))
    }

    func testEscNeverClearsTheInkWhileItPassesOverAnUnsentPin() {
        var state = LiveEscape.Snapshot(isOn: true, pinsPassedOver: true, answerShown: true, marksShown: true, pointerOnInk: true)
        XCTAssertEqual(LiveEscape.next(state), .closeAnswer)
        state.answerShown = false
        XCTAssertNil(LiveEscape.next(state))
        state.pinsPassedOver = false
        XCTAssertEqual(LiveEscape.next(state), .clearInk)
    }

    func testEscIsTheAppsWhileOnlyACommentWithWordsWaits() {
        var state = LiveEscape.Snapshot(isOn: true, pinsPassedOver: true, justLetGo: true, marksShown: true, pointerOnInk: true)
        XCTAssertNil(LiveEscape.next(state))
        state.inking = true
        XCTAssertEqual(LiveEscape.next(state), .cancelHold)
    }

    func testEscIsTheAppsOnceAnotherWindowTookTheKeysFromTheComment() {
        var state = LiveEscape.Snapshot(isOn: true, justLetGo: true, note: .withoutKeys, marksShown: true, pointerOnInk: true)
        XCTAssertEqual(LiveEscape.next(state), .closeField)
        state.justLetGo = false
        XCTAssertNil(LiveEscape.next(state))
        state.note = .hasKeys
        XCTAssertEqual(LiveEscape.next(state), .closeField, "the person came back to the comment")
    }

    func testTheKeysALauncherTookComeBackUnlessThePersonWentOn() {
        let since = Date(timeIntervalSince1970: 100)
        let taken = KeysTaken(at: 50, appSince: since)
        XCTAssertTrue(taken.comeBack(lastPress: 49, appSince: since))
        XCTAssertFalse(taken.comeBack(lastPress: 49.9, appSince: since), "the press that took them")
        XCTAssertFalse(taken.comeBack(lastPress: 51, appSince: since), "a press since")
        XCTAssertFalse(taken.comeBack(lastPress: 49, appSince: since.addingTimeInterval(1)), "another app since")
    }

    func testEscPastTheNoteAndReplysFieldIsTheAppsUnlessThePointerIsOnInk() {
        var state = everything()
        state.note = .none
        state.replyFieldOpen = false
        state.pointerOnInk = false
        XCTAssertNil(LiveEscape.next(state), "typing in a terminal with ink up, Esc reaches the terminal")
        XCTAssertTrue(LiveEscape.needsPointer(state))
        state.replyFieldOpen = true
        XCTAssertEqual(LiveEscape.next(state), .closeReplyField)
        XCTAssertFalse(LiveEscape.needsPointer(state))
        state.replyFieldOpen = false
        state.note = .hasKeys
        XCTAssertEqual(LiveEscape.next(state), .closeField)
        XCTAssertFalse(LiveEscape.needsPointer(state))
    }

    func testEscIsNeverTakenWhileTheStackHoldsTheScreenAMenuIsUpOrLiveInkIsOff() {
        var state = everything()
        state.screenIsFree = false
        XCTAssertNil(LiveEscape.next(state))
        state.screenIsFree = true
        state.menuOpen = true
        XCTAssertNil(LiveEscape.next(state), "the note's menu closes on Esc")
        state.menuOpen = false
        state.isOn = false
        XCTAssertNil(LiveEscape.next(state))
    }

    func testEscDuringTheHoldTakesThePressTheFieldAndThePinsBeforeItEndsTheHold() {
        var state = everything()
        state.inking = true
        state.pinsUnsent = true
        state.pointerOnInk = false
        state.pressing = true
        XCTAssertEqual(LiveEscape.next(state), .cancelPress)
        state.pressing = false
        state.composing = true
        XCTAssertNil(LiveEscape.next(state), "the key tap takes the chord off Esc, so the input method hears it")
        state.escapeKeepsChord = true
        XCTAssertEqual(LiveEscape.next(state), .closeField, "text composed in an older comment, which gets no plain Esc in this hold")
        state.composing = false
        XCTAssertEqual(LiveEscape.next(state), .closeField)
        state.note = .none
        XCTAssertEqual(LiveEscape.next(state), .discardPins)
        state.pinsUnsent = false
        XCTAssertEqual(LiveEscape.next(state), .cancelHold)
        state.composing = true
        XCTAssertEqual(LiveEscape.next(state), .cancelHold, "text composed in Reply's field, which gets no Esc under the chord")
        state.composing = false
        state.note = .withoutKeys
        XCTAssertEqual(LiveEscape.next(state), .cancelHold)
        XCTAssertFalse(LiveEscape.needsPointer(state))
        state.menuOpen = true
        XCTAssertNil(LiveEscape.next(state))
    }

    func testEscTakesOnlyThePinWaitingForAMenuWhateverElseIsUp() {
        for note in [LiveEscape.Note.none, .hasKeys, .withoutKeys] {
            var state = everything()
            state.note = note
            state.inking = true
            state.pinsUnsent = true
            state.pinWaitsForMenu = true
            XCTAssertEqual(LiveEscape.next(state), .dropWaitingPin)
            XCTAssertFalse(LiveEscape.needsPointer(state))
            state.pressing = true
            XCTAssertEqual(LiveEscape.next(state), .cancelPress)
        }
    }

    func testUnsentPinsGoOnlyWithThePointerOnOneOnceThePersonHasGoneElsewhere() {
        var state = LiveEscape.Snapshot(isOn: true, pinsUnsent: true, marksShown: true, pointerOnInk: true)
        XCTAssertTrue(LiveEscape.needsPointer(state))
        XCTAssertNil(LiveEscape.next(state), "inside a pin's area, off its outline, Esc is the app's")
        state.pointerOnPin = true
        XCTAssertEqual(LiveEscape.next(state), .discardPins)
        state.pointerOnInk = false
        state.pointerOnPin = false
        XCTAssertNil(LiveEscape.next(state))
        state.justLetGo = true
        XCTAssertEqual(LiveEscape.next(state), .discardPins)
        state.note = .withoutKeys
        state.justLetGo = false
        state.pointerOnPin = true
        XCTAssertNil(LiveEscape.next(state))
    }

    func testRightAfterTheReleaseEscStopsTheNoteOrTheAskWhereverThePointerIs() {
        var state = LiveEscape.Snapshot(isOn: true, justLetGo: true, note: .withoutKeys, askCanBeCancelled: true, tourRunning: true,
                                        answerShown: true, marksShown: true)
        XCTAssertEqual(LiveEscape.next(state), .closeField, "a note a menu kept the keys from")
        state.composing = true
        XCTAssertNil(LiveEscape.next(state), "the person composes in Reply's field, with the note still up")
        state.composing = false
        state.note = .none
        XCTAssertEqual(LiveEscape.next(state), .cancelAsk)
        XCTAssertFalse(LiveEscape.needsPointer(state))
        state.askSentOnRelease = true
        XCTAssertEqual(LiveEscape.next(state), .discardAsk)
        state.askCanBeCancelled = false
        XCTAssertNil(LiveEscape.next(state), "the tour, an answer and the ink keep the pointer rule")
        XCTAssertTrue(LiveEscape.needsPointer(state))
        state.pointerOnInk = true
        XCTAssertEqual(LiveEscape.next(state), .endTour)
    }

    func testWhileListeningGoesOnAfterAReleaseWithNoNoteEscStopsItWhereverThePointerIs() {
        var state = LiveEscape.Snapshot(isOn: true, listeningAfterRelease: true, askCanBeCancelled: true, answerShown: true, marksShown: true)
        XCTAssertEqual(LiveEscape.next(state), .closeField)
        XCTAssertFalse(LiveEscape.needsPointer(state))
        state.listeningAfterRelease = false
        state.inking = true
        XCTAssertEqual(LiveEscape.next(state), .cancelHold)
        state.inking = false
        XCTAssertNil(LiveEscape.next(state))
    }

    func testAnAskSentOnReleaseIsDiscardedOnlyFromTheInk() {
        var state = LiveEscape.Snapshot(isOn: true, askCanBeCancelled: true, askSentOnRelease: true)
        XCTAssertNil(LiveEscape.next(state), "once the person has gone elsewhere, Esc is that app's")
        state.pointerOnInk = true
        XCTAssertEqual(LiveEscape.next(state), .discardAsk)
    }
}
