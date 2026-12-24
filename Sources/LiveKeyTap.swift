import AppKit
import os

/// What becomes of each key typed while the note's field has the keys and a modifier of live ink's chord is
/// still down: it goes on without the chord's modifiers, so the field gets the letter and not the start of
/// a shortcut. The key itself is never changed, held back or dropped.
struct FieldKeys {
    /// How long the keyboard must read as let go before a release no event told of counts.
    static let releaseWait: TimeInterval = 1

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

/// An active event tap that passes each key on as `FieldKeys` says, so a comment can be typed with live
/// ink's chord still held. Every app's keys go through it while it is on, so it is on only while the note's
/// field has the keys and a modifier of the chord is down (`LiveInk.holdKeyTap`). It ends itself, on its own
/// thread, when the chord is let go and when macOS turns it off, which it never undoes.
///
/// Only the event's modifiers change. The letter comes from its key code in the app that gets it, by the
/// keyboard layout in use, so a layout's own letters, its dead keys and an input method work as they do with
/// no modifier held.
@MainActor
final class LiveKeyTap {
    private let link: Link
    private var source: CFRunLoopSource?
    private var releaseTimer: CFRunLoopTimer?
    /// It ended itself, and why.
    private let ended: (String) -> Void

    private init(chord: NSEvent.ModifierFlags, ended: @escaping (String) -> Void) {
        link = Link(FieldKeys(chord: chord))
        self.ended = ended
    }

    /// Nil when macOS refuses the tap.
    static func start(chord: NSEvent.ModifierFlags, ended: @escaping (String) -> Void) -> LiveKeyTap? {
        let tap = LiveKeyTap(chord: chord, ended: ended)
        tap.link.tap = tap
        let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        // Retained for the callback until `stop` lets go of it on the tap's thread.
        let info = Unmanaged.passRetained(tap.link)
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: types.reduce(CGEventMask(0)) { $0 | CGEventMask(1) << $1.rawValue },
                                           callback: callback, userInfo: info.toOpaque()) else {
            info.release()
            return nil
        }
        tap.link.open(port)
        let loop = EventTapThread.shared.loop
        let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(loop, source, .commonModes)
        let link = tap.link
        let timer = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent() + releaseCheck, releaseCheck, 0, 0) { _ in link.readKeyboard() }
        CFRunLoopAddTimer(loop, timer, .commonModes)
        CFRunLoopWakeUp(loop)
        CGEvent.tapEnable(tap: port, enable: true)
        tap.source = source
        tap.releaseTimer = timer
        return tap
    }

    /// How often the keyboard is asked whether the chord is still down, for a release no event told of.
    private static let releaseCheck: TimeInterval = 0.25
    /// How long the port outlives the tap, so a key already on its way through it is answered and not held up.
    private static let portGrace: TimeInterval = 1

    /// When the last key that lost the chord's modifiers went down, in seconds since the Mac started.
    var lastKey: TimeInterval { link.lastKey }

    /// Whether the Esc hotkey is held with the chord's modifiers (`FieldKeys.escapeKeepsChord`).
    func setEscapeKeepsChord(_ keeps: Bool) { link.setEscapeKeepsChord(keeps) }

    func stop() {
        guard let port = link.close() else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        let loop = EventTapThread.shared.loop
        if let releaseTimer { CFRunLoopTimerInvalidate(releaseTimer) }
        let info = Unmanaged.passUnretained(link)
        let source = source
        let last = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent() + Self.portGrace, 0, 0, 0) { _ in
            if let source { CFRunLoopRemoveSource(loop, source, .commonModes) }
            CFMachPortInvalidate(port)
            info.release()
        }
        CFRunLoopAddTimer(loop, last, .commonModes)
        CFRunLoopWakeUp(loop)
    }

    isolated deinit {
        stop()
    }

    private func endedItself(_ reason: String) {
        guard link.isOpen else { return }
        stop()
        ended(reason)
    }

    /// What the callback reaches from the tap's thread.
    private final class Link: @unchecked Sendable {
        private struct State {
            var keys: FieldKeys
            var port: CFMachPort?
            var lastKey: TimeInterval = 0
        }
        private let state: OSAllocatedUnfairLock<State>
        weak var tap: LiveKeyTap?

        init(_ keys: FieldKeys) {
            state = OSAllocatedUnfairLock(uncheckedState: State(keys: keys))
        }

        var isOpen: Bool { state.withLockUnchecked { $0.port != nil } }
        var lastKey: TimeInterval { state.withLockUnchecked { $0.lastKey } }

        func setEscapeKeepsChord(_ keeps: Bool) { state.withLockUnchecked { $0.keys.escapeKeepsChord = keeps } }

        func open(_ port: CFMachPort) { state.withLockUnchecked { $0.port = port } }

        /// The port, once: after this every key is left alone.
        func close() -> CFMachPort? {
            state.withLockUnchecked { state in
                defer { state.port = nil }
                return state.port
            }
        }

        func pass(_ event: CGEvent, isDown: Bool) {
            let keyCode = UInt32(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
            let flags = state.withLockUnchecked { state -> NSEvent.ModifierFlags? in
                guard state.port != nil, let flags = state.keys.flags(for: keyCode, with: event.modifierFlags) else { return nil }
                if isDown { state.lastKey = ProcessInfo.processInfo.systemUptime }
                return flags
            }
            if let flags { event.modifierFlags = flags }
        }

        func flagsChanged(_ held: NSEvent.ModifierFlags) {
            endIfOver("the keys were let go") { $0.flagsChanged(held) }
        }

        func readKeyboard() {
            let held = NSEvent.ModifierFlags(rawValue: UInt(CGEventSource.flagsState(.hidSystemState).rawValue))
            endIfOver("the keys read as let go, and no event said so") { $0.read(held, at: ProcessInfo.processInfo.systemUptime) }
        }

        private func endIfOver(_ reason: String, after change: (inout FieldKeys) -> Void) {
            let isOver = state.withLockUnchecked { state in
                change(&state.keys)
                return state.keys.isOver
            }
            if isOver { end(reason) }
        }

        func end(_ reason: String) {
            guard let port = state.withLockUnchecked({ $0.port }) else { return }
            CGEvent.tapEnable(tap: port, enable: false)
            DispatchQueue.main.async { MainActor.assumeIsolated { self.tap?.endedItself(reason) } }
        }
    }

    private static let callback: CGEventTapCallBack = { _, type, event, info in
        guard let info else { return Unmanaged.passUnretained(event) }
        let link = Unmanaged<Link>.fromOpaque(info).takeUnretainedValue()
        switch type {
        case .keyDown, .keyUp: link.pass(event, isDown: type == .keyDown)
        case .flagsChanged: link.flagsChanged(event.modifierFlags)
        case .tapDisabledByTimeout: link.end("macOS turned the tap off: too slow")
        case .tapDisabledByUserInput: link.end("macOS turned the tap off")
        default: break
        }
        return Unmanaged.passUnretained(event)
    }
}

extension CGEvent {
    /// Its flags as AppKit names them, the bits for each side's key with them.
    var modifierFlags: NSEvent.ModifierFlags {
        get { NSEvent.ModifierFlags(rawValue: UInt(flags.rawValue)) }
        set { flags = CGEventFlags(rawValue: UInt64(newValue.rawValue)) }
    }
}

// MARK: Live ink's hold on it

extension LiveInk {
    /// Keeps the key tap on while the note's field, or the list of targets opened from it, has the keys and a
    /// modifier of the chord is down. The main run loop asks before each wait, after `holdEscape`, and the
    /// note as it takes the keys. The note turns the tap off itself before it gives them back. One that
    /// ended itself, or whose hold Esc cancelled, stays off until the chord is pressed again.
    ///
    /// A note from before the hold takes no key until the hold has placed or opened a pin, or the person pressed on the note: until then a key pressed with the
    /// chord is a shortcut's, as a window manager's Control-Option-arrow is.
    func holdKeyTap() {
        let fieldHasKeys = note.map { $0.menuOpen || $0.hasKeys && NSApp.keyWindow === $0.content.window } ?? false
        let isHoldsNote = keyTap != nil || holdUsesNote
        let isWanted = fieldHasKeys && isHoldsNote && chord?.isAnyDown == true && !keyTapEnded
        keyTap?.setEscapeKeepsChord(escapeKey.map { $0.modifiers != 0 } ?? false)
        guard isWanted != (keyTap != nil) else { return }
        guard isWanted, let chord else { return letGoOfKeyTap(because: "the note let go of the keys, or the chord was let go") }
        keyTap = LiveKeyTap.start(chord: Settings.shared.data.liveInkChordChoice.flags) { [weak self] reason in
            self?.keyTapEnded = true
            self?.letGoOfKeyTap(because: reason)
        }
        guard let keyTap else {
            keyTapEnded = true
            return Log.write("[live-ink] macOS refused the key tap: a key ends the hold")
        }
        chord.lastFieldKey = { [weak keyTap] in keyTap?.lastKey ?? 0 }
        Log.write("[live-ink] key tap on: the note takes what is typed under the chord")
    }

    func letGoOfKeyTap(because reason: String) {
        guard let keyTap else { return }
        chord?.lastFieldKey = nil
        keyTap.stop()
        self.keyTap = nil
        Log.write("[live-ink] key tap off: \(reason)")
    }
}
