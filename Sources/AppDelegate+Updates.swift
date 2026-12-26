import AppKit

extension AppDelegate {
    @objc func checkForUpdates() {
        updater?.checkForUpdates(nil)
    }

    func startUpdater() {
        let feed = Launch.isTest ? ProcessInfo.processInfo.environment["VIGNETTE_FEED"].flatMap { $0.isEmpty ? nil : $0 } : nil
        if Launch.isTest, feed == nil {
            Log.write("[update] test launch: no updater; VIGNETTE_FEED names a feed to test one")
            return
        }
        let updater = Updater(feed: feed)
        updater.hasStatusItem = { [weak self] in self?.statusItem != nil }
        updater.onChange = { [weak self] in self?.showStatusDot() }
        updater.onFound = { [weak self] version in self?.settingsWindow.update.version = version }
        updater.onCanCheck = { [weak self] canCheck in self?.settingsWindow.update.canInstall = canCheck }
        settingsWindow.update.install = { [weak self] in self?.checkForUpdates() }
        self.updater = updater
    }
}
