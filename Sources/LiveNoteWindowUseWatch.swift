import AppKit

/// Hears the person press, scroll and type while sent notes wait for their sessions' turns, for `LiveNoteWindowUse`.
/// It listens only while a note's window can be compared at its turn's end and the person has not used it yet.
/// Key presses are counted rather than heard, since macOS reports them only with the Accessibility permission.
@MainActor
final class LiveNoteWindowUseWatch {
    private static let lookEvery: TimeInterval = 0.5
    /// One scroll is many events, and each asks the window server what is under the pointer.
    private static let scrollEvery: TimeInterval = 0.25

    private(set) var use = LiveNoteWindowUse()
    private var pointer: Any?
    private var timer: Timer?
    private var isLooking = false
    private var lastScroll: TimeInterval = 0

    /// The windows of the notes waiting now, by request.
    func follow(_ windows: [String: CGWindowID]) {
        guard windows != use.windows else { return }
        use.follow(windows)
        listen()
    }

    private func listen() {
        guard use.isListening else {
            if let pointer { GlobalEvents.shared.remove(pointer) }
            pointer = nil
            timer?.invalidate()
            timer = nil
            return
        }
        guard pointer == nil else { return }
        let kinds: NSEvent.EventTypeMask = [.leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]
        pointer = GlobalEvents.shared.add(matching: kinds) { [weak self] event in self?.heard(event) }
        timer = Timer.scheduledTimer(withTimeInterval: Self.lookEvery, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated { self?.lookAtKeys() }
        }
    }

    private func heard(_ event: NSEvent) {
        let isScroll = event.type == .scrollWheel
        if isScroll {
            // A scroll that coasts goes to the window it began in, wherever the pointer is by then.
            let isMoving = event.scrollingDeltaX != 0 || event.scrollingDeltaY != 0
            guard event.momentumPhase.isEmpty, isMoving, event.timestamp - lastScroll >= Self.scrollEvery else { return }
            lastScroll = event.timestamp
        }
        guard let window = window(under: NSEvent.mouseLocation) else { return }
        use.used(window, by: isScroll ? .scroll : .press)
        listen()
    }

    /// The followed window that a press at `point` goes to. Vignette's own panels take theirs. The small window
    /// macOS 15 puts over a title bar does not.
    private func window(under point: NSPoint) -> CGWindowID? {
        let followed = Set(use.windows.values)
        let top = NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: 0)
        if followed.contains(CGWindowID(clamping: top)) { return CGWindowID(clamping: top) }
        guard top > 0, NSApp.window(withWindowNumber: top) == nil else { return nil }
        let next = CGWindowID(clamping: NSWindow.windowNumber(at: point, belowWindowWithWindowNumber: top))
        guard followed.contains(next), let frame = WindowList.describe([CGWindowID(clamping: top)]).first.flatMap(WindowList.bounds),
              !WindowList.canCover(frame) else { return nil }
        return next
    }

    private func lookAtKeys() {
        guard !isLooking else { return }
        let (presses, now) = (KeyQuiet.presses, ProcessInfo.processInfo.systemUptime)
        let isModifierHeld = !NSEvent.modifierFlags.isDisjoint(with: [.command, .control, .option])
        let goToVignette = NSApp.windows.contains { $0.isKeyWindow }
        guard !isModifierHeld, !goToVignette, let app = NSWorkspace.shared.frontmostApplication?.processIdentifier else {
            return use.look(at: nil, presses: presses, now: now)
        }
        isLooking = true
        let own = ProcessInfo.processInfo.processIdentifier
        Task { @MainActor [weak self] in
            // The window list can take several milliseconds, a frame's time on the main thread.
            let front = await Task.detached(priority: .utility) {
                let infos = CGWindowListCopyWindowInfo([.optionOnScreenOnly], kCGNullWindowID) as? [[String: Any]] ?? []
                return LiveNoteWindowUse.front(of: app, in: infos, own: own)
            }.value
            guard let self else { return }
            isLooking = false
            use.look(at: front, presses: presses, now: now)
            listen()
        }
    }
}
