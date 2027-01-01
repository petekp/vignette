import AppKit
import QuartzCore

/// Times the main thread while the rail moves, and writes one `[frames] decision-rail` line as it comes to rest. The window server
/// plays the move whatever the app does. A display link here would wake the main thread at each refresh and hold up the work after the
/// press, so this listens to the run loop instead.
@MainActor
final class DecisionRailFrames {
    private var observer: CFRunLoopObserver?
    private var woke: CFTimeInterval?
    private var turns = 0
    private var longest: CFTimeInterval = 0
    private var pressToMove: CFTimeInterval?

    /// The time of the press the app is handling, or nil when nothing was pressed.
    static var press: CFTimeInterval? {
        guard let event = NSApplication.shared.currentEvent, [.leftMouseUp, .keyDown].contains(event.type) else { return nil }
        return CACurrentMediaTime() - event.timestamp < 1 ? event.timestamp : nil
    }

    isolated deinit {
        stop()
    }

    /// The rail moves from the next commit on. `press` is the time of the press that asked for it.
    func move(from press: CFTimeInterval?) {
        AfterCommit.atOnce { [weak self] in
            guard let self else { return }
            if let press { pressToMove = max(pressToMove ?? 0, CACurrentMediaTime() - press) }
            listen()
        }
    }

    /// The rail has come to rest.
    func rest() {
        guard observer != nil else { return }
        stop()
        let press = pressToMove.map { " press-to-move-ms=" + Self.milliseconds($0) } ?? ""
        Log.write("[frames] decision-rail\(press) by=turn turns=\(turns) longest-ms=\(Self.milliseconds(longest))")
        (turns, longest, pressToMove) = (0, 0, nil)
    }

    private func listen() {
        guard observer == nil else { return }
        let both: CFRunLoopActivity = [.afterWaiting, .beforeWaiting]
        observer = CFRunLoopObserverCreateWithHandler(nil, both.rawValue, true, .max) { [weak self] _, activity in
            MainActor.assumeIsolated { self?.passed(activity) }
        }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    private func stop() {
        if let observer { CFRunLoopObserverInvalidate(observer) }
        observer = nil
        woke = nil
    }

    private func passed(_ activity: CFRunLoopActivity) {
        let now = CACurrentMediaTime()
        if activity == .afterWaiting { return woke = now }
        guard let woke else { return }
        turns += 1
        longest = max(longest, now - woke)
        self.woke = nil
    }

    private static func milliseconds(_ seconds: CFTimeInterval) -> String { String(format: "%.1f", seconds * 1000) }
}
