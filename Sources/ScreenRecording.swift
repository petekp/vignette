import AppKit

/// Screen Recording, which live ink's asks need to capture the window under the ink. Nothing else in
/// Vignette needs it: setup's picture of its own window is ScreenCaptureKit's capture of the app's
/// own windows, which needs no permission.
@MainActor
enum ScreenRecording {
    /// Whether the app may record the screen, for the polls in setup and Settings and for the chord.
    /// macOS's answer takes about 9 ms, more than a frame at 120 Hz, so this returns the last answer
    /// and asks again on a background queue. An answer older than `freshFor` is read here instead:
    /// the polls keep it fresh, and the first read after a pause is the one that waits.
    static var granted: Bool {
        if let known, CACurrentMediaTime() - known.at < freshFor {
            refresh()
            return known.value
        }
        let value = CGPreflightScreenCaptureAccess()
        known = (value, CACurrentMediaTime())
        return value
    }

    private static var known: (value: Bool, at: CFTimeInterval)?
    private static var refreshing = false
    private static let freshFor: CFTimeInterval = 2
    private static let queue = DispatchQueue(label: "screen-recording", qos: .utility)

    private static func refresh() {
        guard !refreshing else { return }
        refreshing = true
        queue.async {
            let value = CGPreflightScreenCaptureAccess()
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    known = (value, CACurrentMediaTime())
                    refreshing = false
                }
            }
        }
    }

    /// Raises macOS's own alert, which it shows once for an app; after that this does nothing, and the
    /// row under the switch opens the pane. Only a switch the person turned on calls this.
    static func request() {
        guard !CGPreflightScreenCaptureAccess() else { return }
        Log.write("[live-ink] asking for Screen Recording")
        _ = CGRequestScreenCaptureAccess()
    }

    static func openSystemSettings() {
        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_ScreenCapture")!)
    }
}
