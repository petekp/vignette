import Foundation

extension ScreenshotWatcher.Inventory {
    /// The name is read from the key itself, so a file that is still listed costs no URL.
    func confirmsAbsence(of key: ScreenshotKey) -> Bool {
        !names.contains(key.name) && confirmsAbsence(of: key.url)
    }

    func confirmsAbsence(of url: URL) -> Bool {
        // The `fileExists` lookup protects equivalent names and files created after the listing. The
        // name test comes first because it is cheap and most callers' files are still listed.
        !names.contains(url.lastPathComponent)
            && url.deletingLastPathComponent().standardizedFileURL == folder.standardizedFileURL
            && !FileManager.default.fileExists(atPath: url.path)
    }

    func candidates(retaining previous: [String: Date]) -> [String: Date] {
        Dictionary(uniqueKeysWithValues: names.filter(ScreenshotWatcher.isCandidate).map {
            ($0, dates[$0] ?? previous[$0] ?? .distantPast)
        })
    }

    func captures(since cutoff: Date) -> Set<String> {
        Set(names.filter { ScreenshotWatcher.isCandidate($0) && dates[$0].map { $0 >= cutoff } == true })
    }
}
