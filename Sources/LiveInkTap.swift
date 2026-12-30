import AppKit
import os

/// Takes the pointer's presses, drags, releases, moves and scrolls from the window server while live ink is
/// inking, before any app hears them, and hands them to the inking: an active event tap at the
/// session level, which drops each event it takes.
///
/// An open menu holds an event capture, so it hears every press on the screen, whatever window is
/// under the pointer. With the overlay taking the presses, the first press closed a menu
/// being pinned. With this tap the menu stays open and highlights nothing as the pointer passes over its
/// items, and the pointer still moves (measured 2026-10-26 in a VM, on Finder's File menu). The same
/// holds for anything else that closes when a press lands elsewhere. An app hears nothing of the pointer,
/// so it keeps what it showed under it as inking began, such as a link's hover colour.
///
/// It exists only while inking: made as inking starts and stopped as it ends, since while it is on no
/// app on the Mac hears a click. A process that exits takes its taps with it. macOS makes one only for
/// an app trusted for Accessibility, which the chord needs already; without it `start` answers nil and
/// the overlay takes the presses itself.
@MainActor
final class LiveInkTap {
    private let link: Link
    private var source: CFRunLoopSource?
    private let take: (LiveInkOverlay.Input, _ press: Int?) -> Void
    /// macOS turned the tap off for the person's input: the overlay takes the presses from then.
    var onTurnedOff: (() -> Void)?
    /// False once macOS turned it off for the person's input. It stays off for the rest of the inking.
    private(set) var takesPresses = true

    private init(take: @escaping (LiveInkOverlay.Input, _ press: Int?) -> Void) {
        self.take = take
        link = Link()
    }

    /// Taken with `scrolls`. Only the left button's and the moves are handed on. The rest are dropped, since the
    /// overlay lets the pointer through to the app under it.
    private nonisolated static let buttonsAndMoves: [CGEventType] = [
        .leftMouseDown, .leftMouseDragged, .leftMouseUp, .mouseMoved,
        .rightMouseDown, .rightMouseDragged, .rightMouseUp, .otherMouseDown, .otherMouseDragged, .otherMouseUp,
    ]
    /// Scrolls, and the trackpad's gesture events, which `CGEventType` has no case for.
    private static let scrolls: CGEventMask = NSEvent.EventTypeMask([.scrollWheel, .gesture]).rawValue

    /// Starts taking events and handing each to `take`, on the main thread, in global top-left points, a press
    /// with its number when the keys wait for its field (`LiveKeyTap.keysWait`).
    static func start(taking take: @escaping (LiveInkOverlay.Input, _ press: Int?) -> Void) -> LiveInkTap? {
        let tap = LiveInkTap(take: take)
        tap.link.tap = tap
        let mask = buttonsAndMoves.reduce(scrolls) { $0 | CGEventMask(1) << $1.rawValue }
        // Retained for the callback until `stop` lets go of it on the tap's thread.
        let info = Unmanaged.passRetained(tap.link)
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: callback, userInfo: info.toOpaque()) else {
            info.release()
            return nil
        }
        tap.link.port = port
        taken.withLock { $0 = Taken() }
        let source = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(EventTapThread.shared.loop, source, .commonModes)
        CFRunLoopWakeUp(EventTapThread.shared.loop)
        CGEvent.tapEnable(tap: port, enable: true)
        tap.source = source
        return tap
    }

    /// Whether the mouse's left button is down. Read from the hardware's state: the session's, which
    /// `NSEvent.pressedMouseButtons` reads, never counts a press this tap dropped (measured in a VM:
    /// down for the hardware, up for the session, all through a held stroke).
    nonisolated static var isButtonDown: Bool { CGEventSource.buttonState(.hidSystemState, button: .left) }

    /// Where the pointer is, in AppKit's global points, as `NSEvent.mouseLocation` gives them. The
    /// session never hears the moves a tap drops, so `NSEvent.mouseLocation`, an event made with no
    /// source and the HID state all stay where the pointer was when the tap started, through the tap
    /// and after it stops, until the pointer moves again (measured 2026-10-27 in a VM, moving its
    /// virtual mouse). Until then, the last event the tap took is where the pointer is.
    static var pointer: CGPoint {
        let session = NSEvent.mouseLocation
        let held = taken.withLock { $0 }
        guard let last = held.last else { return session }
        let sessionMovedSinceStop = held.sessionAtStop.map { $0 != session } ?? false
        if sessionMovedSinceStop { return session }
        return CGPoint(x: last.x, y: StateReport.primaryHeight - last.y)
    }

    /// What the last tap took: its last press, release or move's location, in global top-left points, and where the
    /// session had the pointer when the tap stopped taking events, nil while it takes them.
    private struct Taken {
        var last: CGPoint?
        var sessionAtStop: CGPoint?
    }

    private nonisolated static let taken = OSAllocatedUnfairLock(initialState: Taken())

    private static func stoppedTaking() {
        taken.withLock { $0.sessionAtStop = NSEvent.mouseLocation }
    }

    func stop() {
        guard let port = link.takePort() else { return }
        Self.stoppedTaking()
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

    /// What the callback reaches from the tap's thread: the port, to turn the tap on again, and the tap,
    /// which it hands events to on the main thread.
    private final class Link: @unchecked Sendable {
        private let lock = NSLock()
        private var _port: CFMachPort?
        weak var tap: LiveInkTap?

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

    /// Runs on the tap's thread, and only makes the keys wait after a press and hands the event on: whatever
    /// else it leads to happens on the main thread, after the window server has the answer to drop it.
    private static let callback: CGEventTapCallBack = { _, type, event, info in
        guard let info else { return Unmanaged.passUnretained(event) }
        let link = Unmanaged<Link>.fromOpaque(info).takeUnretainedValue()
        let point = event.location
        if buttonsAndMoves.contains(type) { taken.withLock { $0.last = point } }
        let input: LiveInkOverlay.Input
        var press: Int?
        switch type {
        case .leftMouseDown:
            input = .pressed(point)
            press = LiveKeyTap.keysWait()
        case .leftMouseDragged: input = .dragged(point)
        case .leftMouseUp: input = .released(point)
        case .mouseMoved: input = .moved(point)
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // `stop` takes the port before it turns the tap off, which comes here too.
            guard let port = link.port else { return Unmanaged.passUnretained(event) }
            if type == .tapDisabledByTimeout {
                // The tap exists only while inking, so it goes back on.
                CGEvent.tapEnable(tap: port, enable: true)
                Log.write("[live-ink] tap turned off by macOS: too slow; on again")
            } else {
                Log.write("[live-ink] tap turned off by macOS: user input; the overlay takes the presses")
                EventTapThread.onMain { link.tap?.turnedOff() }
            }
            return Unmanaged.passUnretained(event)
        default: return nil
        }
        EventTapThread.onMain { [press] in link.tap?.handOn(input, press) }
        return nil
    }

    private func turnedOff() {
        guard source != nil else { return }
        Self.stoppedTaking()
        takesPresses = false
        onTurnedOff?()
    }

    private func handOn(_ input: LiveInkOverlay.Input, _ press: Int?) {
        guard source != nil else { return }
        take(input, press)
    }
}

/// The thread event taps' callbacks run on: `LiveInkTap`'s and `ModifierChord`'s. macOS turns a tap
/// off when its callback is slow to answer, and the main thread can be busy for longer than it waits:
/// in a VM, starting to ink held it for 4.8 s, the tap went off, and the menu under the ink
/// highlighted an item.
final class EventTapThread: Thread, @unchecked Sendable {
    static let shared = EventTapThread()
    private let started = DispatchSemaphore(value: 0)
    private var runLoop: CFRunLoop?

    /// The thread's run loop, once it runs.
    var loop: CFRunLoop {
        if runLoop == nil {
            start()
            started.wait()
        }
        return runLoop!
    }

    private static let forMain = OSAllocatedUnfairLock<[@MainActor @Sendable () -> Void]>(initialState: [])

    /// Runs `work` on the main thread, after what the taps handed over before it. Not on the main queue: `work` may
    /// open a menu, and until that closes the queue would run nothing else, the menu's own work included.
    static func onMain(_ work: @escaping @MainActor @Sendable () -> Void) {
        forMain.withLock { $0.append(work) }
        CFRunLoopPerformBlock(CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue) {
            // The run loop holds back the blocks after this one while a menu `work` opened is up, so a later block
            // runs their work first.
            MainActor.assumeIsolated {
                while let next = forMain.withLock({ $0.isEmpty ? nil : $0.removeFirst() }) { next() }
            }
        }
        CFRunLoopWakeUp(CFRunLoopGetMain())
    }

    private override init() {
        super.init()
        name = "live ink tap"
        qualityOfService = .userInteractive
    }

    override func main() {
        runLoop = CFRunLoopGetCurrent()
        // A port keeps the run loop waiting while no tap's source is on it.
        RunLoop.current.add(Port(), forMode: .common)
        started.signal()
        while true { RunLoop.current.run() }
    }
}
