import AppKit
import os

/// An active event tap on the keys, for comments typed as live ink's field opens and with its chord still held.
/// Every app's keys go through it while it is on, so `LiveInk.holdKeyTap` keeps it on only while inking, while
/// keys wait for the field, and while the field has the keys with a modifier of the chord down.
///
/// Until a press it passes every key on unchanged. From a press until the field it opens has the keys, they
/// wait here. Then, with `fieldTakesKeys`, each goes on as `FieldKeys` says. Keys no field comes for go back to
/// the app in front as they were pressed, on the tap's own thread once they have waited `WaitingKeys.limit`,
/// so a busy main thread never holds them longer.
///
/// Only an event's modifiers change. The letter comes from its key code in the app that gets it, by the
/// keyboard layout in use, so a layout's own letters, its dead keys and an input method work as they do with
/// no modifier held.
@MainActor
final class LiveKeyTap {
    private let link: Link
    private var source: CFRunLoopSource?
    private var timer: CFRunLoopTimer?
    /// macOS turned it off, and why.
    private let ended: (String) -> Void
    /// Keys that waited too long went back to the app in front.
    private let gaveUp: () -> Void

    private init(chord: NSEvent.ModifierFlags, gaveUp: @escaping () -> Void, ended: @escaping (String) -> Void) {
        link = Link(FieldKeys(chord: chord))
        self.gaveUp = gaveUp
        self.ended = ended
    }

    /// Nil when macOS refuses the tap.
    static func start(chord: NSEvent.ModifierFlags, gaveUp: @escaping () -> Void, ended: @escaping (String) -> Void) -> LiveKeyTap? {
        let tap = LiveKeyTap(chord: chord, gaveUp: gaveUp, ended: ended)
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
        let timer = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent() + checkEvery, checkEvery, 0, 0) { _ in link.check() }
        CFRunLoopAddTimer(loop, timer, .commonModes)
        CFRunLoopWakeUp(loop)
        CGEvent.tapEnable(tap: port, enable: true)
        tap.source = source
        tap.timer = timer
        _ = passesKeysOn
        current.withLock { $0 = link }
        return tap
    }

    /// How often it looks for keys that have waited too long, and for a chord let go with no event to say so.
    private static let checkEvery: TimeInterval = 0.25
    /// How long the port outlives the tap, so a key already on its way through it is answered and not held up.
    private static let portGrace: TimeInterval = 1
    /// The tap that is on, which the pointer's tap reaches from the thread they share.
    private nonisolated static let current = OSAllocatedUnfairLock<Link?>(initialState: nil)

    /// When the last key that waited or lost the chord's modifiers went down, in seconds since the Mac started.
    var lastKey: TimeInterval { link.lastKey }
    /// The chord was let go since it last began.
    var isOver: Bool { link.isOver }

    /// Whether the Esc hotkey is held with the chord's modifiers (`FieldKeys.escapeKeepsChord`).
    func setEscapeKeepsChord(_ keeps: Bool) { link.setEscapeKeepsChord(keeps) }

    func chordBegan() { link.chordBegan() }

    /// The field has the keys, so a key loses the chord's modifiers.
    var fieldTakesKeys = false {
        didSet { link.setFieldTakesKeys(fieldTakesKeys) }
    }

    // MARK: Keys that wait

    /// The last press the main thread has heard of. The tap's thread may have counted later ones.
    var heardPress = 0
    var isWaiting: Bool { link.isWaiting() }
    /// Whether keys wait for a press the main thread has heard of.
    var hasKeysToPlace: Bool { link.isWaiting(for: heardPress) }

    /// A press: every key after it waits. Runs on any thread, since a key right behind the press reaches the tap
    /// before the main thread hears of either. Nil with no tap on.
    nonisolated static func keysWait() -> Int? { current.withLock { $0 }?.pressed() }

    /// The pointer's tap stopped, so no press it counted is still to be heard of. A callback under way on the
    /// tap's thread may still count one, and finishes before this reads the number there.
    func hearEveryPress() {
        let loop = EventTapThread.shared.loop
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { [weak self, link] in
            let last = link.lastPress
            EventTapThread.onMain { if let self { self.heardPress = max(self.heardPress, last) } }
        }
        CFRunLoopWakeUp(loop)
    }

    /// The next key for the field, which has the keys. Once it is nil the keys go on as they are typed.
    func nextKey() -> WaitingKey? { link.nextKey(for: heardPress) }

    /// Takes the keys that wait for the presses heard of, or for `everyPress`, which no field will take.
    func endWait(everyPress: Bool = false) -> [WaitingKey] { link.endWait(everyPress ? .max : heardPress) }

    /// Posts the keys that wait for the presses heard of for the app in front. Answers how many.
    func giveBackWaitingKeys() -> Int {
        let keys = link.endToGiveBack(heardPress)
        Self.giveBack(keys)
        return keys.count
    }

    /// Posts `keys`, which the field has no use for, as `giveBackWaitingKeys` does.
    func giveBack(_ keys: [WaitingKey]) {
        link.goBack(keys.count)
        Self.giveBack(keys)
    }

    /// Posts `keys` as they were pressed, for the app in front. The tap passes them on.
    nonisolated static func giveBack(_ keys: [WaitingKey]) {
        for key in keys { post(key.event, as: .forAppInFront) }
    }

    private nonisolated static func post(_ event: CGEvent, as mark: Mark) {
        mark.put(on: event)
        event.post(tap: .cgSessionEventTap)
    }

    /// Marks an event this posted.
    enum Mark: Int64 {
        case forAppInFront = 0x5669_676E
        /// Posted again only to stay behind the keys going back, for whichever window has the keys.
        case behindKeysGoingBack

        init?(on event: CGEvent) { self.init(rawValue: event.getIntegerValueField(.eventSourceUserData)) }
        func put(on event: CGEvent) { event.setIntegerValueField(.eventSourceUserData, value: rawValue) }
    }

    /// A key given back while the comment has the keyboard comes to Vignette, unless it is a shortcut of macOS's
    /// or of a hotkey. It goes on to the app in front.
    private static let passesKeysOn: Any? = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp]) { event in
        let front = NSWorkspace.shared.frontmostApplication
        let app = front == .current ? nil : front?.processIdentifier
        return passOn(event, to: app) { $0.postToPid($1) } ? nil : event
    }

    /// Whether `event` was given back to the `app` in front, and so went on to it. Nil when that is Vignette.
    nonisolated static func passOn(_ event: NSEvent, to app: pid_t?, post: (CGEvent, pid_t) -> Void) -> Bool {
        guard let app, let key = event.cgEvent, Mark(on: key) == .forAppInFront else { return false }
        post(key, app)
        return true
    }

    /// Keys still waiting go back to the app in front.
    func stop() {
        guard let port = link.close() else { return }
        Self.current.withLock { [link] in if $0 === link { $0 = nil } }
        CGEvent.tapEnable(tap: port, enable: false)
        Self.giveBack(link.endWait())
        let loop = EventTapThread.shared.loop
        if let timer { CFRunLoopTimerInvalidate(timer) }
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

    private func turnedOff(_ reason: String) {
        guard link.isOpen else { return }
        stop()
        ended(reason)
    }

    /// What the callback reaches from the tap's thread.
    private final class Link: @unchecked Sendable {
        private struct State {
            var keys: FieldKeys
            var waiting = WaitingKeys<WaitingKey>()
            var fieldTakesKeys = false
            var port: CFMachPort?
            var lastKey: TimeInterval = 0
        }
        private let state: OSAllocatedUnfairLock<State>
        weak var tap: LiveKeyTap?

        init(_ keys: FieldKeys) {
            state = OSAllocatedUnfairLock(uncheckedState: State(keys: keys))
        }

        var isOpen: Bool { state.withLockUnchecked { $0.port != nil } }
        var isOver: Bool { state.withLockUnchecked { $0.keys.isOver } }
        var lastKey: TimeInterval { state.withLockUnchecked { $0.lastKey } }
        var lastPress: Int { state.withLockUnchecked { $0.waiting.lastPress } }

        func setEscapeKeepsChord(_ keeps: Bool) { state.withLockUnchecked { $0.keys.escapeKeepsChord = keeps } }
        func setFieldTakesKeys(_ takes: Bool) { state.withLockUnchecked { $0.fieldTakesKeys = takes } }
        func chordBegan() { state.withLockUnchecked { $0.keys.chordBegan() } }

        func isWaiting(for press: Int = .max) -> Bool { state.withLockUnchecked { $0.waiting.isWaiting(for: press) } }
        func nextKey(for press: Int) -> WaitingKey? { state.withLockUnchecked { $0.waiting.next(for: press) } }
        func endWait(_ press: Int = .max) -> [WaitingKey] { state.withLockUnchecked { $0.waiting.end(press) } }

        func endToGiveBack(_ press: Int) -> [WaitingKey] { state.withLockUnchecked { $0.waiting.endToGiveBack(press) } }
        func goBack(_ count: Int) { state.withLockUnchecked { $0.waiting.goBack(count) } }

        func pressed() -> Int? {
            state.withLockUnchecked { $0.port == nil ? nil : $0.waiting.pressed(at: ProcessInfo.processInfo.systemUptime) }
        }

        func open(_ port: CFMachPort) { state.withLockUnchecked { $0.port = port } }

        /// The port, once: after this every key is left alone.
        func close() -> CFMachPort? {
            state.withLockUnchecked { state in
                defer { state.port = nil }
                return state.port
            }
        }

        /// The event as it goes on, or nil when it waits.
        func pass(_ event: CGEvent, isDown: Bool) -> CGEvent? {
            guard Mark(on: event) == nil else {
                state.withLockUnchecked { $0.waiting.cameBack() }
                return event
            }
            let keyCode = UInt32(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
            let isRepeat = event.getIntegerValueField(.keyboardEventAutorepeat) != 0
            let pressed = event.modifierFlags
            let (waits, flags) = state.withLockUnchecked { state -> (Bool, NSEvent.ModifierFlags?) in
                guard state.port != nil else { return (false, nil) }
                if state.waiting.isWaiting {
                    switch state.keys.beforeField(keyCode, with: pressed) {
                    case .goesOn(let flags): return (false, flags)
                    case .waits(let flags):
                        guard let copy = event.copy() else { break }
                        let key = WaitingKey(event: copy, isDown: isDown, fieldFlags: flags)
                        guard state.waiting.take(key, keyCode: keyCode, isDown: isDown, isRepeat: isRepeat) else { break }
                        if isDown { state.lastKey = ProcessInfo.processInfo.systemUptime }
                        return (true, nil)
                    }
                } else if !isDown {
                    state.waiting.released(keyCode)
                }
                let flags = state.fieldTakesKeys ? state.keys.flags(for: keyCode, with: pressed) : nil
                if isDown, flags != nil { state.lastKey = ProcessInfo.processInfo.systemUptime }
                if !state.waiting.isWaiting, let copy = event.copy(), state.waiting.followsKeysGoingBack() {
                    if let flags { copy.modifierFlags = flags }
                    LiveKeyTap.post(copy, as: .behindKeysGoingBack)
                    return (true, nil)
                }
                return (false, flags)
            }
            if waits { return nil }
            if let flags { event.modifierFlags = flags }
            return event
        }

        func flagsChanged(_ held: NSEvent.ModifierFlags) {
            tellIfOver { $0.keys.flagsChanged(held) }
        }

        func check() {
            let now = ProcessInfo.processInfo.systemUptime
            let isButtonDown = LiveInkTap.isButtonDown
            let late = state.withLockUnchecked { $0.waiting.endIfLate(isButtonDown: isButtonDown, at: now) }
            if !late.isEmpty {
                giveBack(late)
                Log.write("[live-ink] \(late.count) key events went back to the app in front: no field had the keys in time")
                EventTapThread.onMain { self.tap?.gaveUp() }
            }
            let held = NSEvent.ModifierFlags(rawValue: UInt(CGEventSource.flagsState(.hidSystemState).rawValue))
            tellIfOver { $0.keys.read(held, at: now) }
        }

        /// Once the chord is let go every key is left alone. The main thread, woken, turns the tap off before its next wait.
        private func tellIfOver(after change: (inout State) -> Void) {
            let becameOver = state.withLockUnchecked { state in
                let wasOver = state.keys.isOver
                change(&state)
                return state.keys.isOver && !wasOver
            }
            if becameOver { DispatchQueue.main.async {} }
        }

        func end(_ reason: String) {
            guard let port = state.withLockUnchecked({ $0.port }) else { return }
            CGEvent.tapEnable(tap: port, enable: false)
            giveBack(endWait())
            EventTapThread.onMain { self.tap?.turnedOff(reason) }
        }
    }

    private static let callback: CGEventTapCallBack = { _, type, event, info in
        guard let info else { return Unmanaged.passUnretained(event) }
        let link = Unmanaged<Link>.fromOpaque(info).takeUnretainedValue()
        switch type {
        case .keyDown, .keyUp: return link.pass(event, isDown: type == .keyDown).map(Unmanaged.passUnretained)
        case .flagsChanged: link.flagsChanged(event.modifierFlags)
        case .tapDisabledByTimeout: link.end("macOS turned the tap off: too slow")
        case .tapDisabledByUserInput: link.end("macOS turned the tap off")
        default: break
        }
        return Unmanaged.passUnretained(event)
    }
}

extension WaitingKey {
    private static let deleteKey: UInt16 = 51
    /// The characters AppKit gives the keys that type none, such as F5 and the arrows.
    static let functionKeys: ClosedRange<UInt32> = 0xF700...0xF8FF

    /// `keys` in two, each in order: the ones for a comment, and the ones a comment has no use for with their releases.
    @MainActor static func split(_ keys: [WaitingKey]) -> (forComment: [WaitingKey], others: [WaitingKey]) {
        var forComment: [WaitingKey] = [], others: [WaitingKey] = []
        var othersDown: Set<UInt16> = []
        for key in keys {
            guard let event = key.forField else { continue }
            let isOther = key.isDown ? !event.modifierFlags.contains(.command) && !event.isForNoteField : othersDown.contains(event.keyCode)
            if isOther { others.append(key) } else { forComment.append(key) }
            if isOther, key.isDown { othersDown.insert(event.keyCode) } else if !key.isDown { othersDown.remove(event.keyCode) }
        }
        return (forComment, others)
    }

    /// `words` with what `keys` type after them, for a comment whose field cannot take them. Return, an arrow and
    /// a shortcut type nothing, and an accent typed as a dead key is lost.
    @MainActor static func words(_ words: String, thenTyping keys: [WaitingKey]) -> String {
        var words = words
        for key in keys where key.isDown {
            guard let event = key.forField, !event.modifierFlags.contains(.command) else { continue }
            if event.keyCode == deleteKey {
                _ = words.popLast()
                continue
            }
            words.unicodeScalars += (event.characters ?? "").unicodeScalars.filter {
                $0.properties.generalCategory != .control && !functionKeys.contains($0.value)
            }
        }
        return words
    }
}

/// A key event kept until the note's field has the keys: as it was pressed, and the modifiers the field gets it with.
struct WaitingKey: @unchecked Sendable {
    let event: CGEvent
    let isDown: Bool
    let fieldFlags: NSEvent.ModifierFlags

    /// The key as the field gets it. Made on the main thread, where AppKit reads the keyboard layout.
    @MainActor var forField: NSEvent? {
        event.copy().flatMap { copy in
            copy.modifierFlags = fieldFlags
            return NSEvent(cgEvent: copy)
        }
    }
}

extension CGEvent {
    /// Its flags as AppKit names them, the bits for each side's key with them.
    var modifierFlags: NSEvent.ModifierFlags {
        get { NSEvent.ModifierFlags(rawValue: UInt(flags.rawValue)) }
        set { flags = CGEventFlags(rawValue: UInt64(newValue.rawValue)) }
    }
}
