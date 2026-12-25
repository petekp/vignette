import AppKit

/// Says when the person turns to another app after placing a pin, so the veil lifts. An app comes forward for
/// two other reasons, which do not count: Vignette hands the keys back to the app the person was in
/// (`FocusReturn.restore`), and the app of the window the pin was placed on comes up as it is placed. macOS says
/// neither which it was nor what the person did, so each is told by its app and how soon it came.
@MainActor
final class LiveVeilAppWatch {
    static let leeway: TimeInterval = LiveEscapeAfterRelease.handBackLeeway
    private let pinnedOn: pid_t?
    private let returningTo: pid_t?
    private let placedAt: TimeInterval
    private var observer: NSObjectProtocol?

    init(pinnedOn: pid_t?, returningTo: pid_t?, placedAt: TimeInterval = ProcessInfo.processInfo.systemUptime, turned: @escaping () -> Void) {
        self.pinnedOn = pinnedOn
        self.returningTo = returningTo
        self.placedAt = placedAt
        observer = NSWorkspace.shared.notificationCenter.addObserver(
            forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main
        ) { [weak self] note in
            let app = note.userInfo?[NSWorkspace.applicationUserInfoKey] as? NSRunningApplication
            MainActor.assumeIsolated {
                guard let self, let app, app != NSRunningApplication.current, !SystemPrompts.isPromptApp(app) else { return }
                let now = ProcessInfo.processInfo.systemUptime
                if self.isPersonTurning(to: app.processIdentifier, at: now, handedBackAt: FocusReturn.shared.handedBackAt) { turned() }
            }
        }
    }

    isolated deinit {
        if let observer { NSWorkspace.shared.notificationCenter.removeObserver(observer) }
    }

    func isPersonTurning(to app: pid_t, at now: TimeInterval, handedBackAt: TimeInterval?) -> Bool {
        let isHandBack = app == returningTo && handedBackAt.map { now - $0 < Self.leeway } == true
        let cameWithThePin = app == pinnedOn && now - placedAt < Self.leeway
        return !isHandBack && !cameWithThePin
    }
}
