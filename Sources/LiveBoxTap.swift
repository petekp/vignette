import AppKit

/// Takes the left button's presses on an unsent live comment's box before the app under it hears them, with the drags and
/// the release that follow. Every other press goes on to where it was going.
///
/// It is on only while such a comment is in sight and live ink is not inking, which has a tap of its own (`LiveInkTap`).
/// macOS makes one only for an app trusted for Accessibility. Without it a press goes to the app.
@MainActor
final class LiveBoxTap {
    enum Input {
        case pressed(Mark.ID, LiveBox.Part, CGPoint, clicks: Int)
        case released(CGPoint)
        /// macOS turned the tap off for a while, so a release may have been missed.
        case interrupted
    }

    /// What a press is checked against, kept up to date from the main thread. In global top-left points.
    struct Watch: Equatable {
        /// The open one first, then the newest.
        var boxes: [LiveBox] = []
        /// The popovers' own outlines. Their windows reach further, and are clear there.
        var popovers: [CGRect] = []
        /// Vignette's other windows that take a press.
        var ownWindows: Set<CGWindowID> = []
        /// Vignette's windows that count as any app's do.
        var ownTitled: Set<CGWindowID> = []
        /// The screens, and the part of each that the menu bar and the Dock leave.
        var screens: [CGRect] = []
        var visible: [CGRect] = []
    }

    private let link = Link()
    private var source: CFRunLoopSource?
    private let take: (Input) -> Void

    private init(take: @escaping (Input) -> Void) { self.take = take }

    static func start(taking take: @escaping (Input) -> Void) -> LiveBoxTap? {
        let tap = LiveBoxTap(take: take)
        tap.link.tap = tap
        let mask = [CGEventType.leftMouseDown, .leftMouseDragged, .leftMouseUp].reduce(CGEventMask(0)) { $0 | CGEventMask(1) << $1.rawValue }
        // Retained for the callback until `stop` lets go of it on the tap's thread.
        let info = Unmanaged.passRetained(tap.link)
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .defaultTap,
                                           eventsOfInterest: mask, callback: callback, userInfo: info.toOpaque()) else {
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

    func watch(_ watch: Watch) { link.watch = watch }

    /// Whether a press it took is still down.
    var holdsPress: Bool { link.holdsPress }

    /// The release went elsewhere.
    func forgetPress() { link.forgetPress() }

    /// Where the pointer was at the last event of a press it took. The session's own pointer stays where the press began.
    var pointer: CGPoint? { link.last }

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

    isolated deinit { stop() }

    // MARK: Whose press it is

    /// The box a press at `point` is on, when the window list shows nothing there over it.
    nonisolated static func owner(of point: CGPoint, in watch: Watch, windows list: () -> [[String: Any]], own: pid_t) -> (id: Mark.ID, part: LiveBox.Part)? {
        let hits = watch.boxes.compactMap { box in box.part(at: point).map { (box: box, part: $0) } }
        guard !hits.isEmpty, watch.visible.contains(where: { $0.contains(point) }), !watch.popovers.contains(where: { $0.contains(point) }) else { return nil }
        let windows = list()
        guard !hasMenu(windows, screens: watch.screens) else { return nil }
        let showing = LiveWindows.windows(showingAt: point, in: windows, own: own, ownTitled: watch.ownTitled)
        let hit = hits.first { hit in
            guard let window = hit.box.window else { return true }
            return showing.contains(window)
        }
        guard let hit, !isCovered(point, over: hit.box.window, in: windows, watch: watch, own: own) else { return nil }
        return (hit.box.id, hit.part)
    }

    /// Whether a menu is open anywhere. It holds the pointer, so the press closes it.
    private nonisolated static func hasMenu(_ windows: [[String: Any]], screens: [CGRect]) -> Bool {
        let menuLevel = Int(CGWindowLevelForKey(.popUpMenuWindow))
        return windows.contains { info in
            guard info[kCGWindowLayer as String] as? Int == menuLevel, let frame = WindowList.bounds(info) else { return false }
            return !screens.contains { frame.contains($0) }
        }
    }

    /// Whether a window of Vignette's that takes presses, a prompt of macOS's own or another app's above the Dock's level, is at `point` over `window`.
    private nonisolated static func isCovered(_ point: CGPoint, over window: CGWindowID?, in windows: [[String: Any]], watch: Watch, own: pid_t) -> Bool {
        let dockLevel = Int(CGWindowLevelForKey(.dockWindow))
        // The window list has the pointer itself while the screen is recorded or shared.
        let pointerLevel = Int(CGWindowLevelForKey(.cursorWindow))
        for info in windows {
            guard let id = info[kCGWindowNumber as String] as? CGWindowID, id != window else { return false }
            guard let frame = WindowList.bounds(info), frame.contains(point), (info[kCGWindowAlpha as String] as? Double ?? 1) > 0 else { continue }
            if watch.ownWindows.contains(id) { return true }
            let isOwn = info[kCGWindowOwnerPID as String] as? pid_t == own
            let level = info[kCGWindowLayer as String] as? Int ?? 0
            let isOverTheDock = level >= dockLevel && level < pointerLevel
            let coversScreen = watch.screens.contains { frame.contains($0) }
            if SystemPrompts.isPrompt(info) || (!isOwn && isOverTheDock && !coversScreen) { return true }
        }
        return false
    }

    // MARK: The tap's thread

    final class Link: @unchecked Sendable {
        private let lock = NSLock()
        private var _port: CFMachPort?
        private var _watch = Watch()
        private var _holdsPress = false
        private var _last: CGPoint?
        weak var tap: LiveBoxTap?

        var port: CFMachPort? {
            get { lock.withLock { _port } }
            set { lock.withLock { _port = newValue } }
        }
        var watch: Watch {
            get { lock.withLock { _watch } }
            set { lock.withLock { _watch = newValue } }
        }
        var holdsPress: Bool { lock.withLock { _holdsPress } }
        var last: CGPoint? { lock.withLock { _last } }

        func takePort() -> CFMachPort? {
            lock.withLock {
                defer { _port = nil }
                return _port
            }
        }

        func forgetPress() { lock.withLock { _holdsPress = false } }

        func began(at point: CGPoint) { lock.withLock { (_holdsPress, _last) = (true, point) } }

        /// Takes a drag to `point`. False when the press was not the tap's.
        func moved(to point: CGPoint) -> Bool {
            lock.withLock {
                if _holdsPress { _last = point }
                return _holdsPress
            }
        }

        /// Whether the tap keeps `event` from the app, and what the main thread hears of it.
        func take(_ event: CGEvent, of type: CGEventType, windows: () -> [[String: Any]], own: pid_t) -> (isKept: Bool, input: Input?) {
            let point = event.location
            switch type {
            case .leftMouseDown:
                // A Control-click is the app's right click.
                guard !event.flags.contains(.maskControl), let hit = owner(of: point, in: watch, windows: windows, own: own) else {
                    _ = ended(at: point)
                    return (false, nil)
                }
                began(at: point)
                return (true, .pressed(hit.id, hit.part, point, clicks: Int(event.getIntegerValueField(.mouseEventClickState))))
            case .leftMouseDragged: return (moved(to: point), nil)
            case .leftMouseUp: return ended(at: point) ? (true, .released(point)) : (false, nil)
            default: return (false, nil)
            }
        }

        func ended(at point: CGPoint) -> Bool {
            lock.withLock {
                defer { _holdsPress = false }
                if _holdsPress { _last = point }
                return _holdsPress
            }
        }
    }

    private static let callback: CGEventTapCallBack = { _, type, event, info in
        guard let info else { return Unmanaged.passUnretained(event) }
        let link = Unmanaged<Link>.fromOpaque(info).takeUnretainedValue()
        let pass = Unmanaged.passUnretained(event)
        switch type {
        case .tapDisabledByTimeout, .tapDisabledByUserInput:
            // `stop` takes the port before it turns the tap off, which comes here too.
            guard let port = link.port else { return pass }
            CGEvent.tapEnable(tap: port, enable: true)
            Log.write("[live-ink] box tap turned off by macOS: \(type == .tapDisabledByTimeout ? "too slow" : "user input"); on again")
            if link.ended(at: link.last ?? event.location) { EventTapThread.onMain { link.tap?.handOn(.interrupted) } }
            return pass
        default:
            let (isKept, input) = link.take(event, of: type, windows: { WindowList.onScreen() }, own: getpid())
            if let input { EventTapThread.onMain { link.tap?.handOn(input) } }
            return isKept ? nil : pass
        }
    }

    private func handOn(_ input: Input) {
        guard source != nil else { return }
        take(input)
    }
}
