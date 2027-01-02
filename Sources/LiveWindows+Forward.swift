import AppKit

// MARK: Bringing a window to the person

extension LiveWindows {
    /// The titles of `windows`, but for those without one. Without Screen Recording other apps' windows have none.
    func titles(of windows: [Tracked]) -> [CGWindowID: String] {
        let listed = reader.describe(windows.filter { $0.host == nil }.map(\.id)).compactMap { info in
            WindowList.id(info).flatMap { id in (info[kCGWindowName as String] as? String).map { (id, $0) } }
        }
        let own = windows.compactMap { window in window.host.map { (window.id, $0.title) } }
        return Dictionary(listed + own) { first, _ in first }.filter { !$0.value.isEmpty }
    }

    /// The window the mark is on.
    func tracked(under id: Mark.ID) -> Tracked? { window(of: id).flatMap { windows[$0] } }

    /// Brings `window` in front of the others, out of the Dock and from another Space too. Without the whole Accessibility
    /// permission macOS lets Vignette bring its app forward and not choose among the app's windows.
    func bringForward(_ window: Tracked) {
        if let host = window.host {
            if host.isMiniaturized { host.deminiaturize(nil) }
            host.makeKeyAndOrderFront(nil)
            NSApp.activate(ignoringOtherApps: true)
            return
        }
        let pid = window.pid, id = window.id, wasOnScreen = window.onScreen
        nonisolated(unsafe) let known = window.element
        window.queue.async {
            let isRaised = WindowAccessibility.raise(id, of: pid, known: known)
            DispatchQueue.main.async { MainActor.assumeIsolated { Self.bringForward(pid, isRaised: isRaised, wasOnScreen: wasOnScreen) } }
        }
    }

    /// Asks whether the app closed `window` and keeps it, as AppKit does with one it is not told to release: it is on no Space,
    /// and its app does not name it. False when that cannot be told.
    func isClosedAndKept(_ window: Tracked, then: @escaping @MainActor (Bool) -> Void) {
        let id = window.id, pid = window.pid, isNamed = reader.isNamedByItsApp
        guard window.host == nil, !window.onScreen, reader.isOnASpace(id) == false else { return then(false) }
        window.queue.async {
            let isKept = isNamed(id, pid) == false
            DispatchQueue.main.async { MainActor.assumeIsolated { then(isKept) } }
        }
    }

    /// Takes pin `id` off its window, and the pin goes on as if that had closed.
    func letGo(of id: Mark.ID) {
        guard let (mark, window) = placed(id) else { return }
        remove([id])
        onMoved?([id])
        onGone?([Self.translated(mark, by: CGVector(dx: window.frame.minX, dy: window.frame.minY))])
    }

    private static func bringForward(_ pid: pid_t, isRaised: Bool, wasOnScreen: Bool) {
        guard let app = NSRunningApplication(processIdentifier: pid) else { return }
        if app.isHidden { app.unhide() }
        let isActivated = app.activate(options: isRaised ? [] : .activateAllWindows)
        Log.write("[live-ink] bringing forward pid=\(pid) raised=\(isRaised) activated=\(isActivated)")
        // Opened again, as from the Dock, an app brings back a window it has there.
        guard !isActivated || (!isRaised && !wasOnScreen), let url = app.bundleURL else { return }
        NSWorkspace.shared.openApplication(at: url, configuration: NSWorkspace.OpenConfiguration())
    }
}
