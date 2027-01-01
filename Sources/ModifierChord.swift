import AppKit

/// Whether a chord of modifiers held on their own, Control and Option for live ink, is down. The
/// chord counts only while exactly its modifiers are held. Any key pressed during it, or another
/// modifier joining, ends it as the start of a keyboard shortcut, such as a window manager's
/// Control-Option-arrow, and it begins again only once its modifiers are let go. A larger chord held
/// first, such as ⌘⌃⌥, counts as one: letting go of ⌘ does not begin it.
struct HeldChord {
    private let flags: NSEvent.ModifierFlags
    private(set) var isHeld = false
    /// The chord began, and one of its modifiers has been down ever since.
    private(set) var isAnyDown = false
    /// Shift may join the chord without ending it, for a capital typed with the chord held.
    var shiftMayJoin = false
    private var waitingForRelease = false
    /// It is held, or it was held and ended, and its modifiers must come up before it may begin.
    var needsRelease: Bool { isHeld || waitingForRelease }

    init(_ flags: NSEvent.ModifierFlags) {
        self.flags = flags.intersection(Self.modifiers)
    }

    enum Change: Equatable {
        case began
        /// One of its modifiers was let go.
        case ended
        /// A key went down, or another modifier joined: the chord was the start of a shortcut.
        case interrupted
    }

    /// The modifiers a chord is made of.
    static let modifiers: NSEvent.ModifierFlags = [.shift, .control, .option, .command]

    mutating func flagsChanged(_ held: NSEvent.ModifierFlags) -> Change? {
        let held = held.intersection(Self.modifiers)
        if held.isDisjoint(with: flags) { isAnyDown = false }
        if isHeld {
            guard !isKept(by: held) else { return nil }
            isHeld = false
            guard held.isSuperset(of: flags) else { return .ended }
            waitingForRelease = true
            return .interrupted
        }
        if held.isStrictSuperset(of: flags) { waitingForRelease = true }
        if waitingForRelease {
            if held.isDisjoint(with: flags) { waitingForRelease = false }
            return nil
        }
        guard held == flags else { return nil }
        isHeld = true
        isAnyDown = true
        return .began
    }

    mutating func keyDown() -> Change? {
        guard isHeld else { return nil }
        isHeld = false
        waitingForRelease = true
        return .interrupted
    }

    /// Whether `held` is the chord's modifiers and no others, but for a Shift that may join.
    func isKept(by held: NSEvent.ModifierFlags) -> Bool {
        let held = held.intersection(Self.modifiers)
        return held == flags || shiftMayJoin && held == flags.union(.shift)
    }
}

/// Watches the keyboard for a `HeldChord` and says when it begins and ends.
///
/// It hears the modifiers and the keys through a listen-only event tap (`LiveListeningTap`), and the
/// modifiers through NSEvent monitors when the tap cannot be had. A monitor hears nothing while one of
/// Vignette's own menus is open: a global monitor hears only events sent to other apps, and a local
/// monitor is not called for events that menu tracking consumes (`NSEvent.addLocalMonitorForEvents`'s documentation). Measured
/// 2026-11-16: with Vignette's status menu open, ⌃⌥ began no chord, while another process's monitor
/// and tap both heard it.
///
/// A key the tap hears ends the chord at once, but for Esc and the key of live ink's Undo: the tap hears them before
/// the hotkeys live ink holds them with have had their press.
///
/// While the chord is held, the HID state is asked every 50 ms whether a key has gone down that the tap did not
/// hear (`keyWentDown`), and whether the chord's modifiers are still down: a release nothing heard, with
/// Accessibility taken away or Secure Event Input on, would leave inking taking every click. The modifiers are asked
/// after a key has ended the chord too, until they are up: the next hold would begin nothing otherwise. The poll cannot tell
/// which key went down, so a key it reads ends the chord one poll later, when the hotkey on Esc or Undo has had its press.
/// A key read as the chord's modifiers change was a shortcut's, so the chord ends then, as cut short.
///
/// A key typed into live ink's note with the chord held is not a shortcut's (`lastFieldKey`).
@MainActor
final class ModifierChord {
    private var chord: HeldChord { didSet { watchKeyboard() } }
    private var monitors: KeyMonitors?
    private var tap: LiveListeningTap?
    private let tag: String
    private let name: String
    private var keyWatch: Timer?
    /// The event that began the chord, in seconds since the Mac started.
    private var beganAt: TimeInterval = 0
    /// A key went down since the chord began, read at the last poll, which ends the chord at the next,
    /// or at a change of modifiers before it, as cut short.
    private var keyRead = false
    private let changed: (HeldChord.Change) -> Void

    var isHeld: Bool { chord.isHeld }
    var isAnyDown: Bool { chord.isAnyDown }

    /// When the last key typed for the note's field went down, in seconds since the Mac started, while
    /// `LiveKeyTap` is on. Those keys do not end the chord.
    var lastFieldKey: (() -> TimeInterval)? {
        didSet { if let last = oldValue?() { beganAt = max(beganAt, last) } }
    }

    /// The key live ink's Undo is held on, while it is (`LiveInk.holdUndo`). As with Esc, a press of it does not end the hold.
    var undoKeyCode: UInt32?

    /// Shift may join the chord, while the note's field has the keys or keys wait for it.
    var shiftMayJoin: Bool {
        get { chord.shiftMayJoin }
        set { chord.shiftMayJoin = newValue }
    }

    /// `tag` and `name` are for the `KeyMonitors` lines.
    init(_ flags: NSEvent.ModifierFlags, tag: String, name: String, changed: @escaping (HeldChord.Change) -> Void) {
        chord = HeldChord(flags)
        self.changed = changed
        self.tag = tag
        self.name = name
        monitors = KeyMonitors(tag: tag, name: name) { [weak self] in self?.install() ?? [] }
    }

    isolated deinit {
        keyWatch?.invalidate()
    }

    /// Runs once `KeyMonitors` may listen, and again when the permission changes. The tap needs the
    /// permission; without it the monitors hear the chord.
    private func install() -> [Any?] {
        tap = nil
        let heard: (NSEvent) -> Void = { [weak self] in self?.heard($0) }
        guard CGPreflightListenEventAccess() else {
            Log.write("[\(tag)] \(name): no access to listen to keys; event monitors hear the chord")
            return KeyMonitors.flagsChanged(heard)
        }
        if let tap = LiveListeningTap.start(tag: tag, for: [.flagsChanged, .keyDown], heard) {
            self.tap = tap
            return []
        }
        Log.write("[\(tag)] \(name): macOS refused the tap; event monitors hear the chord")
        return KeyMonitors.flagsChanged(heard)
    }

    /// Whether a key went down since the chord began and since the field's last: the key the tap `heard`, which it
    /// hears at once, or else the last one the HID state counted. The count has the keys the tap never gets: one
    /// another program's tap takes before it, and any key under Secure Event Input. Without a tap it is all there is.
    /// macOS 27.3 updates it only twice a second, and dates a key up to half a second early.
    private func keyWentDown(heard key: NSEvent? = nil) -> Bool {
        let keysCountFrom = max(beganAt, lastFieldKey?() ?? 0)
        if let key { return key.timestamp > keysCountFrom }
        // Read before the HID state, so time passing between the two never makes an older key look newer.
        let now = ProcessInfo.processInfo.systemUptime
        return CGEventSource.secondsSinceLastEventType(.hidSystemState, eventType: .keyDown) < now - keysCountFrom
    }

    func heard(_ event: NSEvent) {
        guard event.type == .keyDown else { return flagsChanged(event) }
        let isEscape = event.keyCode == LiveEscape.keyCode, isUndo = undoKeyCode.map { event.keyCode == $0 } ?? false
        if !isEscape, !isUndo, keyWentDown(heard: event) { cutShort() }
    }

    private func flagsChanged(_ event: NSEvent) {
        let endsAsShortcut = chord.isHeld && (keyRead || !chord.isKept(by: event.modifierFlags)) && keyWentDown()
        if endsAsShortcut, let change = chord.keyDown() {
            _ = chord.flagsChanged(event.modifierFlags)
            return apply(change)
        }
        guard let change = chord.flagsChanged(event.modifierFlags) else { return }
        if change == .began { beganAt = event.timestamp }
        apply(change)
    }

    private func apply(_ change: HeldChord.Change) {
        keyRead = false
        changed(change)
    }

    private func watchKeyboard() {
        guard chord.needsRelease != (keyWatch != nil) else { return }
        keyWatch?.invalidate()
        keyWatch = nil
        guard chord.needsRelease else { return }
        let watch = Timer(timeInterval: 0.05, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.checkKeys() }
        }
        // The common modes, so it runs during a menu's or a drag's tracking too.
        RunLoop.main.add(watch, forMode: .common)
        keyWatch = watch
    }

    /// Ends the chord as a key does, as the start of a shortcut.
    func cutShort() {
        if let change = chord.keyDown() { apply(change) }
    }

    /// The keys pressed so far were live ink's Esc or Undo, which does not end the chord as a shortcut's key does.
    func ignoreKeysUntilNow() {
        beganAt = max(beganAt, ProcessInfo.processInfo.systemUptime)
        keyRead = false
    }

    private func checkKeys() {
        let held = NSEvent.ModifierFlags(rawValue: UInt(CGEventSource.flagsState(.hidSystemState).rawValue))
        if chord.isHeld, keyWentDown() {
            if keyRead || !chord.isKept(by: held), let change = chord.keyDown() { _ = chord.flagsChanged(held); return apply(change) }
            keyRead = true
        } else {
            keyRead = false
        }
        if let change = chord.flagsChanged(held) { apply(change) }
    }
}
