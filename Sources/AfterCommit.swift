import AppKit

/// Work that waits until Core Animation has sent what this turn of the main run loop changed. The next turn of the main
/// queue comes too early for that: the run loop drains the queue before it commits, so both turns land in one commit
/// and both have to fit in one refresh.
@MainActor
enum AfterCommit {
    /// Runs `body` as the run loop goes to sleep, after the commit.
    static func atOnce(_ body: @escaping () -> Void) {
        let observer = CFRunLoopObserverCreateWithHandler(nil, CFRunLoopActivity([.beforeWaiting, .exit]).rawValue, false, .max) { _, _ in body() }
        CFRunLoopAddObserver(CFRunLoopGetMain(), observer, .commonModes)
    }

    /// Runs `body` in a turn of its own once that many commits have been sent, so what it changes goes in the one after.
    /// With motion at 0 it all goes in this turn's commit: there is no movement to start early, and the picture would
    /// leave a commit after its backdrop.
    static func inTurn(_ commits: Int = 1, _ body: @escaping () -> Void) {
        guard Settings.shared.motionScale > 0 else { return DispatchQueue.main.async(execute: body) }
        atOnce { DispatchQueue.main.async { commits > 1 ? inTurn(commits - 1, body) : body() } }
    }
}
