import Foundation

/// What Esc does next while live ink is up: one step back out of it per press, the first that applies
/// (docs/live-ink-esc.md). `LiveInk` holds Esc as a hotkey only while `next` has a step, so with
/// nothing to back out of the key is the frontmost app's. While the chord is held, no step after
/// `cancelHold` applies.
/// Right after the chord is let go, the steps for the field, the pins and an ask apply wherever the pointer
/// is: the person has not gone anywhere else. Later, past the note and Reply's field, which have the keys, a
/// step applies only while the pointer is on live ink: otherwise the person is typing in another app, where Esc
/// stops a terminal's agent, closes a dialog or leaves a mode.
enum LiveEscape {
    static let keyCode: UInt32 = 53

    enum Step: String, Equatable {
        /// The press under way places nothing, the area it was drawing goes, and the hold goes on.
        case cancelPress = "cancel-press"
        /// The field is on its way to a pin and waits for a menu to close: it stays on the pin it was on, and
        /// a pin it was waiting for that has no words goes.
        case dropWaitingPin = "drop-waiting-pin"
        /// The sessions an `@` in the field lists close, and the `@` and the words after it go.
        case closeSessionList = "close-session-list"
        /// A Return that waits for the last words heard is taken back: nothing is sent, and the field stays for them.
        case takeBackReturn = "take-back-return"
        /// The comment field closes, and a pin without words goes with it. While the field has the keys, or
        /// right after the chord is let go. Words heard after the release for no pin go too.
        case closeField = "close-field"
        /// The unsent pins in sight without words go, and an answer's marks they took come back.
        case discardPins = "discard-pins"
        /// The chord is held, or a press outlives it: inking stops, and words heard for no pin go.
        case cancelHold = "cancel-hold"
        /// Reply's field closes and keeps what was typed.
        case closeReplyField = "close-reply-field"
        /// The newest ask under way or waiting its turn is stopped, and its ink can be asked about again.
        case cancelAsk = "cancel-ask"
        /// The newest ask under way, which went by itself when the person stopped talking, is stopped,
        /// and its ink and words go with it.
        case discardAsk = "discard-ask"
        /// The focus run or the steps still to show are let go.
        case endTour = "end-tour"
        /// The newest answer in sight closes as its × closes it: its reply, buttons and the agent's marks leave,
        /// and so does the person's ink only it was about.
        case closeAnswer = "close-answer"
        /// Every mark left goes, and the conversation ends. Never while a pin is unsent: its words would go too.
        case clearInk = "clear-ink"
    }

    struct Snapshot: Equatable {
        var isOn = false
        /// Not while the stack or the annotator holds the screen: they use Esc.
        var screenIsFree = true
        /// The note's target menu is up. It closes on Esc, which the held key would take from it.
        var menuOpen = false
        /// The chord is held, or a press that outlived it is still down.
        var inking = false
        /// The button is down in a press that will place or open a pin.
        var pressing = false
        /// The field goes to a pin placed or opened over a menu once the menu has closed.
        var pinWaitsForMenu = false
        /// An input method or a dead key is composing text in the field that has the keys, the comment's or Reply's,
        /// and takes Esc itself, unless `escapeKeepsChord`.
        var composing = false
        /// The chord is held and its modifiers stay on the Esc a field is sent, which is then no plain Esc. Only
        /// `LiveKeyTap` takes them off, once this hold has given the comment's field the keys typed under the chord.
        var escapeKeepsChord = false
        /// The sessions an `@` in the field lists are up.
        var sessionListOpen = false
        /// A Return in the field waits for the last words heard (`LiveInk.returnForWords`).
        var returnWaits = false
        /// An unsent pin is there that Esc may take: in sight, without words (`LiveInk.pinsEscTakes`).
        var pinsUnsent = false
        /// An unsent pin is there that Esc passes over: one with words, or out of sight.
        var pinsPassedOver = false
        /// The chord was let go, and nothing `LiveInk.keepEscapeAfterRelease` lists has ended that since.
        var justLetGo = false
        /// The chord was let go with no pin and no note, and listening goes on for the last words, and
        /// has heard some. A silent release leaves Esc to the app the keys went back to.
        var listeningAfterRelease = false
        var note: Note = .none
        var replyFieldOpen = false
        /// An ask is under way that Esc can stop: any ask to the responder, waiting its turn or not, and
        /// an ask to a session until its send has been stored, since only a send still in its grace can
        /// be withdrawn.
        var askCanBeCancelled = false
        /// The ask Esc would stop went by itself when the person stopped talking.
        var askSentOnRelease = false
        var tourRunning = false
        /// A reply or an agent's mark of an answer that has come, or a failure, shows that is not
        /// already leaving.
        var answerShown = false
        /// Some mark shows that is not already leaving.
        var marksShown = false
        /// The pointer is on an unsent pin that Esc may take. Read only when a step needs it (`needsPointer`).
        var pointerOnPin = false
        /// The pointer is on a mark or a reply that shows on the active Space. Read only when a step
        /// needs it (`needsPointer`).
        var pointerOnInk = false
    }

    enum Note: Equatable {
        case none
        case hasKeys
        /// Up, shown or hidden with its pin, while the person is in another app. With the chord up and not just
        /// let go, Esc is that app's, so a press meant there never takes the note's words, nor anything else live
        /// ink shows.
        case withoutKeys
    }

    static func next(_ state: Snapshot) -> Step? {
        guard state.isOn, state.screenIsFree, !state.menuOpen else { return nil }
        if state.pressing { return .cancelPress }
        if state.pinWaitsForMenu { return .dropWaitingPin }
        let escIsTheInputMethods = state.composing && !state.escapeKeepsChord
        if escIsTheInputMethods { return nil }
        if state.sessionListOpen { return .closeSessionList }
        let fieldIsNext = switch state.note {
        case .hasKeys: true
        case .withoutKeys: state.justLetGo
        case .none: state.listeningAfterRelease
        }
        if fieldIsNext { return state.returnWaits ? .takeBackReturn : .closeField }
        let pinsAreNext = state.note == .none && state.pinsUnsent && (state.inking || state.justLetGo || state.pointerOnPin)
        if pinsAreNext { return .discardPins }
        if state.inking { return .cancelHold }
        guard state.note == .none else { return nil }
        if state.replyFieldOpen { return .closeReplyField }
        if state.askCanBeCancelled, state.pointerOnInk || state.justLetGo {
            return state.askSentOnRelease ? .discardAsk : .cancelAsk
        }
        guard state.pointerOnInk else { return nil }
        if state.tourRunning { return .endTour }
        if state.answerShown { return .closeAnswer }
        let everyPinIsSent = !state.pinsUnsent && !state.pinsPassedOver
        if state.marksShown, everyPinIsSent { return .clearInk }
        return nil
    }

    /// Whether `next` reads where the pointer is, which changes the step.
    static func needsPointer(_ state: Snapshot) -> Bool {
        var pointed = state, away = state
        away.pointerOnInk = false
        away.pointerOnPin = false
        pointed.pointerOnInk = true
        pointed.pointerOnPin = false
        let onMark = next(pointed)
        pointed.pointerOnPin = true
        return onMark != next(away) || next(pointed) != next(away)
    }
}
