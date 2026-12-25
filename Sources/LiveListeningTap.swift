import AppKit

/// A listen-only event tap at the head of the session's taps that hears keys or changes of modifiers,
/// whichever app has the keys and whatever menu is open, and before macOS acts on a shortcut of its own. It drops and delays nothing. macOS gives a
/// listen-only tap on keys only to a process with listen access (`CGPreflightListenEventAccess`), so
/// it is made only once that answers true, which never prompts. Its callback runs on `EventTapThread`
/// and only hands a copy of each event to the main thread.
@MainActor
final class LiveListeningTap {
    private let link = Link()
    private var source: CFRunLoopSource?
    private let heard: (NSEvent) -> Void

    private init(heard: @escaping (NSEvent) -> Void) {
        self.heard = heard
    }

    /// Nil when macOS refuses the tap.
    static func start(tag: String, for types: [CGEventType], _ heard: @escaping (NSEvent) -> Void) -> LiveListeningTap? {
        let tap = LiveListeningTap(heard: heard)
        tap.link.tap = tap
        tap.link.tag = tag
        let info = Unmanaged.passRetained(tap.link)
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly,
                                           eventsOfInterest: types.reduce(CGEventMask(0)) { $0 | CGEventMask(1) << $1.rawValue },
                                           callback: callback, userInfo: info.toOpaque()) else {
            info.release()
            return nil
        }
        tap.link.port = port
        let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(EventTapThread.shared.loop, source, .commonModes)
        CFRunLoopWakeUp(EventTapThread.shared.loop)
        CGEvent.tapEnable(tap: port, enable: true)
        tap.source = source
        return tap
    }

    func stop() {
        guard let port = link.takePort() else { return }
        CGEvent.tapEnable(tap: port, enable: false)
        let loop = EventTapThread.shared.loop
        if let source { CFRunLoopRemoveSource(loop, source, .commonModes) }
        CFMachPortInvalidate(port)
        source = nil
        // A callback under way finishes before a block queued on its thread runs.
        let info = Unmanaged.passUnretained(link)
        CFRunLoopPerformBlock(loop, CFRunLoopMode.commonModes.rawValue) { info.release() }
        CFRunLoopWakeUp(loop)
    }

    isolated deinit {
        stop()
    }

    private func hand(_ event: CGEvent) {
        guard source != nil, let event = NSEvent(cgEvent: event) else { return }
        heard(event)
    }

    /// What the callback reaches from the tap's thread.
    private final class Link: @unchecked Sendable {
        private let lock = NSLock()
        private var _port: CFMachPort?
        weak var tap: LiveListeningTap?
        var tag = ""

        var port: CFMachPort? {
            get { lock.withLock { _port } }
            set { lock.withLock { _port = newValue } }
        }

        func takePort() -> CFMachPort? {
            lock.withLock {
                defer { _port = nil }
                return _port
            }
        }
    }

    /// A copy of a tapped event, which the tap's thread hands to the main thread and no longer touches.
    private struct Copy: @unchecked Sendable {
        let event: CGEvent
    }

    private static let callback: CGEventTapCallBack = { _, type, event, info in
        guard let info else { return Unmanaged.passUnretained(event) }
        let link = Unmanaged<Link>.fromOpaque(info).takeUnretainedValue()
        switch type {
        case .flagsChanged, .keyDown:
            guard let copy = event.copy().map(Copy.init) else { break }
            EventTapThread.onMain { link.tap?.hand(copy.event) }
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // `stop` takes the port before it turns the tap off, which comes here too.
            guard let port = link.port else { break }
            CGEvent.tapEnable(tap: port, enable: true)
            Log.write("[\(link.tag)] listening tap turned off by macOS (\(type == .tapDisabledByTimeout ? "too slow" : "user input")); on again")
        default: break
        }
        return Unmanaged.passUnretained(event)
    }
}
