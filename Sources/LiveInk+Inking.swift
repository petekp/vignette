import AppKit

// MARK: Inking

extension LiveInk {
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
            // The note stays, and ink drawn now is its ink too.
            chordInterrupted = false
            listening?.pressedAgain()
            startInking()
        case .ended, .interrupted:
            chordInterrupted = change == .interrupted
            guard isInking else { return }
            if chordInterrupted, cancelForMissedEscape() { return }
            if inking.contains(where: \.overlay.isTracking) { watchRelease() } else { finishInking() }
        }
    }

    private func startInking() {
        let began = Date()
        keysDown = began
        // Pressed again before the button came up, the hold goes on with its pending ink.
        if !isInking { hold = LiveInkHold() }
        isInking = true
        noteBeforeHold = note.map { ($0, $0.content.field.stringValue, notePlace) }
        escapeAfterRelease = nil
        inkings += 1
        FocusReturn.shared.sessionStarting()
        drewWhileInking = false
        // Pressed again before the button came up: the stroke now ends without ending the inking.
        releaseWatch?.invalidate()
        releaseWatch = nil
        inking = activeSurfaces()
        inking.forEach { $0.overlay.setInking(true) }
        startTap(since: began)
        let mouse = NSEvent.mouseLocation
        hover(at: CGPoint(x: mouse.x, y: StateReport.primaryHeight - mouse.y))
        // The field waits, so holding the chord on the way to a key, as in a window manager's
        // Control-Option-arrow, does not flash it. A press shows it at once.
        fieldTimer?.invalidate()
        fieldTimer = Timer.scheduledTimer(withTimeInterval: Settings.shared.data.ui.liveInkFieldDelay, repeats: false) { [weak self] _ in
            MainActor.assumeIsolated { self?.showFieldForChord() }
        }
        Log.write("[live-ink] inking")
    }

    /// The pending ink goes back (`takeBackHeldInk`). With `keepingInkAboveMenus`, ink drawn over a
    /// menu stays above it, on surfaces kept at the inking level, until `pinOverMenus`; else it goes onto
    /// its windows now.
    func stopInking(because reason: String, keepingInkAboveMenus: Bool = false) {
        let tookBack = takeBackHeldInk()
        hover(at: nil)
        isInking = false
        releaseWatch?.invalidate()
        releaseWatch = nil
        fieldTimer?.invalidate()
        chordShowsField = false
        holdField()
        stopTap()
        // Every screen's part of a stroke under way fades before any screen hides its pen.
        inking.forEach { $0.overlay.fadePen() }
        inking.forEach { $0.overlay.setInking(false) }
        let raised = inking
        inking = []
        if keepingInkAboveMenus, !overMenus.isEmpty {
            raised.forEach { $0.overlay.keepAboveMenus(true) }
        } else {
            pinOverMenus()
        }
        closeEmpty(fade: tookBack ? LiveMarksLayer.removalFade : 0)
        Log.write("[live-ink] stopped: \(reason)")
    }

    func strokeMoved(_ points: [CGPoint]) {
        if let last = points.last { showFieldForChord(); noteMayMove(from: last) }
        if let first = points.first, strokeBegan == nil {
            pressedWhileHolding()
            strokeBegan = Date()
            strokeScreenDiagonal = Self.screenDiagonal(at: first)
        }
        // A press that moves is drawing, not tapping.
        if let first = points.first, let last = points.last, hypot(last.x - first.x, last.y - first.y) > 4 {
            hover(at: nil)
            prepareResponderForStroke()
        }
        let ui = Settings.shared.data.ui
        let longest = longestLine(for: points, ui: ui)
        let markStyle = ui.markStyle
        inking.forEach { $0.overlay.showPen(points, longest: longest, markStyle: markStyle) }
    }

    func strokeEnded(_ points: [CGPoint], on surface: Surface) {
        take(InkHand.trailing(points, length: longestLine(for: points, ui: Settings.shared.data.ui)), on: surface, among: inking)
        liftedWhileHolding()
        strokeBegan = nil
        strokeScreenDiagonal = nil
        // The mark the preview was on has gone, or a stroke was drawn; the next move shows it again.
        hover(at: nil)
        if releaseWatch != nil { finishInking() }
    }

    /// The chord was let go: inking stops, the pending ink goes back, and the ink that joined the note
    /// in this hold or before it gets its note, with the keys. Words heard for ink that went back go with
    /// it, since they waited for its note. A chord cut short by a key, as a shortcut's start, commits the
    /// pending ink instead, and gives the note the keys only when ink was drawn.
    ///
    /// A menu still open would take the note's keys, so it is closed first (`LiveMenus`), once the
    /// picture of the ink drawn on it is captured, and the note opens after. When it does not close, the
    /// note opens without the keys.
    private func finishInking() {
        if chordInterrupted { commitHeldInk(finishing: Self.fillFinish) }
        let tookBack = !hold.pending.isEmpty
        stopInking(because: chordInterrupted ? "a key cut the chord short" : "the chord was let go", keepingInkAboveMenus: true)
        if tookBack, note == nil { stopListening() }
        let opensNote = newInk.isEmpty ? noteHangsAtPointer || heardWords
            : drewWhileInking || listening != nil || heardBeforeNote != nil || !chordInterrupted
        drewWhileInking = false
        let menus = opensNote ? LiveMenus.open() : []
        guard !menus.isEmpty else {
            pinOverMenus()
            return settleInking(opensNote: opensNote, listensOn: newInk.isEmpty && !chordInterrupted)
        }
        let inking = inkings
        menusWaiting = (inking, note != nil)
        // The glance comes once the window is captured, the menu with it.
        if let glance = prepared?.glance {
            Task { @MainActor [weak self] in
                _ = await glance.value
                self?.closeMenus(menus, after: inking)
            }
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.revealLimit) { [weak self] in self?.closeMenus(menus, after: inking) }
    }


    private func closeMenus(_ menus: [LiveMenus.Window], after inking: Int) {
        guard let waiting = menusWaiting, waiting.inking == inking, inkings == inking, !isInking else { return }
        menusWaiting = nil
        LiveMenus.close(menus) { [weak self] closed in
            // Inking again keeps the ink above the menus, and its end pins it.
            guard let self, self.inkings == inking, !self.isInking else { return }
            self.pinOverMenus()
            guard self.isOn else { return }
            guard self.mayInk() else { return Log.write("[live-ink] no note: the stack or the annotator came up") }
            // A note asked from or closed while the menus closed stays closed.
            self.settleInking(opensNote: !waiting.noteWasUp || self.note != nil, takingKeys: closed)
        }
    }

    /// Opens the note on the new ink, with the keys unless `takingKeys` is false, and hands the keys back
    /// to the app the person was in when it does not take them.
    /// With `listensOn`, listening runs its tail even when no note opens.
    func settleInking(opensNote: Bool, takingKeys: Bool = true, listensOn: Bool = false) {
        let noteHasKeys = opensNote && showNote(takingKeys: takingKeys)
        keepNoteWithItsInk()
        if opensNote { keepEscapeAfterRelease() }
        listenOnceLetGo(keepingTail: listensOn)
        if !noteHasKeys { FocusReturn.shared.restore(reason: "live ink inking") }
    }

    /// The chord was let go during a stroke. The stroke keeps going to its release, and inking ends
    /// with it. A release that never reaches the overlay is read from the button's own state, as the
    /// flight layer's `watchRelease` does, and the stroke ends with the points it has.
    private func watchRelease() {
        releaseWatch?.invalidate()
        releaseWatch = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, !LiveInkTap.isButtonDown else { return }
                self.releaseWatch?.invalidate()
                self.releaseWatch = nil
                self.inking.forEach { $0.overlay.endStroke() }
                self.finishInking()
            }
        }
    }
}
