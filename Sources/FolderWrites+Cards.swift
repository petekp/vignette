import Foundation

extension FolderWrites {
    /// Writes a live ink card as `<prefix> <date> at <time>.png`, its PNG made and written off the
    /// main thread, and answers its screenshot on the main thread, or nil when it could not be
    /// written. The name is reserved from the start, so the watcher's report skips the capture
    /// switches as an `add`'s does, and the card waits for `ready`. `from` is recorded on it as an
    /// `add`'s agent and session are, so it wears the agent's tab and Reply on it goes back to that session.
    func writeCard(named prefix: String, png: @escaping @Sendable () -> Data?, from destination: AgentDestination?,
                   done: @escaping (Screenshot?) -> Void) {
        let folder = callbacks.folder()
        let named = Commands.destination(for: URL(fileURLWithPath: "\(prefix) \(Self.cardTime.string(from: Date())).png"), in: folder) {
            FileManager.default.fileExists(atPath: $0.path) || self.pendingAdds[ScreenshotKey(folder: folder, name: $0.lastPathComponent)] != nil
        }
        let shot = Screenshot(key: ScreenshotKey(folder: folder, name: named.lastPathComponent))
        let (key, url) = (shot.key, shot.url)
        pendingAdds[key] = PendingAdd(annotate: false, addingMarks: true, waiting: nil)
        DispatchQueue.global(qos: .userInitiated).async {
            let written = png().map { (try? $0.write(to: url, options: .atomic)) != nil } ?? false
            DispatchQueue.main.async {
                MainActor.assumeIsolated {
                    guard written else {
                        self.pendingAdds[key] = nil
                        Log.write("[live-ink] error write-failed \(key.name)")
                        return done(nil)
                    }
                    self.writtenAt = self.now()
                    if let destination { Agent.record(agent: destination.address.client.rawValue, origin: destination.address, on: url) }
                    done(shot)
                }
            }
        }
    }

    /// A card from `writeCard` owes nothing more: it is shown once the watcher has reported it.
    func ready(_ shot: Screenshot) {
        pendingAdds[shot.key]?.addingMarks = false
        presentAdd(shot.key)
    }

    /// Takes back a card from `writeCard` that will not be shown: its file and its drawing.
    func takeBack(_ shot: Screenshot) {
        pendingAdds[shot.key] = nil
        try? FileManager.default.removeItem(at: shot.url)
        callbacks.removeDrawings([shot.key], .infinity)
    }

    /// A card from `writeCard` that was shown and is taken back: its file, its drawing and its card
    /// go now. `takeBack` is for a card not shown yet.
    func discard(_ shot: Screenshot) {
        pendingAdds[shot.key] = nil
        try? FileManager.default.removeItem(at: shot.url)
        left([shot], observedAt: .infinity)
    }

    private static let cardTime: DateFormatter = {
        let formatter = DateFormatter()
        formatter.locale = Locale(identifier: "en_US_POSIX")
        formatter.dateFormat = "yyyy-MM-dd 'at' HH.mm.ss"
        return formatter
    }()
}
