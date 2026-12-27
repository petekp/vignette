import AppKit

/// A global mouse monitor that fires only for clicks outside every window of this app. Global
/// monitors also report clicks on this app's own floating windows, so the topmost window under the
/// cursor is checked before the handler runs.
///
/// One instance holds one monitor, and the token never leaves this file: the stack and the
/// annotator each own one and say only when to start and stop.
@MainActor
final class OutsideClick {
    private var monitor: Any?

    /// Starts watching, replacing whatever this holder was watching.
    ///
    /// `settling` ignores clicks for that long after this call. The check below asks the window
    /// server which window is under the cursor, and a window ordered in a moment ago is not in that
    /// answer yet, so a press on it reads as a press on whatever was behind it. A caller that starts
    /// watching in the same turn as it orders its window in has to wait out that gap.
    func start(settling: TimeInterval = 0, _ handler: @escaping () -> Void) {
        stop()
        let watching = Date().addingTimeInterval(settling)
        monitor = NSEvent.addGlobalMonitorForEvents(matching: [.leftMouseDown, .rightMouseDown]) { event in
            if Date() < watching { return }
            let number = NSWindow.windowNumber(at: NSEvent.mouseLocation, belowWindowWithWindowNumber: 0)
            if NSApp.window(withWindowNumber: number) != nil { return }
            if Self.leadsAway(event.type, holding: event.modifierFlags, onLevel: Self.level(of: number)) {
                FocusReturn.shared.windowPressed()
            }
            handler()
        }
    }

    /// Whether macOS brings the pressed window's app forward, and the person means to go there. The desktop,
    /// the Dock, the menu bar and system panels are on other levels than an app's windows.
    static func leadsAway(_ press: NSEvent.EventType, holding modifiers: NSEvent.ModifierFlags, onLevel level: Int?) -> Bool {
        press == .leftMouseDown && !modifiers.contains(.command) && level == NSWindow.Level.normal.rawValue
    }

    private static func level(of window: Int) -> Int? {
        let found = CGWindowListCopyWindowInfo([.optionIncludingWindow], CGWindowID(window)) as? [[String: Any]]
        return found?.first?[kCGWindowLayer as String] as? Int
    }

    /// Stops watching. A no-op when nothing is installed, so a caller may stop what it never started.
    func stop() {
        if let monitor { NSEvent.removeMonitor(monitor) }
        monitor = nil
    }
}
