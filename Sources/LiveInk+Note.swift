import AppKit

// MARK: The note

extension LiveInk {
    /// Where the field hangs from the pin on `mark`, clear of the other pins, the answers and the cards in
    /// Vignette's own stack.
    func firstPlace(beside mark: Mark) -> PopoverPlace? {
        guard let extent = mark.shapeExtent else { return nil }
        var scene = scene(frame: extent, page: nil, text: [])
        scene.notes += cardFrames?() ?? []
        return LiveAnswerLayout.fieldHang(LiveNotePopover.placementSize, for: mark, style: Settings.shared.data.ui.markStyle.pin, scene: scene)
    }

    /// The note hangs by the pointer: it opened on the voice before any pin, and no pin has been
    /// placed for it since.
    var noteHangsAtPointer: Bool { note != nil && notePlace != nil && notePlace?.anchor == nil }

    /// Opens the field on the pin `pins.open` names, with its words and with the keys unless `takingKeys` is
    /// false, or by the pointer with none. A field up already moves there and keeps its target. Words
    /// in a note by the pointer become the pin's. Answers whether the field took the keys.
    @discardableResult
    func showNote(takingKeys: Bool = true) -> Bool {
        defer { holdKeyTap() }
        let mark = pins.open.flatMap { id in marks.first { $0.id == id } }
        guard pins.open == nil || mark != nil, let first = mark.map(firstPlace(beside:)) ?? pointerNotePlace() else { return false }
        if let note {
            if let mark, notePlace?.anchor != mark.id {
                let byThePointer = noteHangsAtPointer
                fieldLeavesPin()
                hang(note, from: mark, at: first, takingKeys: takingKeys)
                showWords(of: mark.id, in: note, keeping: byThePointer)
                learnWindow(under: mark, for: note)
                Log.write("[live-ink] note moved to pin \(pins.entry(mark.id)?.number ?? 0)")
            }
            guard takingKeys else { return false }
            // Taking the keys back lists the targets again (`onKeysBack`).
            note.takeKeys()
            return true
        }
        holdUsesNote = true
        let offered = lastTarget?.target ?? .responder(noteAgent)
        let listing = listingForNote()
        let panel = LiveNotePopover(at: first, target: offered, facts: noteFacts(), offering: (responders.offers, responders.conversing),
                                    sessions: listing.candidates ?? .init(destinations: [], complete: false, fresh: false))
        listing.note = panel
        panel.speechProblem = speechProblem
        if !responders.unable.isEmpty { checkResponder(responders.unable) }
        // Words by the pointer ask about the window under the point the note hangs from.
        panel.mayAsk = { [weak self] in self.map { !$0.asks.noteInk.isEmpty || $0.noteHangsAtPointer } ?? false }
        panel.onReturn = { [weak self] command in self?.pressReturn(command: command) }
        panel.onAsk = { [weak self, weak panel] words, target, title in
            guard let self else { return }
            let byThePointer = self.noteHangsAtPointer
            // A note by the pointer with no words has nothing to ask, and only closes.
            let pointer = byThePointer ? self.notePlace.map(LiveNotePopover.pointer(hungFrom:)) : nil
            self.stopListeningInField()
            self.letGoOfNotePanel()
            self.lastTarget = LiveNotePopover.Sent(target: target, at: Date(), passedOver: panel?.choice.passedOver(by: target))
            let session = target.session.map { (destination: $0, title: title) }
            let note = panel.flatMap { panel in panel.shownPlace.map { (panel: panel, place: $0, tag: panel.tagFrame) } }
            if !(byThePointer && words.isEmpty),
               case .failure = self.ask(words, to: target.agent, sendingTo: session, from: note, at: pointer) { panel?.close() }
            if byThePointer { self.closeEmpty(fade: LiveMarksLayer.removalFade) }
        }
        panel.onKeysBack = { [weak self, weak panel] in
            guard let self, let panel else { return }
            self.refreshTargets(of: panel)
        }
        panel.onKeysLeaving = { [weak self] in self?.giveFieldKeys(false, because: "the note let go of the keys") }
        panel.onKeysTaken = { [weak self] in self?.endEscapeAfterRelease(because: "a window outside Vignette took the keys") }
        // The list needs the pointer, which inking holds, so it ends the hold as a key does.
        panel.onTargetsOpening = { [weak self] in self?.chord?.cutShort() }
        panel.onEscape = { [weak self] in self?.escape() }
        panel.onTyped = { [weak self] in self?.typedInNote() }
        panel.onPicked = { [weak self] in self?.pickedInNote() }
        followTrash(of: panel)
        note = panel
        hang(panel, from: mark, at: first, takingKeys: takingKeys)
        panel.reveal()
        if let mark { learnWindow(under: mark, for: panel) }
        if let mark { showWords(of: mark.id, in: panel) } else { listen(into: panel) }
        let why = mark == nil && isInking ? "the first word was heard" : "a menu is still open"
        Log.write("[live-ink] note open\(mark == nil ? " by the pointer" : "")\(takingKeys ? "" : " without the keys: " + why)")
        return panel.hasKeys
    }

    /// Shows pin `id`'s words in the field that just came to it, and what is said goes there from now, unless
    /// it has words already. With `keeping`, the field's own words, from by the pointer, become the pin's, after any it
    /// has already.
    func showWords(of id: Mark.ID, in panel: LiveNotePopover, keeping: Bool = false) {
        let pinWords = pins.entry(id)?.words ?? "", pinHasWords = pins.entry(id)?.hasWords == true
        let words = panel.content.field.stringValue
        let fieldHasWords = !words.allSatisfy(\.isWhitespace)
        if keeping, pinHasWords, fieldHasWords {
            let both = "\(pinWords) \(words)"
            pins.type(both, on: id)
            panel.dropWaveform()
            panel.put(both)
            typedOver = true
        } else if keeping, !pinHasWords {
            if typedOver {
                pins.type(words, on: id)
            } else {
                pins.takeSpeech(on: id)
                pins.write(words, on: id)
            }
        } else {
            panel.dropWaveform()
            panel.put(pinWords)
            typedOver = pinHasWords
        }
        turnSpeech(to: id, at: turnedAt)
        // What was said since the press went to the pin the field was on until now.
        if listenings.contains(where: { !$0.words.isEmpty }) { showHeard() }
        listen(into: panel)
        showReturn()
    }

    /// Says on the field's button what Return does now.
    func showReturn() { note?.content.returnDoes = pins.button(waiting: waitingPins) }

    /// The sessions this hold listed, or else a new list of them, whose later answers go to the listing's note.
    private func listingForNote() -> LiveInkHoldListing {
        if let listing, listing.hold == inkings { return listing }
        let listing = LiveInkHoldListing(hold: inkings)
        listSessions? { _ = listing.answer($0) }
        return listing
    }

    /// Lists the sessions for the note's target again, so one started since shows up. A target the
    /// person picked by hand stays (`DestinationChoice`).
    func refreshTargets(of panel: LiveNotePopover) {
        listSessions? { [weak panel] candidates in panel?.setSessions(candidates) }
    }

    /// Hangs the note from `mark`, or by the pointer with none, at `place`. A note hung the first time
    /// opens with the keys when `takingKeys`.
    func hang(_ panel: LiveNotePopover, from mark: Mark?, at place: PopoverPlace, takingKeys: Bool = true) {
        var place = place
        place.anchor = mark?.id
        notePlace = place
        panel.content.trash.cameUp(under: NSEvent.mouseLocation)
        panel.content.showTrash(mark != nil, over: panel.revealed ? NoteContent.resize * Settings.shared.motionScale : 0)
        hangNote(takingKeys: takingKeys)
        fieldHung(at: place)
    }

    /// Hands the note to the overlays: the one that draws the mark it hangs from, its window's or its
    /// home screen's, hangs it, and every other lets go of it. A note by the pointer hangs from the
    /// screen's surface under its place, which stays up while it holds the note.
    func hangNote(takingKeys: Bool = true) {
        let anchor = notePlace?.anchor
        let holder: Surface?
        if let place = notePlace, anchor == nil, note != nil {
            let spot = CGPoint(x: place.at.midX, y: place.at.midY)
            let onScreen = { (surface: Surface) in surface.overlay.isOnActiveSpace && surface.overlay.globalFrame.contains(spot) }
            holder = surfaces.first(where: onScreen) ?? activeSurfaces().first(where: onScreen)
        } else {
            let drawing = surfaces.filter { $0.marks.contains { $0.id == anchor } }
            let mark = drawing.first?.marks.first { $0.id == anchor }
            holder = mark.flatMap { home(of: $0, among: drawing) }
        }
        for surface in surfaces {
            surface.overlay.marks.hang(surface === holder ? note : nil, place: notePlace, takingKeys: takingKeys)
        }
        windows.hang(anchor == nil ? nil : note, place: notePlace, takingKeys: takingKeys)
    }

    /// The field goes once the pin it was on has gone and none takes its place. A note by the pointer has
    /// no pin yet, and stays.
    func keepNoteWithItsInk() {
        guard note != nil, !noteHangsAtPointer, pins.open == nil else { return }
        closeNote()
        Log.write("[live-ink] note closed: its pin is gone")
    }

    /// The note is no longer this one's to place: it was asked in, and hands over or fades where it is.
    func letGoOfNotePanel() {
        if let pin = notePlace?.anchor { veil.lift(from: [pin], because: "the field closed") }
        endListeningAfterPick()
        returnForWords = nil
        listenings.forEach { $0.isAfterReturn = false }
        note = nil
        notePlace = nil
        hangNote()
    }

    func closeNote() {
        let closing = note
        let byThePointer = noteHangsAtPointer
        letGoOfNotePanel()
        closing?.dismiss()
        // The surface it hung from may hold nothing else now; it closes once the note has faded.
        if byThePointer { closeEmpty(fade: LiveMarksLayer.removalFade) }
    }

    /// Esc in the field: it closes, and a pin without words goes with it. While the chord is held, what is
    /// said next waits for the next pin.
    func closeField() {
        keepWords()
        let isOnPin = pins.open != nil
        if let open = pins.open { rememberOwedWords(on: [open]) }
        let gone = pins.closeField()
        if isOnPin { stopListeningInField() } else { stopListening() }
        closeNote()
        drop(gone.map { [$0] } ?? [])
        closeEmpty(fade: LiveMarksLayer.removalFade)
    }

    /// The stack or the annotator is coming up under the raised overlays: inking stops, the area
    /// being drawn goes, and the chord must be pressed again to ink. The note hides, with its words,
    /// until they are gone (`bringNoteBack`); a note by the pointer closes.
    func standAside() {
        // A note by the pointer has no pin to come back with, and would come back without the keys.
        if noteHangsAtPointer { closeNote() }
        if let note, !note.standsAside {
            note.standAside(true)
            Log.write("[live-ink] note hidden: the stack or the annotator is up")
        }
        veil.lift(because: "the stack or the annotator is up")
        stopListening()
        guard isInking else { return }
        stopInking(because: "the stack or the annotator is up")
    }

    /// The note hidden by `standAside` shows again, without the keys, once the stack and the annotator
    /// are gone. The main run loop asks before each wait, as it does `holdEscape`, so the note follows
    /// whatever closed them.
    func bringNoteBack() {
        guard let note, note.standsAside, mayInk() else { return }
        note.standAside(false)
        Log.write("[live-ink] note back: the screen is free")
    }

    // MARK: By the pointer

    /// Where a note by the pointer hangs now, on the screen the pointer is on, keeping `edge` when it
    /// fits there.
    func pointerNotePlace(at pointer: CGPoint? = nil, keeping edge: PopoverPlace.Edge? = nil) -> PopoverPlace? {
        let pointer = pointer ?? Self.pointer
        let appKit = NSPoint(x: pointer.x, y: StateReport.primaryHeight - pointer.y)
        guard let screen = NSScreen.screens.first(where: { NSMouseInRect(appKit, $0.frame, false) }) ?? NSScreen.main else { return nil }
        return LiveNotePopover.pointerPlace(LiveNotePopover.placementSize, at: pointer, clearance: Settings.shared.data.ui.liveInkNoteClearance,
                                            screen: StateReport.flipped(screen.visibleFrame), keeping: edge)
    }

    /// The first word was heard while the chord is held and no note is up: the note opens by the
    /// pointer, without the keys, so the words show as they are said. A menu still open waits for the
    /// release, which closes it first. A window not known to hold no menu, such as a tooltip that came up during
    /// the hold, is looked at again, so the next words can open the note.
    func showNoteOnTheVoice() {
        guard note == nil, pins.open == nil, isInking, isListening, releaseWatch == nil else { return }
        let mayBeMenus = LiveMenus.awaited(LiveMenus.windowsOverApps(), withoutMenu: menuLook?.withoutMenu ?? [], over: [])
        guard mayBeMenus.isEmpty else {
            menuLook = LiveMenus.Look()
            return
        }
        showNote(takingKeys: false)
    }

    /// The pointer moved to `pointer` while the chord is held. A note by the pointer
    /// that it comes near moves out of its way, on a spring, so it never sits where the person is
    /// about to place a pin.
    func noteMayMove(from pointer: CGPoint) {
        guard isInking, noteHangsAtPointer, let note, let place = notePlace else { return }
        let clearance = Settings.shared.data.ui.liveInkNoteClearance
        guard LiveNotePopover.pointer(pointer, crowds: note.globalFrame ?? place.body, clearance: clearance),
              let moved = pointerNotePlace(at: pointer, keeping: place.edge) else { return }
        hang(note, from: nil, at: moved, takingKeys: false)
    }
}
