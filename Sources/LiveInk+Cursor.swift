import AppKit

// MARK: The pointer

extension LiveInk {
    /// The Comment cursor's delay passed, or a press came first: the pointer changes, and listening starts. A press's
    /// comment brings a marker of its own, so the pointer has none then.
    func showCursorForChord(forPress: Bool = false) {
        cursorTimer?.invalidate()
        guard !chordShowsCursor else { return }
        chordShowsCursor = true
        holdCursor(withMarker: !(forPress && Self.liftsMarker))
        // Not before the cursor, so a chord on its way to a shortcut ends no tour, captures nothing and
        // says nothing. Screen Recording is what a note reads the window with, so say so before any ink.
        letGoOfFocus(because: "ink")
        InkBackdrop.shared.refresh()
        if !ScreenRecording.granted {
            let pointer = Self.pointer
            (inking.first { $0.overlay.globalFrame.contains(pointer) } ?? inking.first)?.overlay.showNotice(Self.screenRecordingNotice, at: pointer)
        }
        // The notice goes to the screen first, so making the recognizer on this thread never holds it back.
        CATransaction.flush()
        listen()
    }

    /// Holds the pointer as the annotator's Comment cursor while the tap takes the presses that place pins.
    func holdCursor(withMarker hasMarker: Bool = true) {
        guard isInking, inking.contains(where: { $0.overlay.tapTakesPresses }) else { return }
        let color = Settings.shared.data.ui.pinStyle.personColor
        if !cursor.isHeld { cursor.marker = PointerMarkerGrowth(share: hasMarker ? 1 : 0) }
        cursor.hold { [weak self] in
            guard let self else { return .arrow }
            cursor.marker.step(isAway: press?.marker == .onScreen || PinLift.isOneGrowing, at: CACurrentMediaTime(), settling: Settings.shared.motionUI.pinBloomDuration)
            return cursorOverNotes ?? EditorView.commentCursor(color, share: cursor.marker.share)
        }
    }

    func letGoOfCursor() {
        cursor.letGo(to: cursorOverNotes ?? .arrow)
    }

    /// The cursor where a press starts no pin (`pressed(at:)`): a text cursor over the comment field's words, and an
    /// arrow over the rest of its note, the sessions an `@` lists and a reply. Nil anywhere else, and through a press.
    private var cursorOverNotes: NSCursor? {
        guard press == nil else { return nil }
        let point = Self.pointer
        if let note, note.isShown {
            if note.hasList(at: point) { return .arrow }
            if note.globalFrame?.contains(point) == true { return note.tagFrame?.contains(point) == true ? .iBeam : .arrow }
        }
        return shownReplies().values.contains { $0.note.contains(point) } ? .arrow : nil
    }
}
