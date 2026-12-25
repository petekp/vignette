import AppKit

/// What becomes of each key typed while the note's field has the keys and a modifier of live ink's chord is
/// still down: it goes on without the chord's modifiers, so the field gets the letter and not the start of
/// a shortcut. Before the field has the keys, the key waits for it (`WaitingKeys`).
struct FieldKeys {
    /// How long the keyboard must read as let go before a release no event told of counts.
    static let releaseWait: TimeInterval = 1

    private let chord: NSEvent.ModifierFlags
    private let unused: UnusedFieldKeys
    /// The chord was let go: every key is left alone from then on.
    private(set) var isOver = false
    /// The hotkey that cancels the hold (`LiveInk.holdEscape`) takes Esc with the whole chord, not Esc alone.
    var escapeKeepsChord = true
    private var readUpSince: TimeInterval?

    init(chord: NSEvent.ModifierFlags, unused: UnusedFieldKeys) {
        self.chord = chord.intersection(HeldChord.modifiers)
        self.unused = unused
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
    /// key pressed with the chord and another modifier that is not Shift is a shortcut. A key the field has no use for
    /// goes on as it was pressed, to the app in front, which still has the keys.
    func beforeField(_ keyCode: UInt32, with flags: NSEvent.ModifierFlags) -> BeforeField {
        let held = flags.intersection(HeldChord.modifiers)
        let hasOtherModifier = !held.subtracting(chord).subtracting(.shift).isEmpty
        if keyCode == LiveEscape.keyCode {
            guard !hasOtherModifier else { return .goesOn(flags) }
            return .goesOn(flags.subtracting(Self.withSides(HeldChord.modifiers)).union(escapeKeepsChord ? chord : []))
        }
        let isShortcut = !isOver && !held.isDisjoint(with: chord) && hasOtherModifier
        let fieldFlags = self.flags(for: keyCode, with: flags) ?? flags
        return isShortcut || unused.contains(keyCode, with: fieldFlags) ? .goesOn(flags) : .waits(fieldFlags)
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

/// The keys the note's field has no use for, by key code. Read on the main thread, since the tap's thread cannot ask
/// AppKit for a key's characters.
struct UnusedFieldKeys {
    /// The keys that type no character, such as F5 and the arrows.
    private let withoutCharacter: Set<UInt32>
    private let alone: Set<UInt32>
    private let withControl: Set<UInt32>
    /// The ⌘ keys that do have a use, by the modifiers held.
    private let usedWithCommand: [UInt: Set<UInt32>]

    /// In the keyboard layout in use, with `menu` as Vignette's main menu.
    @MainActor init(menu: NSMenu?) {
        func key(_ code: UInt32, with flags: NSEvent.ModifierFlags) -> NSEvent? {
            guard let event = CGEvent(keyboardEventSource: nil, virtualKey: CGKeyCode(code), keyDown: true) else { return nil }
            event.modifierFlags = flags
            // A modifier's own code makes a flagsChanged event, which has no characters.
            return NSEvent(cgEvent: event).flatMap { $0.type == .keyDown ? $0 : nil }
        }
        func unused(with flags: NSEvent.ModifierFlags) -> Set<UInt32> {
            Set((0..<128).filter { key($0, with: flags)?.isForNoteField == false })
        }
        withoutCharacter = Set((0..<128).filter { key($0, with: [])?.typesNoCharacter == true })
        alone = unused(with: [])
        withControl = unused(with: .control)

        let arrows: Set<UInt32> = [123, 124, 125, 126], delete: UInt32 = 51
        var used: [UInt: Set<UInt32>] = [
            NSEvent.ModifierFlags.command.rawValue: arrows.union([delete]),
            NSEvent.ModifierFlags([.command, .shift]).rawValue: arrows,
        ]
        // Some layouts type other letters with ⌘ than without, and a menu may match either.
        let typed = (0..<128).map { code in
            key(code, with: .command).map { [$0.characters, $0.charactersIgnoringModifiers].compactMap { $0?.lowercased() } } ?? []
        }
        // ⌘. cancels in a text field, as Esc does.
        for (letter, modifiers) in (menu?.shortcuts ?? []) + [(".", .command)] where modifiers.contains(.command) {
            used[modifiers.rawValue, default: []].formUnion((0..<128).filter { typed[Int($0)].contains(letter) })
        }
        usedWithCommand = used
    }

    /// Whether the field has no use for this key, nor Vignette's menu for a ⌘ key.
    func contains(_ keyCode: UInt32, with flags: NSEvent.ModifierFlags) -> Bool {
        // An Apple keyboard's top row sends codes from 128 up for Mission Control, Spotlight, Dictation and Focus.
        let isSystemKey = keyCode >= 128
        // The flag comes with every key that types no character too, and with the Enter that Globe-Return is.
        let isGlobeShortcut = flags.contains(.function) && !withoutCharacter.contains(keyCode) && keyCode != 76
        if isSystemKey || isGlobeShortcut { return true }
        if flags.contains(.command) {
            let isReturn = keyCode == 36 || keyCode == 76
            return !isReturn && usedWithCommand[flags.intersection(HeldChord.modifiers).rawValue]?.contains(keyCode) != true
        }
        guard flags.contains(.control) else { return alone.contains(keyCode) }
        return flags.contains(.option) || withControl.contains(keyCode)
    }
}

private extension NSMenu {
    /// Its key equivalents and its submenus', in lower case. A capital stands for Shift.
    var shortcuts: [(letter: String, modifiers: NSEvent.ModifierFlags)] {
        items.flatMap { item -> [(letter: String, modifiers: NSEvent.ModifierFlags)] in
            if let submenu = item.submenu { return submenu.shortcuts }
            let letter = item.keyEquivalent.lowercased()
            guard !letter.isEmpty else { return [] }
            let shift: NSEvent.ModifierFlags = letter == item.keyEquivalent ? [] : .shift
            return [(letter, item.keyEquivalentModifierMask.intersection(HeldChord.modifiers).union(shift))]
        }
    }
}

private extension NSEvent {
    /// The keys AppKit gives a character of its own that a text field, or the list opened from the note's, has a use for.
    private static let editingKeys: Set<Int> = [
        NSUpArrowFunctionKey, NSDownArrowFunctionKey, NSLeftArrowFunctionKey, NSRightArrowFunctionKey,
        NSDeleteFunctionKey, NSHomeFunctionKey, NSEndFunctionKey, NSPageUpFunctionKey, NSPageDownFunctionKey,
    ]
    /// The letters a text field has a use for with Control, as in AppKit's `StandardKeyBinding.dict`.
    private static let controlLetters = "abdefhklnoptvy"
    private static let returnEnterAndDelete: Set<UInt16> = [36, 76, 51]

    var typesNoCharacter: Bool { characters?.unicodeScalars.first.map { WaitingKey.functionKeys.contains($0.value) } == true }

    /// Whether this key, pressed alone or with ⌃, is for the note's field: it types text or edits it. The others, such as
    /// F5 and ⌃←, are the system's or another app's. A dead key has no characters yet and is the field's.
    var isForNoteField: Bool {
        guard modifierFlags.contains(.control) else {
            return !typesNoCharacter || characters?.unicodeScalars.first.map { Self.editingKeys.contains(Int($0.value)) } == true
        }
        let letter = charactersIgnoringModifiers?.lowercased() ?? ""
        return Self.returnEnterAndDelete.contains(keyCode) || !letter.isEmpty && Self.controlLetters.contains(letter)
    }
}
