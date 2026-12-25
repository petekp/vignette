import AppKit

/// What becomes of each key typed while the note's field has the keys and a modifier of live ink's chord is
/// still down: it goes on without the chord's modifiers, so the field gets the letter and not the start of
/// a shortcut. Before the field has the keys, the key waits for it (`WaitingKeys`).
struct FieldKeys {
    /// How long the keyboard must read as let go before a release no event told of counts.
    static let releaseWait: TimeInterval = 1
    private static let tabKey: UInt32 = 48

    private let chord: NSEvent.ModifierFlags
    /// The chord was let go: every key is left alone from then on.
    private(set) var isOver = false
    /// The hotkey that cancels the hold (`LiveInk.holdEscape`) takes Esc with the whole chord, not Esc alone.
    var escapeKeepsChord = true
    private var readUpSince: TimeInterval?

    init(chord: NSEvent.ModifierFlags) {
        self.chord = chord.intersection(HeldChord.modifiers)
    }

    /// The flags a key pressed, repeated or let go with `flags` goes on with, or nil to leave it alone.
    /// Shift stays, for a capital, unless it is one of the chord's. With any other modifier the key is a
    /// shortcut. Esc the hotkey takes with the chord loses only a Shift that joined it.
    func flags(for keyCode: UInt32, with flags: NSEvent.ModifierFlags) -> NSEvent.ModifierFlags? {
        let held = flags.intersection(HeldChord.modifiers)
        let isShortcut = !held.subtracting(chord).subtracting(.shift).isEmpty
        guard !isOver, !held.isDisjoint(with: chord), !isShortcut else { return nil }
        let cancelsHold = keyCode == LiveEscape.keyCode && escapeKeepsChord && held.isSuperset(of: chord)
        if cancelsHold { return held == chord ? nil : flags.subtracting(Self.withSides(.shift)) }
        return flags.subtracting(Self.withSides(chord))
    }

    /// What becomes of a key typed after a press and before the field it opens has the keys.
    enum BeforeField: Equatable {
        /// It goes on now, with these modifiers.
        case goesOn(NSEvent.ModifierFlags)
        /// It waits for the field, which gets it with these modifiers.
        case waits(NSEvent.ModifierFlags)
    }

    /// Esc takes back the press or the pin, so it goes on at once, with the modifiers its hotkey is held with. A
    /// key pressed with the chord and another modifier that is not Shift is a shortcut, and so is ⌘Tab, whose
    /// switcher closes when ⌘ comes up.
    func beforeField(_ keyCode: UInt32, with flags: NSEvent.ModifierFlags) -> BeforeField {
        let held = flags.intersection(HeldChord.modifiers)
        let hasOtherModifier = !held.subtracting(chord).subtracting(.shift).isEmpty
        if keyCode == LiveEscape.keyCode {
            guard !hasOtherModifier else { return .goesOn(flags) }
            return .goesOn(flags.subtracting(Self.withSides(HeldChord.modifiers)).union(escapeKeepsChord ? chord : []))
        }
        let commandIsTheChords = !isOver && chord.contains(.command)
        let switchesApp = keyCode == Self.tabKey && held.contains(.command) && !commandIsTheChords
        let isShortcut = switchesApp || !isOver && !held.isDisjoint(with: chord) && hasOtherModifier
        return isShortcut ? .goesOn(flags) : .waits(self.flags(for: keyCode, with: flags) ?? flags)
    }

    /// The chord is down again.
    mutating func chordBegan() {
        isOver = false
        readUpSince = nil
    }

    /// The modifiers changed to `held`.
    mutating func flagsChanged(_ held: NSEvent.ModifierFlags) {
        if held.isDisjoint(with: chord) { isOver = true }
    }

    /// The keyboard itself reads `held` at `now`, in seconds.
    mutating func read(_ held: NSEvent.ModifierFlags, at now: TimeInterval) {
        guard held.isDisjoint(with: chord) else { return readUpSince = nil }
        let since = readUpSince ?? now
        readUpSince = since
        if now - since >= Self.releaseWait { isOver = true }
    }

    /// `modifiers` with the bits that say which side's key is down (`NX_DEVICELCTLKEYMASK` and the rest).
    private static func withSides(_ modifiers: NSEvent.ModifierFlags) -> NSEvent.ModifierFlags {
        let sides: [(NSEvent.ModifierFlags, Int32)] = [
            (.control, NX_DEVICELCTLKEYMASK | NX_DEVICERCTLKEYMASK), (.shift, NX_DEVICELSHIFTKEYMASK | NX_DEVICERSHIFTKEYMASK),
            (.command, NX_DEVICELCMDKEYMASK | NX_DEVICERCMDKEYMASK), (.option, NX_DEVICELALTKEYMASK | NX_DEVICERALTKEYMASK),
        ]
        return sides.filter { modifiers.contains($0.0) }.reduce(modifiers) { $0.union(.init(rawValue: UInt($1.1))) }
    }
}

extension NSEvent {
    /// The keys AppKit gives a character of its own that a text field, or the list opened from the note's, has a use for.
    private static let editingKeys: Set<Int> = [
        NSUpArrowFunctionKey, NSDownArrowFunctionKey, NSLeftArrowFunctionKey, NSRightArrowFunctionKey,
        NSDeleteFunctionKey, NSHomeFunctionKey, NSEndFunctionKey, NSPageUpFunctionKey, NSPageDownFunctionKey,
    ]
    /// The letters a text field has a use for with Control, as in AppKit's `StandardKeyBinding.dict`.
    private static let controlLetters = "abdefhklnoptvy"
    private static let returnEnterAndDelete: Set<UInt16> = [36, 76, 51]

    /// Whether this key, pressed without ⌘, is for the note's field: it types text or edits it. The others, such as F5
    /// and ⌃←, are the system's or another app's. A dead key has no characters yet and is the field's.
    var isForNoteField: Bool {
        let held = modifierFlags.intersection(HeldChord.modifiers)
        guard held.contains(.control) else {
            guard let scalar = characters?.unicodeScalars.first, WaitingKey.functionKeys.contains(scalar.value) else { return true }
            return Self.editingKeys.contains(Int(scalar.value))
        }
        guard held.subtracting([.control, .shift]).isEmpty else { return false }
        let letter = charactersIgnoringModifiers?.lowercased() ?? ""
        return Self.returnEnterAndDelete.contains(keyCode) || !letter.isEmpty && Self.controlLetters.contains(letter)
    }
}
