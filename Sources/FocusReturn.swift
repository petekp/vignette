import AppKit

/// Remembers the last app other than Vignette that was active, so windows we open can hand focus back.
/// Tracked continuously because opening via URL activates Vignette before any window appears.
@MainActor
final class FocusReturn {
    static let shared = FocusReturn()
    private(set) var previousApp: NSRunningApplication? { didSet { previousAppID = previousApp?.processIdentifier } }
    /// Kept, since asking an app for it can wait on macOS for most of a millisecond.
    private(set) var previousAppID: pid_t?
    /// When `previousApp` last became the active app, for the hand-back's log line. Nil for the app
    /// that was in front when Vignette launched.
    private(set) var previousAppSince: Date?
    /// When `restore` last handed the keys to `previousApp`, in seconds of system uptime. The app's
    /// activation follows, and tells nobody it was not the person's.
    private(set) var handedBackAt: TimeInterval?
    /// Vignette's own titled window (Settings, setup, the tweaks) that was key when `sessionStarting` ran.
    /// `restore` goes back to it; going to another app forgets it.
    private weak var ownWindow: NSWindow?
    /// When the person pressed a window of another app that has not come forward yet, in seconds of system uptime.
    private var pressedAt: TimeInterval?
    /// When `restore` first saw the button of that press up. The time macOS gives for the release is no use: 27.3
    /// updates it only twice a second.
    private var releaseSeenAt: TimeInterval?
    /// How long after the button is released that app may take to come forward.
    private static let comesWithin: TimeInterval = 0.25
    /// How often `restore` looks whether the button is up.
    private static let looksEvery: TimeInterval = 0.05
    /// The last app to come forward, when it came by itself while the annotator was open. Kept from its activation, since
    /// asking LaunchServices for the app in front takes 2 to 4 ms of the turn a picture's flight home starts in.
    private var cameByItself: NSRunningApplication?
    private var observer: Any?
    /// Posted just before `restore` hands the keys to the app that is the notification's object.
    static let handingBack = Notification.Name("FocusReturn.handingBack")
    private static let clock: DateFormatter = { let f = DateFormatter(); f.dateFormat = "HH:mm:ss.SSS"; return f }()

    private init() {
        previousApp = NSWorkspace.shared.frontmostApplication
        previousAppID = previousApp?.processIdentifier
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            guard let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication,
                  app != NSRunningApplication.current else { return }
            // NSWorkspace delivers notifications registered with queue: .main on the main thread.
            MainActor.assumeIsolated {
                self?.pressedAt = nil
                self?.cameByItself = nil
                guard TypingKeeper.shared.cameForward(app) else { self?.cameByItself = app; return }
                self?.personWent(to: app)
            }
        }
    }

    /// Only an app the person works in counts. macOS's permission alerts run as apps of their own
    /// (universalAccessAuthWarn for Accessibility) and take the focus while they are up, and
    /// Vignette opens System Settings for a permission; closing setup after a grant should go
    /// back to the app the person was in, not to either.
    func personWent(to app: NSRunningApplication) {
        guard app.activationPolicy == .regular, app.bundleIdentifier != "com.apple.systempreferences" else { return }
        previousApp = app
        previousAppSince = Date()
        ownWindow = nil
    }

    /// The person went to `app` and Vignette took the keys back from it: it comes forward again.
    func letIn(_ app: NSRunningApplication) {
        personWent(to: app)
        app.activate()
    }

    /// An app that came forward by itself while the annotator was open was not remembered. One still in front
    /// as the annotator closes, rather than Vignette, is where the person is now.
    func annotatorCloses() {
        guard !NSApp.isActive, let app = cameByItself, app != previousApp else { return }
        personWent(to: app)
    }

    /// The person pressed a window of another app. macOS brings that app forward by itself, often only as the
    /// button is released, so `restore` waits for it.
    func windowPressed() {
        pressedAt = ProcessInfo.processInfo.systemUptime
        releaseSeenAt = nil
    }

    /// Called before a panel can take the keys, while the window the person was in is still key.
    func sessionStarting() {
        pressedAt = nil
        guard NSApp.isActive, let window = NSApp.keyWindow, window.styleMask.contains(.titled) else { return }
        ownWindow = window
    }

    /// Goes back to the Vignette window the session started in, or else gives the keys back to the
    /// previous app if Vignette is currently the active one. After a press on another app's window it does
    /// so only when that app has not come forward, as when the window is a panel that never activates its app.
    func restore(reason: String) {
        if let pressedAt {
            let now = ProcessInfo.processInfo.systemUptime
            let isDown = CGEventSource.buttonState(.combinedSessionState, button: .left)
            releaseSeenAt = isDown ? nil : releaseSeenAt ?? now
            let wait = isDown ? Self.looksEvery : Self.comesWithin - (now - (releaseSeenAt ?? now))
            guard wait <= 0 else {
                DispatchQueue.main.asyncAfter(deadline: .now() + wait) { [weak self] in
                    guard let self, self.pressedAt == pressedAt else { return }
                    restore(reason: reason)
                }
                return
            }
            self.pressedAt = nil
        }
        if let window = ownWindow, window.isVisible {
            window.makeKeyAndOrderFront(nil)
            Log.write("[focus] \(reason): returned to \(window.title)")
            return
        }
        guard NSApp.isActive, let app = previousApp, !app.isTerminated else { return }
        NotificationCenter.default.post(name: Self.handingBack, object: app)
        // A non-activating panel takes the keys while that app stays frontmost, and activating a
        // frontmost app leaves the keys with Vignette; letting go hands them back.
        if NSWorkspace.shared.frontmostApplication == app { NSApp.deactivate() } else { app.activate() }
        handedBackAt = ProcessInfo.processInfo.systemUptime
        let since = previousAppSince.map { "in front since \(Self.clock.string(from: $0))" } ?? "in front when Vignette launched"
        Log.write("[focus] \(reason): returned to \(app.localizedName ?? "?"), \(since)")
    }
}
