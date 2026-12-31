import AppKit

// MARK: Esc

extension LiveInk {
    /// How far from the marks a click, scroll or key reads the screen behind it again (`InkBackdrop.isNearInk`).
    static let backdropReach: CGFloat = 160

    /// Whether Esc is down now, read from the keyboard itself.
    static var escapeIsDown: Bool { CGEventSource.keyState(.hidSystemState, key: CGKeyCode(LiveEscape.keyCode)) }

    /// The marks that show on the active Space: on windows on the screen, and on the surfaces in sight.
    var marksInSight: Set<Mark.ID> {
        Set(windows.marks.filter(\.shown).map(\.mark.id)).union(surfacesInSight.flatMap(\.marks).map(\.id))
    }

    private var fieldWithKeys: (any LiveComposingField)? {
        if let note, note.hasKeys { return note }
        return actionsPanels.values.first(where: \.isTyping)
    }

    /// Whether a field of live ink's has the keys: the comment's or Reply's.
    var hasKeys: Bool { fieldWithKeys != nil }

    var escapeSnapshot: LiveEscape.Snapshot {
        /// Whether a mark that shows on the active Space and is not leaving passes `test`.
        func shows(_ test: (Mark.ID) -> Bool) -> Bool {
            func staying(_ id: Mark.ID) -> Bool { !asks.isFinishing(id) && test(id) }
            return windows.containsShown(where: staying) || surfacesInSight.contains { $0.marks.contains { staying($0.id) } }
        }
        let cancellable = asks.cancellable(sendsWait: sendsWait)
        let passedOver = pinsEscPassesOver
        var snapshot = LiveEscape.Snapshot(
            isOn: isOn,
            screenIsFree: mayInk(),
            menuOpen: note?.menuOpen == true,
            inking: isInking,
            pressing: press != nil,
            pinWaitsForMenu: pinWaitsForMenu,
            composing: fieldWithKeys?.isComposing == true,
            escapeKeepsChord: chord?.isHeld == true && keyTap?.fieldTakesKeys != true,
            sessionListOpen: note?.search.open != nil,
            returnWaits: returnForWords?.takenBack == false,
            pinsUnsent: pins.unsent.contains { !passedOver.contains($0.id) },
            pinsPassedOver: !passedOver.isEmpty,
            justLetGo: escapeAfterRelease != nil,
            listeningAfterRelease: tailMayOpenNote && heardWordsForNoPin,
            note: note.map { $0.hasKeys ? .hasKeys : .withoutKeys } ?? LiveEscape.Note.none,
            replyFieldOpen: actionsPanels.values.contains(where: \.isTyping),
            askCanBeCancelled: cancellable != nil || sendsWait && unstoredNote?() != nil,
            askSentOnRelease: cancellable.flatMap(asks.ask)?.sentOnRelease == true,
            tourRunning: tourRunning,
            answerShown: shows(asks.isSettledAnswer),
            marksShown: shows { _ in true })
        if LiveEscape.needsPointer(snapshot) {
            snapshot.pointerOnInk = pointerIsOnInk()
            snapshot.pointerOnPin = pointerIsOnUnsentPin()
        }
        return snapshot
    }

    /// Whether the pointer is on an unsent pin that Esc may take.
    private func pointerIsOnUnsentPin() -> Bool {
        let passedOver = pinsEscPassesOver
        let unsent = shownMarks.filter { pins.entry($0.id) != nil && !passedOver.contains($0.id) }
        return Self.pinHit(at: Self.pointer, in: unsent, markStyle: Settings.shared.data.ui.markStyle) != nil
    }

    /// Whether the pointer is within `reach` of a mark, or on a reply, that shows on the active Space.
    func pointerIsOnInk(reach: CGFloat = LiveInk.pickReach) -> Bool {
        let point = Self.pointer
        let onMark = shownMarks.contains { mark in
            let box = mark.shapeExtent ?? Self.drawnExtent(of: mark, sizes: answerSizes)
            return box?.insetBy(dx: -reach, dy: -reach).contains(point) == true
        }
        return onMark || shownReplies().values.contains { $0.note.contains(point) }
    }

    /// Holds Esc exactly while `LiveEscape` has a step for it, so with nothing to back out of it is the
    /// frontmost app's. While the chord is held the key is Esc with the chord's modifiers, the only Esc
    /// that can come then. The main run loop asks before each wait, so the key follows every change to
    /// what the snapshot reads, whatever made it. Until an Esc pressed during the hold comes up, the
    /// key is Esc with the chord's modifiers still down, which its repeats come with.
    func holdEscape() {
        endEscapeAfterReleaseWhenDone()
        let compositionEnded = fieldWithKeys?.readComposing() == true
        if compositionEnded, Self.escapeIsDown, escapeRepeats == nil { swallowEscapeRepeats() }
        let chordFlags = Settings.shared.data.liveInkChordChoice.flags
        let wanted: UInt32?
        if escapeRepeats != nil {
            wanted = HotKeySpec.carbonModifiers(NSEvent.modifierFlags.intersection(chordFlags))
        } else {
            let step = LiveEscape.next(escapeSnapshot)
            let modifiers = chord?.isHeld == true ? HotKeySpec.carbonModifiers(chordFlags) : 0
            wanted = step.map { _ in modifiers }
        }
        guard wanted != escapeKey?.modifiers else { return }
        escapeKey = wanted.map { modifiers in
            (HotKey(keyCode: LiveEscape.keyCode, modifiers: modifiers, action: { [weak self] in self?.escape() }), modifiers)
        }
    }

    /// Esc held down as a key cut the chord short, which the hotkey did not hear, as when macOS takes
    /// ⌘⌥Esc for Force Quit: it takes its step, unless it is an Esc that already did. Answers
    /// whether that ended the hold, which ends either way.
    func cancelForMissedEscape() -> Bool {
        guard Self.escapeIsDown, escapeRepeats == nil else { return false }
        escape()
        return !isInking
    }

    /// Esc: the first step that applies, one per press. The hotkey takes the press while it is held;
    /// the note and the Reply field come here for a press before it is.
    func escape() {
        guard escapeRepeats == nil else { return }
        typeWaitingKeys()
        guard let step = LiveEscape.next(escapeSnapshot) else { return }
        Log.write("[live-ink] esc \(step.rawValue)")
        dropWaitingKeys(everyPress: step == .cancelHold)
        let wasInking = isInking
        defer { if wasInking { swallowEscapeRepeats() } }
        switch step {
        case .cancelPress:
            cancelPress()
        case .dropWaitingPin:
            dropWaitingPin()
        case .closeSessionList:
            note?.search.cancel()
        case .takeBackReturn:
            takeBackReturn()
        case .closeField:
            closeField()
        case .discardPins:
            discardPins()
        case .cancelHold:
            cancelHold()
        case .closeReplyField:
            actionsPanels.values.first(where: \.isTyping)?.closeField()
        case .cancelAsk, .discardAsk:
            if let id = asks.cancellable(sendsWait: sendsWait) { cancelAsk(id) } else { _ = takeBackUnstoredNote() }
        case .endTour:
            letGoOfTour(because: "escape")
        case .closeAnswer:
            if let id = asks.newestAnswerToClose(inSight: marksInSight) { closeAnswer(id) }
        case .clearInk:
            clear()
        }
    }

    /// Whether a note to a session waits out a grace before it goes, which is what lets Esc or its × stop it.
    var sendsWait: Bool { Settings.shared.data.ui.sendGraceSeconds > 0 }

    /// Esc or the × on ask `id`, under way: its sent note and any reply leave, the follow-up from a button
    /// puts its answer back, and its ink can be asked about again, or goes when the ask was sent on
    /// release. The responder's turn is stopped when it was this ask's, and the next ask waiting goes.
    /// A session's note is withdrawn if its send is stored before the answer to this comes.
    func cancelAsk(_ id: LiveAsks.Ask.ID) {
        Log.write("[live-ink] stopping id=\(id)")
        run(asks.reduce(.cancelled(id, shown: shownIDs)))
        showMarks()
        closeEmpty(fade: LiveMarksLayer.removalFade)
    }

    /// Esc while the chord is held, with no field and no unsent pin left to back out of: inking stops, and
    /// words heard before any pin go, with the note by the pointer that shows them.
    func cancelHold() {
        stopListening()
        stopInking(because: "esc")
        keyTapEnded = true
        if noteHangsAtPointer { closeNote() }
        if note?.hasKeys != true { FocusReturn.shared.restore(reason: "live ink hold cancelled") }
    }

    /// The Esc pressed during the hold, or the one that ended a composition, may still be down, repeating.
    /// Until it comes up, the key held stays as it is, with the chord's modifiers, and every Esc does nothing, so the
    /// repeats neither reach the front app nor back out of more. Nor do they end the hold, as another key would.
    private func swallowEscapeRepeats() {
        escapeRepeats?.invalidate()
        chord?.ignoreKeysUntilNow()
        escapeRepeats = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.isInking { self.chord?.ignoreKeysUntilNow() }
                guard !Self.escapeIsDown else { return }
                self.escapeRepeats?.invalidate()
                self.escapeRepeats = nil
            }
        }
    }

    // MARK: Right after the release

    /// The chord was let go and the note opened or stayed for this hold, or a send was taken back and its pins are
    /// unsent again: while the note, an unsent pin or an ask sent from it is there, Esc is live ink's wherever the
    /// pointer is, until the person presses off the marks, another app becomes active, an ask fails and gives its
    /// pins back, or nothing is left for Esc to stop.
    func keepEscapeAfterRelease() {
        guard note != nil || !pins.unsent.isEmpty else { return }
        escapeAfterRelease = LiveEscapeAfterRelease(
            returningTo: FocusReturn.shared.previousApp, asksBefore: asks.lastID,
            isOnInk: { [weak self] in self?.pointerIsOnInk() ?? false },
            ended: { [weak self] reason in self?.endEscapeAfterRelease(because: reason) })
    }

    func endEscapeAfterRelease(because reason: String) {
        guard escapeAfterRelease != nil else { return }
        escapeAfterRelease = nil
        Log.write("[live-ink] esc after release ended: \(reason)")
    }

    /// The answer came, the note was sent to a session and stored, or the note, the unsent pins and its
    /// ask are gone.
    /// An ask from before the release does not keep Esc.
    private func endEscapeAfterReleaseWhenDone() {
        guard let window = escapeAfterRelease, note == nil, pins.unsent.isEmpty,
              asks.cancellable(sendsWait: sendsWait, after: window.asksBefore) == nil, unstoredNote?() == nil else { return }
        endEscapeAfterRelease(because: "nothing left to stop")
    }
}
