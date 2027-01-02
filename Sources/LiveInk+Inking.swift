import AppKit

// MARK: Inking

extension LiveInk {
    /// Kept while the chord is held, so the first pin after a rest does not wait for the GPU.
    static let gelWarmth = InkGelWarmth()

    /// The chord pressed or let go: by the hand, through `HeldChord`, or by a script, through
    /// `live-ink-chord-down` and `live-ink-chord-up`.
    func chordChanged(_ change: HeldChord.Change) {
        switch change {
        case .began:
            keyTapEnded = false
            guard mayInk() else {
                Log.write("[live-ink] not inking: the stack or the annotator is up")
                return
            }
            ownMenus.close()
            // The note stays, and a pin placed now is sent with its pin.
            chordInterrupted = false
            listening?.pressedAgain()
            startInking()
        case .ended, .interrupted:
            chordInterrupted = change == .interrupted
            guard isInking else { return }
            if chordInterrupted, cancelForMissedEscape() { return }
            if press != nil { watchRelease() } else { finishInking() }
        }
    }

    private func startInking() {
        let began = Date()
        // First, since a press reaches the app under the pointer until the tap is on.
        startTap(since: began)
        keysDown = began
        // Pressed again before the button came up, the hold goes on.
        if !isInking {
            holdUsesNote = false
            undo.undone = nil
            menusStayOpen = false
            menuLook = LiveMenus.Look()
        }
        isInking = true
        Self.gelWarmth.keep()
        escapeAfterRelease = nil
        inkings += 1
        FocusReturn.shared.sessionStarting()
        // Pressed again before the button came up: its release ends the press without ending the inking.
        releaseWatch?.invalidate()
        releaseWatch = nil
        inking = activeSurfaces()
        sharePresses()
        inking.forEach { $0.overlay.setInking(true) }
        holdVeilReady()
        keyTap?.chordBegan()
        holdKeyTap()
        hover(at: Self.pointer)
        // The cursor waits, so holding the chord on the way to a key, as in a window manager's
        // Control-Option-arrow, does not flash it. A press shows it at once.
        cursorTimer?.invalidate()
        cursorTimer = Timer.scheduledTimer(withTimeInterval: Settings.shared.data.ui.liveInkFieldDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated {
                self?.showCursorForChord()
                self?.showNoteAhead(since: began)
                self?.readyOverlay(after: 0.1)
            }
        }
        Log.write("[live-ink] inking")
    }

    /// At least a turn after the Comment cursor, which goes to the screen first. A press before then opens a field that was
    /// not shown ahead, since showing one would hold the press up.
    private func showNoteAhead(since began: Date) {
        NoteAhead.show(after: NoteAhead.earliest - Date().timeIntervalSince(began)) { [weak self] in
            guard let self, isInking, note == nil, press == nil, menusWaiting == nil else { return nil }
            return inking.first?.overlay.marks.host
        }
    }

    /// Makes the overlay of the next window that gets a mark, unless a press or the end of the hold comes first. The wait
    /// keeps it clear of what else draws then, since making one takes about 3 ms.
    func readyOverlay(after wait: TimeInterval) {
        windows.readySpare(after: wait) { [weak self, hold = inkings] in self.map { $0.isInking && $0.inkings == hold && $0.press == nil } ?? false }
    }

    /// The area under way goes. With `keepingInkAboveMenus`, pins placed over a menu stay above it, on
    /// surfaces kept at the inking level, until `pinOverMenus`; else they go onto their windows now.
    func stopInking(because reason: String, keepingInkAboveMenus: Bool = false) {
        let dropsArea = press?.press.isDrag == true
        cancelPress()
        hover(at: nil)
        isInking = false
        Self.gelWarmth.letGo()
        releaseWatch?.invalidate()
        releaseWatch = nil
        cursorTimer?.invalidate()
        chordShowsCursor = false
        letGoOfCursor()
        inking.forEach { $0.overlay.setInking(false) }
        stopTap()
        NoteAhead.hide()
        windows.dropSpare()
        veil.letGo()
        let raised = inking
        inking = []
        if keepingInkAboveMenus {
            if !overMenus.isEmpty { raised.forEach { $0.overlay.keepAboveMenus(true) } }
        } else {
            // The pin on the menu stays, without the field that waited for the menu. A field already up stays
            // on its own pin.
            if menusWaiting != nil { pins.open(notePlace?.anchor) }
            menusWaiting = nil
            pinOverMenus()
        }
        closeEmpty(fade: dropsArea ? LiveMarksLayer.removalFade : 0)
        Log.write("[live-ink] stopped: \(reason)")
    }

    /// The chord was let go: presses reach the apps again. The comment field stays as it is, on the pin
    /// this hold left it on, and words heard for no pin get their note.
    func finishInking() {
        stopInking(because: chordInterrupted ? "a key cut the chord short" : "the chord was let go", keepingInkAboveMenus: true)
        // The field opens once the menu under its pin has closed.
        guard menusWaiting == nil else { return }
        let undone = openFieldOnUndone()
        let fieldGetsItsKeysBack = note?.isShown == true && !chordInterrupted
        let opensNote = pins.open == nil ? noteHangsAtPointer || heardWordsForNoPin : holdUsesNote || fieldGetsItsKeysBack
        let overApps = opensNote ? LiveMenus.windowsOverApps() : []
        let menus = menusStayOpen ? overApps : windowsToAwait(among: overApps)
        guard menus.isEmpty || menusStayOpen else { return openNoteOnceClosed(menus) }
        pinOverMenus()
        settleInking(opensNote: opensNote, takingKeys: menus.isEmpty, listensOn: pins.open == nil && !chordInterrupted)
        putCaret(back: undone)
    }

    /// The windows over every app's that the field waits for before it takes the keys (`LiveMenus.awaited`).
    func windowsToAwait(among windows: [LiveMenus.Window]? = nil) -> [LiveMenus.Window] {
        let windows = windows ?? LiveMenus.windowsOverApps(in: self.windows.reader.onScreen())
        guard !windows.isEmpty else { return [] }
        let pins = ink.flatMap { [$0.shapeExtent, $0.askedExtent()].compactMap { $0 } }
        let awaited = LiveMenus.awaited(windows, withoutMenu: menuLook?.withoutMenu ?? [], over: pins)
        if awaited.count < windows.count {
            Log.write("[live-ink] windows without a menu passed over count=\(windows.count - awaited.count)")
        }
        return awaited
    }

    /// Closes `menus` (`LiveMenus`), and then opens the comment field: a menu still open would take its
    /// keys. The menus wait until the picture that shows them is captured. When one does not close, the
    /// field opens without the keys. A pin placed meanwhile starts the wait again.
    func openNoteOnceClosed(_ menus: [LiveMenus.Window]) {
        let wait = MenusWait(isForPin: pins.open != nil, noteWasUp: note != nil)
        menusWaiting = wait
        menusStayOpen = false
        if let glance = prepared?.glance {
            Task { @MainActor [weak self] in
                _ = await glance.value
                self?.closeMenus(menus, after: wait)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.revealLimit) { [weak self] in self?.closeMenus(menus, after: wait) }
    }

    private func closeMenus(_ menus: [LiveMenus.Window], after wait: MenusWait) {
        guard menusWaiting === wait, !wait.isClosing else { return }
        // The press under way may place a pin on the menu.
        guard press == nil else {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in self?.closeMenus(menus, after: wait) }
            return
        }
        wait.isClosing = true
        LiveMenus.close(menus) { [weak self] closed in
            guard let self, self.menusWaiting === wait else { return }
            self.menusWaiting = nil
            self.pinOverMenus()
            guard self.isOn else { return }
            guard self.mayInk() else {
                self.pins.open(self.notePlace?.anchor)
                return Log.write("[live-ink] no note: the stack or the annotator came up")
            }
            // A note asked from or closed while the menus closed stays closed, and so does one whose pin went.
            let opensForWords = !wait.isForPin && !wait.noteWasUp
            let opensNote = self.pins.open != nil || self.note != nil || opensForWords
            guard self.isInking else { return self.settleInking(opensNote: opensNote, takingKeys: closed) }
            if opensNote { self.showNote(takingKeys: closed) }
        }
    }

    /// The field goes to `pins.open` once a menu has closed, and is on another pin or on none until then.
    var pinWaitsForMenu: Bool { menusWaiting != nil && pins.open != nil && pins.open != notePlace?.anchor }

    /// Esc while a pin waits for a menu: the menu stays open, the field stays where it is, and the pin goes when
    /// it has no words.
    func dropWaitingPin() {
        menusWaiting = nil
        menusStayOpen = true
        if let open = pins.open { rememberOwedWords(on: [open]) }
        let gone = pins.closeField()
        pins.open(notePlace?.anchor)
        drop(gone.map { [$0] } ?? [])
        pinOverMenus()
        showReturn()
        // Letting the chord go left the rest to the menu's closing.
        if !isInking { settleInking(opensNote: false) }
    }

    /// The menus closing before the comment field opens.
    final class MenusWait {
        /// The field opens on a pin, rather than for words heard for none.
        let isForPin: Bool
        let noteWasUp: Bool
        var isClosing = false

        init(isForPin: Bool, noteWasUp: Bool) {
            self.isForPin = isForPin
            self.noteWasUp = noteWasUp
        }
    }

    /// Opens the note, with the keys unless `takingKeys` is false, and hands the keys back
    /// to the app the person was in when it does not take them.
    /// With `listensOn`, listening runs its tail even when no note opens.
    func settleInking(opensNote: Bool, takingKeys: Bool = true, listensOn: Bool = false) {
        let noteHasKeys = opensNote && showNote(takingKeys: takingKeys)
        keepNoteWithItsInk()
        if opensNote || holdUsesNote { keepEscapeAfterRelease() }
        listenOnceLetGo(keepingTail: listensOn)
        if !noteHasKeys, note?.hasKeys != true { FocusReturn.shared.restore(reason: "live ink inking") }
    }

    /// The chord was let go during a press. The press keeps going to its release, and inking ends with
    /// it. A release that never comes is read from the button's own state, as the flight layer's
    /// `watchRelease` does, and the press ends with the points it has.
    private func watchRelease() {
        releaseWatch?.invalidate()
        releaseWatch = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !LiveInkTap.isButtonDown else { return }
                self.releaseWatch?.invalidate()
                self.releaseWatch = nil
                self.released()
                self.finishInking()
            }
        }
    }
}
