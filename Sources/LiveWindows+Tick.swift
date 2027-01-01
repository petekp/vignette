import AppKit
import QuartzCore

extension LiveWindows {
    func start() {
        guard link == nil, !NSScreen.screens.isEmpty else { return }
        link = ScreenLink(self, #selector(tick))
        monitors = [
            GlobalEvents.shared.add(matching: [.leftMouseDown, .leftMouseUp, .leftMouseDragged, .rightMouseDown, .keyDown]) { [weak self] event in
                MainActor.assumeIsolated { self?.input(event) }
            },
        ]
        let workspace = NSWorkspace.shared.notificationCenter
        observers = [
            (workspace, workspace.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier
                MainActor.assumeIsolated { self?.activated(pid) }
            }),
            (NotificationCenter.default, NotificationCenter.default.addObserver(forName: FocusReturn.handingBack, object: nil, queue: nil) { [weak self] note in
                guard let app = note.object as? NSRunningApplication else { return }
                MainActor.assumeIsolated { self?.keysGoingBack(to: app) }
            }),
            (workspace, workspace.addObserver(forName: NSWorkspace.didTerminateApplicationNotification, object: nil, queue: .main) { [weak self] note in
                guard let pid = (note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication)?.processIdentifier else { return }
                MainActor.assumeIsolated { _ = self?.askedForTree.remove(pid) }
            }),
        ]
    }

    func stop() {
        link?.invalidate()
        link = nil
        for observer in watchers.values {
            CFRunLoopRemoveSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(observer), .defaultMode)
        }
        watchers = [:]
        monitors.forEach(GlobalEvents.shared.remove)
        monitors = []
        for (center, observer) in observers { center.removeObserver(observer) }
        observers = []
        askedForTree = []
    }

    /// Asks the window's app to say when the window moves or changes size, and when it opens a window or a sheet, which
    /// comes up over the marks. The notifications arrive on the main run loop; registering waits on the app, so it runs
    /// on the window's queue.
    func watch(_ window: Tracked) {
        let pid = window.pid, id = window.id
        let observer: AXObserver
        if let existing = watchers[pid] {
            observer = existing
        } else {
            var created: AXObserver?
            let callback: AXObserverCallback = { _, element, name, refcon in
                guard let refcon else { return }
                let owner = Unmanaged<LiveWindows>.fromOpaque(refcon).takeUnretainedValue()
                var pid: pid_t = 0
                let opened = [kAXWindowCreatedNotification, kAXSheetCreatedNotification].contains(name as String)
                    && AXUIElementGetPid(element, &pid) == .success
                MainActor.assumeIsolated {
                    if opened { owner.sinkClear { $0.pid == pid } }
                    owner.activeUntil = max(owner.activeUntil, CACurrentMediaTime() + 0.6)
                }
            }
            guard AXObserverCreate(pid, callback, &created) == .success, let created else { return }
            CFRunLoopAddSource(CFRunLoopGetMain(), AXObserverGetRunLoopSource(created), .defaultMode)
            watchers[pid] = created
            observer = created
        }
        let refcon = Unmanaged.passUnretained(self).toOpaque()
        nonisolated(unsafe) let box = observer
        window.queue.async { [weak self] in
            guard let app = WindowAccessibility.app(pid) else { return }
            let elements = (WindowAccessibility.attribute(app, kAXWindowsAttribute) as? [AXUIElement]) ?? []
            guard let element = elements.first(where: { WindowAccessibility.windowID($0) == id }) else { return }
            let added = [kAXMovedNotification, kAXResizedNotification].map { AXObserverAddNotification(box, element, $0 as CFString, refcon) }
            let owner = self
            nonisolated(unsafe) let found = element
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    owner?.windows[id]?.element = found
                    owner?.windows[id]?.tellsOfMoves = added.allSatisfy { [.success, .notificationAlreadyRegistered].contains($0) }
                }
            }
            for name in [kAXWindowCreatedNotification, kAXSheetCreatedNotification] {
                AXObserverAddNotification(box, app, name as CFString, refcon)
            }
        }
    }

    private func input(_ event: NSEvent) {
        switch event.type {
        case .leftMouseDown:
            buttonDown = true
            pressed(at: NSEvent.mouseLocation)
        case .leftMouseUp:
            buttonDown = false
            minimiseButtonReleased()
        case .keyDown:
            keyPressed(in: NSWorkspace.shared.frontmostApplication?.processIdentifier)
            let modifiers = event.modifierFlags.intersection(.deviceIndependentFlagsMask).subtracting([.capsLock, .function, .numericPad])
            // A key without ⌘ moves no window; one that moves it through its app is heard by `watch`.
            guard modifiers.contains(.command) else { return }
            if event.keyCode == 46, modifiers == .command { minimising(NSWorkspace.shared.frontmostApplication?.processIdentifier) }
        default: break
        }
        activeUntil = max(activeUntil, CACurrentMediaTime() + 0.6)
    }

    /// The window's app is about to raise its windows over their overlays: they float until it has,
    /// so the marks are not missing for a frame.
    func activated(_ pid: pid_t?) {
        if pid == ProcessInfo.processInfo.processIdentifier {
            // Vignette comes forward for a comment's keys too, and then none of its windows comes over the marks.
            let titled = Self.titledWindows().map { StateReport.flipped($0.frame) }
            sinkClear { $0.reach.contains { part in titled.contains(where: part.intersects) } }
        } else {
            sinkClear { $0.pid != pid }
        }
        lift(pid, .activating) { $0.lift?.cause != .keysBack }
    }

    /// The keys are going back to `app`. The overlay of its front window floats until the app has had time to bring
    /// that window forward, and does not wait for `activated` (`Lift.Cause.keysBack`). Its windows behind keep
    /// covering their marks.
    func keysGoingBack(to app: NSRunningApplication) {
        let pid = app.processIdentifier
        guard let front = WindowList.front(of: pid) else { return }
        lift(pid, .keysBack) { $0.id == front }
        // The level would go to the window server only as this turn of the run loop ends, which may be after the app's
        // window is in front: what sends a comment runs in the same turn.
        CATransaction.flush()
    }

    private func lift(_ pid: pid_t?, _ cause: Lift.Cause, only: (Tracked) -> Bool = { _ in true }) {
        activeUntil = CACurrentMediaTime() + 1
        lift(windows.values.filter { $0.pid == pid && $0.host == nil && $0.onScreen && !$0.isOverVeil && $0.lift?.cause != .clear && only($0) }, cause)
    }

    /// Floats the overlays, in front of what is there or just behind the overlay `front`.
    func lift(_ raised: [Tracked], _ cause: Lift.Cause, behind front: CGWindowID? = nil) {
        let now = CACurrentMediaTime()
        // The veil's panel goes between them (`LiveInk.keepVeilOverWindows`).
        let backmost = backmostOverVeil ?? front
        for window in raised {
            window.overlay.level = Lift.level
            if let backmost { window.overlay.order(.below, relativeTo: Int(backmost)) }
            window.lift = Lift(cause: cause, since: now)
        }
        guard !raised.isEmpty else { return }
        orderChanged()
        onLifted?()
    }

    /// ⌘M: the frontmost app's front window goes to the Dock, and its marks fade at once rather than
    /// trail the genie.
    private func minimising(_ pid: pid_t?) {
        guard let pid, let id = WindowList.front(of: pid), let window = windows[id] else { return }
        fadeForMinimise(window)
    }

    /// A release on a window's minimise button, which Accessibility names.
    private func minimiseButtonReleased() {
        let mouse = NSEvent.mouseLocation
        let point = CGPoint(x: mouse.x, y: StateReport.primaryHeight - mouse.y)
        guard let window = windows.values.first(where: { $0.onScreen && $0.frame.contains(point) && point.y - $0.frame.minY < 60 }) else { return }
        let pid = window.pid, id = window.id
        window.queue.async { [weak self] in
            var hit: AXUIElement?
            guard let app = WindowAccessibility.app(pid),
                  AXUIElementCopyElementAtPosition(app, Float(point.x), Float(point.y), &hit) == .success, let element = hit,
                  WindowAccessibility.attribute(element, kAXSubroleAttribute) as? String == kAXMinimizeButtonSubrole as String else { return }
            let owner = self
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard let self = owner, let window = self.windows[id] else { return }
                    self.fadeForMinimise(window)
                }
            }
        }
    }

    private func fadeForMinimise(_ window: Tracked) {
        onMoved?(Set(window.pins.map(\.mark.id)))
        window.minimisingSince = CACurrentMediaTime()
        fadeOut(window, duration: Settings.shared.motionUI.liveInkHideFade)
        Log.write("[live-ink] window=\(window.id) minimising")
    }

    /// The least time between two looks at rest. A display link asked for ten ticks a second gives some of them up to
    /// 20 ms early, and waiting a whole tenth of a second would skip those and look only every 0.2 s.
    static let leastRest: CFTimeInterval = 0.08
    /// How long a popover that went along with a moving box has stood still before a look at rest.
    static let noteRest: CFTimeInterval = 0.05

    /// The windows on the screen. A tick reads them once, and again after it ordered an overlay (`orderChanged`).
    func windowList() -> [[String: Any]] {
        if let tickList { return tickList }
        let list = reader.onScreen()
        if isTicking { tickList = list }
        return list
    }

    func orderChanged() { tickList = nil }

    @objc private func tick(_ link: CADisplayLink) {
        let now = CACurrentMediaTime()
        // The release of a press that takes the keys from a comment is often not heard.
        if buttonDown, !CGEventSource.buttonState(.combinedSessionState, button: .left) {
            buttonDown = false
            activeUntil = max(activeUntil, now + 0.6)
        }
        // Marks waiting for their window to land are let back as soon as it has. A window off the
        // screen is waited on at the idle rate.
        if windows.values.contains(where: { $0.onScreen && $0.isAway }) { activeUntil = max(activeUntil, now + 0.1) }
        // The overlay of a window of Vignette's own leaves it while over the veil, and only a tick moves it then.
        let followsOwnWindow = windows.values.contains { $0.host != nil && $0.overlay.parent == nil && $0.onScreen }
        let active = buttonDown || followsOwnWindow || now < activeUntil
        // At rest the windows are looked at ten times a second, which still catches one moved by a
        // script or another app.
        guard active || now - lastIdleTick >= Self.leastRest else { return }
        // macOS has a read of the window list wait until the last move of a popover's window is on the screen, up to a whole
        // refresh. A read on another thread can hold the main one up for half a second.
        guard active || now - noteMovedAt >= Self.noteRest || !windows.values.allSatisfy(\.tellsOfMoves) else { return }
        lastIdleTick = now
        self.link?.rate = active ? .default : CAFrameRateRange(minimum: 8, maximum: 15, preferred: 10)
        guard !hasJustPlaced else { return hasJustPlaced = false }
        look(at: now)
    }

    /// Looks where the windows are, and which of them cover the marks.
    func look(at now: CFTimeInterval = CACurrentMediaTime()) {
        isTicking = true
        defer {
            isTicking = false
            tickList = nil
        }
        let shown = windowList().filter { WindowList.id($0).map { windows[$0] != nil } == true }
        let away = Set(windows.keys).subtracting(shown.compactMap(WindowList.id))
        var seen = Set<CGWindowID>()
        for info in shown + reader.describe(Array(away)) {
            guard let id = WindowList.id(info), let window = windows[id] else { continue }
            seen.insert(id)
            update(window, info: info, now: now)
        }
        let closed = windows.values.filter { !seen.contains($0.id) }
        for window in closed {
            windows[window.id] = nil
            covered.subtract(window.pins.map(\.mark.id))
            coveredByWindows.subtract(window.pins.map(\.mark.id))
            Log.write("[live-ink] window=\(window.id) closed marks=\(window.pins.count)")
        }
        let gone = closed.flatMap { window in
            window.pins.map { Self.translated($0.mark, by: CGVector(dx: window.frame.minX, dy: window.frame.minY)) }
        }
        if !gone.isEmpty {
            onMoved?(Set(gone.map(\.id)))
            onGone?(gone)
        }
        // After `onGone`, which may hang the note elsewhere: an overlay that closes takes a note hung from it along.
        closed.forEach { $0.overlay.close() }
        if !closed.isEmpty { orderChanged() }
        if now - lastCoverLook >= Self.coverLook { lookForCovered() }
        if windows.isEmpty { stop() }
    }

    private func update(_ window: Tracked, info: [String: Any], now: CFTimeInterval) {
        let onScreen = info[kCGWindowIsOnscreen as String] as? Bool ?? false
        if onScreen != window.onScreen {
            window.onScreen = onScreen
            onMoved?(Set(window.pins.map(\.mark.id)))
            if onScreen {
                // Back from the Dock, another Space or a hidden app: the marks come back once the
                // window has landed.
                orderAbove(window)
                window.minimisingSince = nil
                window.showFrom = now + Self.landing
                lastCoverLook = 0
                fadeOut(window, duration: 0)
                activeUntil = max(activeUntil, now + 0.6)
            } else {
                if window.isOverVeil { sink(window) }
                window.lift = nil
                // A child is ordered out with its window, and back in with it.
                if window.overlay.parent == nil {
                    window.overlay.orderOut(nil)
                    orderChanged()
                }
            }
            Log.write("[live-ink] window=\(window.id) \(onScreen ? "back" : "away")")
        }
        guard onScreen, let frame = WindowList.bounds(info) else { return }
        if frame != window.frame {
            follow(window, to: frame)
        } else if window.moved, now >= activeUntil, !buttonDown {
            window.moved = false
            window.overlay.marks.readScreenBehindPins()
        }
        keepInPlace(window, now: now)
        if let since = window.minimisingSince, now - since > 1 {
            // Still on screen a second after ⌘M: the app did not minimise it.
            window.minimisingSince = nil
            window.showFrom = now
        }
        showAgain(window, now: now)
    }

    /// Takes the marks along to where the window is now.
    func follow(_ window: Tracked, to frame: CGRect) {
        guard frame != window.frame else { return }
        onMoved?(Set(window.pins.map(\.mark.id)))
        let resized = frame.size != window.frame.size
        window.frame = frame
        if resized {
            activeUntil = max(activeUntil, CACurrentMediaTime() + 0.6)
            fitMarks(window)
            fitOverlay(window)
        } else {
            window.overlay.move(over: frame)
        }
        window.moved = true
    }

    /// Orders the overlay back above its window when another app's window, or the window's own app
    /// raising it, came between them. Only the window's own app's windows may sit between the two:
    /// a titled window has a small window of its own over its title bar, and a sheet is a window too.
    func keepInPlace(_ window: Tracked, now: CFTimeInterval) {
        // AppKit keeps a child above its window. Over the veil the overlay is no child.
        guard window.host == nil || window.isOverVeil else { return }
        let mine = CGWindowID(window.overlay.windowNumber)
        let list = windowList()
        // A sheet that closed since this tick began. Every window is over it then.
        guard list.contains(where: { WindowList.id($0) == window.id }) else { return }
        let infos = WindowList.above(window.id, in: list), above = infos.compactMap(WindowList.id)
        giveWay(window, above: above, infos: infos, now: now)
        if let lift = window.lift {
            // Vignette's own panels at the normal level, such as the answer's dismiss button, are not
            // another app's windows.
            let own = ProcessInfo.processInfo.processIdentifier
            let others = infos.filter { $0[kCGWindowNumber as String] as? CGWindowID != mine }
            let covered = others.contains {
                let owner = $0[kCGWindowOwnerPID as String] as? pid_t
                return ($0[kCGWindowLayer as String] as? Int) == 0 && owner != window.pid && owner != own
                    && WindowList.bounds($0).map { $0.intersects(window.frame) } == true
            }
            let over = switch lift.cause {
            case .overVeil: Self.windows(others, covering: window.extents())
            case .clear: Self.windows(others, covering: window.reach)
            case .activating, .keysBack: Set<CGWindowID>()
            }
            // Ordered in while one Space slid to another, it may be on the one that left, where only a new order fetches it.
            let isElsewhere = lift.cause == .clear && !above.contains(mine)
            guard isElsewhere || lift.ends(coveredByAnotherApp: covered, marksCoveredBy: over, at: now) else { return }
            if window.isOverVeil {
                sink(window)
            } else {
                lower(window)
                giveWay(window, now: now)
                floatIfClear(window, now: now)
            }
            return
        }
        var inPlace = false
        if let index = above.lastIndex(of: mine) {
            let between = Set(above[(index + 1)...])
            inPlace = infos.allSatisfy {
                ($0[kCGWindowNumber as String] as? CGWindowID).map(between.contains) != true || ($0[kCGWindowOwnerPID as String] as? pid_t) == window.pid
            }
        }
        if !inPlace {
            window.overlay.order(.above, relativeTo: Int(window.id))
            orderChanged()
            window.reorders += 1
            giveWay(window, now: now, wasBehind: !above.contains(mine))
        }
        floatIfClear(window, now: now)
    }
}
