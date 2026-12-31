import AppKit

extension AppDelegate {
    func applicationWillTerminate(_ notification: Notification) {
        setupWindow.quitting = true
        annotator.storeForQuit()
        settings.flush()
        // A newer launch replacing this one has already turned Apple's thumbnail off for itself.
        let replaced = NSRunningApplication.runningApplications(withBundleIdentifier: Identity.bundleID)
            .contains { $0.processIdentifier != ProcessInfo.processInfo.processIdentifier }
        if !replaced { settings.handBackAppleThumbnail() }
        Log.write("[app] terminating pid=\(ProcessInfo.processInfo.processIdentifier)")
        // Last, and for at most 2 s: a newer launch forces this copy out after 3 s. The moves to the
        // Trash come first, since one that ends can start another, which goes on during the sends.
        let deadline = DispatchTime.now() + 2
        func left() -> TimeInterval { max(0, Double(deadline.uptimeNanoseconds) - Double(DispatchTime.now().uptimeNanoseconds)) / 1e9 }
        folderWrites.finishMoves(by: .now() + 0.5)
        // Before the sends are handed over, which then takes these with it.
        noteCards.storeForQuit(waitingUpTo: 0.5)
        // The lines leave next, and what they carry is on disk first.
        commentDeliveries.finishSaves()
        // Sends first: a held comment may edit or delete one that a Send still waiting carries.
        let forComments = commentDeliveries.holds.isEmpty ? 0 : 0.5
        requests.releaseHeld(waitingUpTo: min(1.5, left() - forComments))
        commentDeliveries.releaseHeld(waitingUpTo: min(0.5, left()))
        folderWrites.stopMoves(at: deadline)
    }

    /// How long a copy this launch replaces has to quit before it is forced.
    static let replacedCopyLeaves: TimeInterval = 3

    /// The newer launch wins: any running copy of this bundle id is asked to quit, and forced after
    /// a grace period. Two copies would both watch the folder, write settings, and register the hotkey.
    /// Answers whether there was one.
    @discardableResult
    func replaceOlderInstances() -> Bool {
        let me = ProcessInfo.processInfo.processIdentifier
        let older = NSRunningApplication.runningApplications(withBundleIdentifier: Identity.bundleID).filter { $0.processIdentifier != me }
        guard !older.isEmpty else { return false }
        for app in older {
            Log.write("[app] replacing older instance pid=\(app.processIdentifier)")
            app.terminate()
        }
        DispatchQueue.main.asyncAfter(deadline: .now() + Self.replacedCopyLeaves) {
            for app in older where !app.isTerminated {
                Log.write("[app] older instance pid=\(app.processIdentifier) did not quit; forcing")
                app.forceTerminate()
            }
        }
        return true
    }
}
