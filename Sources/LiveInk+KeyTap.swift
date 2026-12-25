import AppKit

// MARK: The keys

extension LiveInk {
    /// Keeps the key tap on while it is needed, says whether the note's field takes the keys, and places the keys
    /// that waited for it. The main run loop asks before each wait, after `holdEscape`; so do a press and the note
    /// as it takes the keys. A tap macOS turned off, or whose hold Esc cancelled, stays off until the chord is
    /// pressed again.
    ///
    /// The field takes keys typed under the chord once this hold has placed or opened a pin, or the person pressed
    /// on the note: until then a key pressed with the chord is a shortcut's, as a window manager's
    /// Control-Option-arrow is.
    func holdKeyTap() {
        let isFieldsHold = holdUsesNote || keyTap?.fieldTakesKeys == true
        let fieldTakesKeys = noteHasTheKeys && isFieldsHold && chord?.isAnyDown == true && keyTap?.isOver != true
        let isWanted = !keyTapEnded && (isInking || fieldTakesKeys || keyTap?.isWaiting == true)
        if isWanted, keyTap == nil { startKeyTap() }
        guard let keyTap else { return }
        guard isWanted else {
            if keyTap.isOver { keyTapEnded = true }
            return letGoOfKeyTap(because: "the note let go of the keys, or the chord was let go")
        }
        keyTap.setEscapeKeepsChord(escapeKey.map { $0.modifiers != 0 } ?? false)
        giveFieldKeys(fieldTakesKeys, because: "the note let go of the keys, or the chord was let go")
        chord?.shiftMayJoin = fieldTakesKeys || keyTap.isWaiting
        placeWaitingKeys()
    }

    /// The note's window, or the list of targets opened from it, has the keys.
    private var noteHasTheKeys: Bool {
        note.map { $0.menuOpen || $0.hasKeys && NSApp.keyWindow === $0.content.window } ?? false
    }

    private func startKeyTap() {
        keyTap = LiveKeyTap.start(chord: Settings.shared.data.liveInkChordChoice.flags) { [weak self] in
            self?.chord?.cutShort()
        } ended: { [weak self] reason in
            self?.keyTapEnded = true
            self?.letGoOfKeyTap(because: reason)
        }
        guard let keyTap else {
            keyTapEnded = true
            return Log.write("[live-ink] macOS refused the key tap: a key ends the hold")
        }
        chord?.lastFieldKey = { [weak keyTap] in keyTap?.lastKey ?? 0 }
    }

    /// Whether a key typed under the chord is the field's from now on.
    func giveFieldKeys(_ takes: Bool, because reason: String) {
        guard let keyTap, keyTap.fieldTakesKeys != takes else { return }
        keyTap.fieldTakesKeys = takes
        chord?.shiftMayJoin = takes || keyTap.isWaiting
        Log.write(takes ? "[live-ink] key tap on: the note takes what is typed under the chord" : "[live-ink] key tap off: \(reason)")
    }

    private func letGoOfKeyTap(because reason: String) {
        guard let keyTap else { return }
        giveFieldKeys(false, because: reason)
        chord?.lastFieldKey = nil
        chord?.shiftMayJoin = false
        keyTap.stop()
        self.keyTap = nil
    }

    // MARK: Keys typed before the field has them

    /// The button went down: `press` is its number when the pointer's tap took it, and the keys already wait.
    func keysWait(for number: Int?) {
        // The release of the press before never came.
        if press != nil { released() }
        placeKeysOfEarlierPress()
        guard let number = number ?? LiveKeyTap.keysWait() else { return }
        // A list those keys opened may have been up since, and a later press been heard of.
        if let keyTap { keyTap.heardPress = max(keyTap.heardPress, number) }
        chord?.shiftMayJoin = true
    }

    /// Another press comes while keys wait for the field of the one before: they go to that one's pin first.
    private func placeKeysOfEarlierPress() {
        guard let keyTap, keyTap.hasKeysToPlace else { return }
        if menusWaiting != nil {
            if let pin = pins.open { writeWaitingKeys(on: pin) }
        } else if noteHasTheKeys {
            typeWaitingKeys()
        } else {
            placeWaitingKeys()
        }
    }

    /// Adds what the waiting keys type to pin `id`'s words, since its field cannot take keys now. The ones no field
    /// has a use for go back.
    private func writeWaitingKeys(on id: Mark.ID) {
        guard let keyTap else { return }
        let (keys, others) = WaitingKey.split(keyTap.endWait())
        keyTap.giveBack(others)
        guard !keys.isEmpty else { return }
        let noteOnPin = notePlace?.anchor == id ? note : nil
        let words = WaitingKey.words(noteOnPin?.content.field.stringValue ?? pins.entry(id)?.words ?? "", thenTyping: keys)
        pins.type(words, on: id)
        if let noteOnPin {
            noteOnPin.put(words)
            typedInNote()
        }
        Log.write("[live-ink] \(keys.count) key events went into the words of a pin whose field could not take them")
    }

    /// Sends the keys that wait to the field once it has the keys, or back to the app in front, as they were
    /// pressed, when no field is to come. With one to come they wait on, up to `WaitingKeys.limit`. A menu that did
    /// not close would take the keys, so they go into the words of the comment open under it.
    private func placeWaitingKeys() {
        guard let keyTap, keyTap.hasKeysToPlace, !fieldIsComing else { return }
        if noteHasTheKeys {
            // Out of the run loop's observer, which would not run again in the list of targets a key may open.
            RunLoop.main.perform(inModes: [.common]) { [weak self] in MainActor.assumeIsolated { self?.typeWaitingKeys() } }
            CFRunLoopWakeUp(CFRunLoopGetMain())
        } else if let pin = pins.open, notePlace?.anchor == pin, !LiveMenus.open().isEmpty {
            writeWaitingKeys(on: pin)
        } else {
            let count = keyTap.giveBackWaitingKeys()
            guard count > 0 else { return }
            Log.write("[live-ink] \(count) key events went back to the app in front: the press opened no field")
            chord?.cutShort()
        }
    }

    /// A press is under way, or the field opens once a menu has closed.
    private var fieldIsComing: Bool { press != nil || menusWaiting != nil }

    /// Types the keys that waited into the field, one at a time, since a key such as Return may close it.
    func typeWaitingKeys() {
        var typed = 0, returned = 0
        var givenBack: Set<UInt16> = []
        while !fieldIsComing, noteHasTheKeys, let note, let keyTap, let key = keyTap.nextKey() {
            guard let event = key.forField else { continue }
            let isReleaseOfGivenBack = !key.isDown && givenBack.remove(event.keyCode) != nil
            guard isReleaseOfGivenBack || !note.take(event) else {
                typed += 1
                continue
            }
            keyTap.giveBack([key])
            returned += 1
            if key.isDown { givenBack.insert(event.keyCode) }
        }
        if typed > 0 { Log.write("[live-ink] the note took \(typed) key events typed before it had the keys") }
        if returned > 0 { Log.write("[live-ink] \(returned) key events the note has no use for went back") }
    }

    /// Esc took back the press or the pin these keys were typed for, so they go with it. With `everyPress`, so do
    /// the keys of a press the main thread has not heard of yet.
    func dropWaitingKeys(everyPress: Bool) {
        guard let dropped = keyTap?.endWait(everyPress: everyPress), !dropped.isEmpty else { return }
        Log.write("[live-ink] esc dropped \(dropped.count) key events typed before the note had the keys")
    }
}
