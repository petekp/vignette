import AppKit
import os

/// An active event tap on the keys while a field of the annotator is typed in (`TypingKeeper`). It reads the
/// process macOS sends each key to. A key on its way to another app, while the field may keep the keys, waits
/// here until the main thread says whether that app gets them. Every other key passes unchanged.
///
/// A busy main thread never holds a key longer than `limit`: the tap's own thread then sends them on.
@MainActor
final class TypingKeyTap {
    nonisolated static let limit: TimeInterval = 0.5
    /// How long the port outlives the tap, so a key already on its way through it is answered and not held up.
    private static let portGrace: TimeInterval = 1

    private let link = Link()
    private var source: CFRunLoopSource?
    /// Keys wait that macOS was sending to this process.
    private let boundFor: (pid_t) -> Void
    /// macOS turned it off, and why.
    private let ended: (String) -> Void

    private init(boundFor: @escaping (pid_t) -> Void, ended: @escaping (String) -> Void) {
        self.boundFor = boundFor
        self.ended = ended
    }

    /// Nil when macOS refuses the tap.
    static func start(boundFor: @escaping (pid_t) -> Void, ended: @escaping (String) -> Void) -> TypingKeyTap? {
        let tap = TypingKeyTap(boundFor: boundFor, ended: ended)
        tap.link.tap = tap
        let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged]
        // Retained for the callback until `stop` lets go of it on the tap's thread.
        let info = Unmanaged.passRetained(tap.link)
        guard let port = CGEvent.tapCreate(tap: .cgAnnotatedSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: types.reduce(CGEventMask(0)) { $0 | CGEventMask(1) << $1.rawValue },
                                           callback: callback, userInfo: info.toOpaque()) else {
            info.release()
            return nil
        }
        tap.link.open(port)
        let loop = EventTapThread.shared.loop
        let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(loop, source, .commonModes)
        CFRunLoopWakeUp(loop)
        CGEvent.tapEnable(tap: port, enable: true)
        tap.source = source
        return tap
    }

    /// Until when a key bound for another app waits, in seconds since the Mac started. Nil for no key.
    func hold(until time: TimeInterval?) { link.hold(until: time) }

    /// The next key for the field, which has the keys again. Once it is nil the keys go on as they are typed.
    func nextKey() -> WaitingKey? { link.nextKey() }

    /// Sends the keys that wait to the app in front, and holds no more. Answers how many went down.
    @discardableResult
    func giveBack() -> Int { link.giveBackKeys() }

    /// Keys still waiting go to the app in front.
    func stop() {
        guard let port = link.close() else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        link.giveBackKeys()
        let loop = EventTapThread.shared.loop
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
    final class Link: @unchecked Sendable {
        private struct State {
            var waiting = WaitingKeys<WaitingKey>()
            var holdsUntil: TimeInterval?
            var port: CFMachPort?
        }
        private let state = OSAllocatedUnfairLock(uncheckedState: State())
        weak var tap: TypingKeyTap?

        var isOpen: Bool { state.withLockUnchecked { $0.port != nil } }
        func open(_ port: CFMachPort) { state.withLockUnchecked { $0.port = port } }
        func hold(until time: TimeInterval?) { state.withLockUnchecked { $0.holdsUntil = time } }
        func nextKey() -> WaitingKey? { state.withLockUnchecked { $0.waiting.next(for: .max) } }

        /// The port, once: after this every key is left alone.
        func close() -> CFMachPort? {
            state.withLockUnchecked { state in
                defer { state.port = nil }
                return state.port
            }
        }

        @discardableResult
        func giveBackKeys() -> Int {
            let keys = state.withLockUnchecked { state in
                state.holdsUntil = nil
                return state.waiting.endToGiveBack(.max)
            }
            LiveKeyTap.giveBack(keys)
            return keys.count(where: \.isDown)
        }

        /// The event, or nil when it waits.
        func pass(_ event: CGEvent, isDown: Bool, at now: TimeInterval = ProcessInfo.processInfo.systemUptime) -> CGEvent? {
            guard event.getIntegerValueField(.eventSourceUserData) != LiveKeyTap.givenBack else {
                state.withLockUnchecked { $0.waiting.cameBack() }
                return event
            }
            let target = pid_t(truncatingIfNeeded: event.getIntegerValueField(.eventTargetUnixProcessID))
            let isForAnotherApp = target > 0 && target != getpid()
            let keyCode = UInt32(truncatingIfNeeded: event.getIntegerValueField(.keyboardEventKeycode))
            let (waits, press) = state.withLockUnchecked { state -> (Bool, Int?) in
                guard state.port != nil, let copy = event.copy() else { return (false, nil) }
                var press: Int?
                let mayWait = isDown && isForAnotherApp && state.holdsUntil.map { now < $0 } == true
                if mayWait, !state.waiting.isWaiting { press = state.waiting.pressed(at: now) }
                let key = WaitingKey(event: copy, isDown: isDown, fieldFlags: event.modifierFlags)
                // A key held down since before the app came forward repeats for the field too.
                if state.waiting.take(key, keyCode: keyCode, isDown: isDown, isRepeat: false) { return (true, press) }
                if !isDown { state.waiting.released(keyCode) }
                if state.waiting.followsKeysGoingBack() {
                    LiveKeyTap.giveBack([key])
                    return (true, nil)
                }
                return (false, nil)
            }
            if let press { startedWaiting(press, for: target) }
            return waits ? nil : event
        }

        private func startedWaiting(_ press: Int, for target: pid_t) {
            EventTapThread.onMain { self.tap?.boundFor(target) }
            let late = CFRunLoopTimerCreateWithHandler(nil, CFAbsoluteTimeGetCurrent() + TypingKeyTap.limit, 0, 0, 0) { _ in
                self.endIfWaiting(press)
            }
            CFRunLoopAddTimer(EventTapThread.shared.loop, late, .commonModes)
        }

        private func endIfWaiting(_ press: Int) {
            guard state.withLockUnchecked({ $0.waiting.lastPress == press && $0.waiting.isWaiting }) else { return }
            let count = giveBackKeys()
            Log.write("[focus] \(count) held letters went to the app in front: the field did not have the keys back in time")
        }

        /// A shortcut's modifier went down: the person may be leaving, so no key waits until the main thread says so again.
        func flagsChanged(_ held: NSEvent.ModifierFlags) {
            guard !held.isDisjoint(with: TypingHold.shortcutModifiers) else { return }
            hold(until: nil)
        }

        func end(_ reason: String) {
            guard isOpen else { return }
            giveBackKeys()
            EventTapThread.onMain { self.tap?.turnedOff(reason) }
        }
    }

    private static let callback: CGEventTapCallBack = { _, type, event, info in
        guard let info else { return Unmanaged.passUnretained(event) }
        let link = Unmanaged<Link>.fromOpaque(info).takeUnretainedValue()
        switch type {
        case .keyDown, .keyUp: return link.pass(event, isDown: type == .keyDown).map(Unmanaged.passUnretained)
        case .flagsChanged: link.flagsChanged(event.modifierFlags)
        case .tapDisabledByTimeout: link.end("too slow")
        case .tapDisabledByUserInput: link.end("user input")
        default: break
        }
        return Unmanaged.passUnretained(event)
    }
}
