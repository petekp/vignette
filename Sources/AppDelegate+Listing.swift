import Foundation

extension AppDelegate {
    func recentShots(limit: Int, where fits: (Screenshot) -> Bool = { _ in true }) -> (recent: [ScreenshotKey], files: Int) {
        watcher?.recent(limit: limit, include: { [weak self] key in
            (self?.isShown(key) ?? true) && fits(Screenshot(key: key))
        }) ?? (recent: [], files: 0)
    }

    /// A file in the folder is shown unless it is on its way to the Trash or is an agent's reply that is not published yet.
    func isShown(_ key: ScreenshotKey) -> Bool { !folderWrites.isLeaving(key) && requests.isVisible(key.url) }

    func newestShot(where fits: (Screenshot) -> Bool = { _ in true }) -> ScreenshotKey? {
        recentShots(limit: 1, where: fits).recent.first
    }

    var hasScreenshots: Bool { watcher?.contains(where: isShown) ?? false }

    /// The older chunks the recent stack loads as it nears its top.
    func listOlderShots() {
        thumbnail.older.listing = { [weak self] in
            guard let watcher = self?.watcher else { return nil }
            return { after, top, shown, limit in watcher.older(after: after, top: top, shown: shown, limit: limit) }
        }
        thumbnail.older.isShown = { [weak self] key in self?.isShown(key) ?? true }
    }
}
