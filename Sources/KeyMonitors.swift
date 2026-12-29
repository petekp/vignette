import AppKit

/// NSEvent monitors that watch keys pressed in other apps. Where the Accessibility permission is
/// optional (`AccessibilityPermission.isOptional`), macOS reports the modifiers to every app, so they are
/// installed at once, and again when the permission changes. Elsewhere they are installed once the app is
/// trusted, since macOS reports no key presses to it before. Both are checked every 2 s, and this never prompts: macOS's dialog arriving unasked during a launch is the one people dismiss, so only a
/// button the person pressed raises it (`Accessibility.request()`).
@MainActor
final class KeyMonitors {
    private static let all = NSHashTable<KeyMonitors>.weakObjects()
    private let tag: String
    private let name: String
    private let install: () -> [Any?]
    private var monitors: [Any] = []
    private var retry: Timer?
    /// Runs from the first install on, where the permission is optional.
    private static var grantWatch: Timer?

    /// `tag` and `name` say what is waiting, in the `[<tag>] <name> needs Accessibility permission` line.
    init(tag: String, name: String, install: @escaping () -> [Any?]) {
        self.tag = tag
        self.name = name
        self.install = install
        Self.all.add(self)
        // A monitor for keys may be there from before the app was trusted.
        GlobalEvents.shared.remake()
        installOnceAllowed()
    }

    /// Makes every global monitor again, and what each `install` makes, the chord's event tap too. Without
    /// Accessibility, each waits for it where it needs it.
    static func remakeAll() {
        GlobalEvents.shared.remake()
        all.allObjects.forEach { $0.installOnceAllowed() }
    }

    private static func watchGrant() {
        guard grantWatch == nil else { return }
        var last = AccessibilityPermission.grant
        grantWatch = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated {
                let now = AccessibilityPermission.grant
                guard now != last else { return }
                Log.write("[hotkey] Accessibility \(last) -> \(now); listening again")
                last = now
                remakeAll()
            }
        }
    }

    private func installOnceAllowed() {
        let wasWaiting = retry != nil
        stop()
        if AccessibilityPermission.current.isOptional {
            monitors = install().compactMap { $0 }
            Self.watchGrant()
            return
        }
        if ModifierTap.trusted(prompt: false) {
            monitors = install().compactMap { $0 }
            if wasWaiting { Log.write("[\(tag)] Accessibility granted; \(name) active") }
            return
        }
        Log.write("[\(tag)] \(name) needs Accessibility permission; waiting for it")
        // Timer.scheduledTimer runs its block on the run loop it is scheduled on: the main one, here.
        retry = Timer.scheduledTimer(withTimeInterval: 2, repeats: true) { _ in
            MainActor.assumeIsolated {
                guard ModifierTap.trusted(prompt: false) else { return }
                Self.remakeAll()
            }
        }
    }

    private func stop() {
        retry?.invalidate()
        retry = nil
        monitors.forEach(GlobalEvents.shared.remove)
        monitors = []
    }

    /// The global and the local `flagsChanged` monitor, for `install`. While Vignette is active both
    /// report one event, and the second can arrive after a later event, so only an event newer than
    /// the last reaches `handler`.
    static func flagsChanged(_ handler: @escaping (NSEvent) -> Void) -> [Any?] {
        var last: TimeInterval = -1
        let newer: (NSEvent) -> Void = { event in
            guard event.timestamp > last else { return }
            last = event.timestamp
            handler(event)
        }
        return [
            GlobalEvents.shared.add(matching: .flagsChanged, handler: newer),
            NSEvent.addLocalMonitorForEvents(matching: .flagsChanged) { newer($0); return $0 },
        ]
    }

    isolated deinit {
        stop()
    }
}
