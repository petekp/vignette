import AppKit

// MARK: The key that undoes a change to a comment

extension LiveInk {
    /// Holds Z with the chord exactly while the chord is held, no field is open, or its comment's box is selected and was moved last, and there is a change to a comment to
    /// take back, so with nothing to take back it is the frontmost app's. The main run loop asks before each wait
    /// (`followChanges`).
    func holdUndo() {
        let isFree = note == nil || (boxes.selected != nil && undo.history.endsInMove(inSight: undoSight))
        let mayUndo = isInking && press == nil && isFree && menusWaiting == nil && Self.undoKeyIsFree && undo.history.hasStep(inSight: undoSight)
        let chordFlags = Settings.shared.data.liveInkChordChoice.flags
        let wanted = mayUndo || undo.repeats != nil ? HotKeySpec.carbonModifiers(chordFlags) : nil
        guard wanted != undo.key?.modifiers else { return }
        let code = undo.key?.code ?? Self.undoKeyCode()
        undo.key = wanted.map { modifiers in
            (HotKey(keyCode: code, modifiers: modifiers) { [weak self] in self?.undoPressed() }, modifiers, code)
        }
        chord?.undoKeyCode = undo.key?.code
    }

    /// VoiceOver has commands of its own on Control-Option, so while it runs Z is left to it.
    static var undoKeyIsFree: Bool { !NSWorkspace.shared.isVoiceOverEnabled }

    private func undoPressed() {
        guard undo.repeats == nil else { return }
        swallowUndoRepeats()
        undoLastChange()
    }

    /// Until the Z comes up its repeats undo nothing more, reach no app or field and do not end the hold. The chord can be
    /// let go before the Z, one modifier at a time, so Z is held with each part of the chord and alone from the press on:
    /// a hotkey that followed the modifiers would come a repeat or two late.
    private func swallowUndoRepeats() {
        guard let (_, modifiers, code) = undo.key else { return }
        chord?.ignoreKeysUntilNow()
        let watch = Timer.scheduledTimer(withTimeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self else { return }
                if self.isInking { self.chord?.ignoreKeysUntilNow() }
                guard !CGEventSource.keyState(.hidSystemState, key: CGKeyCode(code)) else { return }
                self.undo.repeats?.watch.invalidate()
                self.undo.repeats = nil
            }
        }
        let parts = (0..<modifiers).filter { $0 & modifiers == $0 }
        undo.repeats = (watch, parts.map { HotKey(keyCode: code, modifiers: $0) {} })
    }

    /// The key that types z with Command in the keyboard layout in use, as Command-Z is in other apps.
    private static func undoKeyCode() -> UInt32 {
        let ansiZ: UInt32 = 6
        return (0..<128).first { code in
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: true) else { return false }
            event.modifierFlags = .command
            guard let key = NSEvent(cgEvent: event), key.type == .keyDown else { return false }
            return key.characters?.lowercased() == "z"
        } ?? ansiZ
    }
}
