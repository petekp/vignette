import Foundation

extension FolderWrites {
    // MARK: Removals

    nonisolated static func moveToTrash(_ url: URL) throws -> URL {
        var inTrash: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &inTrash)
        guard let inTrash else { throw CocoaError(.fileNoSuchFile) }
        return inTrash as URL
    }

    /// Moves the files to the Trash, and answers the ones that went with where each went.
    @discardableResult
    func trash(_ shots: [Screenshot]) -> [Trashed] {
        var trashed: [Trashed] = []
        var failed: [String] = []
        for shot in shots {
            do {
                trashed.append(Trashed(shot: shot, inTrash: try trashItem(shot.url)))
            } catch {
                failed.append("\(shot.url.lastPathComponent): \(error.localizedDescription)")
            }
        }
        if !trashed.isEmpty { left(trashed.map(\.shot), observedAt: .infinity) }
        if failed.isEmpty { Commands.ok("trash", trashed.map(\.shot.url.lastPathComponent).joined(separator: ", ")) }
        else { Commands.error("trash", .writeFailed, "\(failed.joined(separator: "; ")); trashed \(trashed.count) of \(shots.count)") }
        return trashed
    }

    /// Moves files `trash` moved to the Trash back to where they were. A file
    /// no longer in the Trash, or whose name in the folder is taken, stays where it is. Answers the
    /// files that came back, and why each other one did not.
    func putBack(_ trashed: [Trashed]) -> (back: [Screenshot], failed: [String]) {
        var back: [Screenshot] = []
        var failed: [String] = []
        for item in trashed {
            let name = item.shot.url.lastPathComponent
            guard !FileManager.default.fileExists(atPath: item.shot.url.path) else {
                failed.append("\(name): a file by that name is in the folder"); continue
            }
            do {
                try FileManager.default.moveItem(at: item.inTrash, to: item.shot.url)
            } catch {
                failed.append("\(name): \(error.localizedDescription)"); continue
            }
            pendingPutBacks.insert(item.shot.key)
            writtenAt = now()
            back.append(item.shot)
        }
        return (back, failed)
    }

    /// The watcher's report that `keys` left the folder, from `inventory`.
    func removed(_ keys: [ScreenshotKey], in inventory: ScreenshotWatcher.Inventory) {
        guard writtenAt <= inventory.observedAt else {
            deferredRemovals.formUnion(keys)
            return
        }
        let removed = keys.filter { inventory.confirmsAbsence(of: $0.url) }
        if removed.count != keys.count {
            // The watcher already advanced its inventory. Keep suppressed removals until a
            // later listing observes their presence or confirms their absence.
            deferredRemovals.formUnion(Set(keys).subtracting(removed))
            callbacks.rescan("after an unconfirmed removal")
        }
        guard !removed.isEmpty else { return }
        Log.write("[watcher] removed \(removed.map(\.name).joined(separator: ", "))")
        left(removed.map(Screenshot.init(key:)), observedAt: inventory.observedAt)
    }

    /// The watcher's report that files in `pairs` changed name, from `inventory`. A listing older than
    /// the app's last write holds them back for a newer one, like removals. The watcher reports a
    /// renamed file as neither a removal nor an arrival, so nothing else tells its card and drawing.
    func renamed(_ renames: [Rename], in inventory: ScreenshotWatcher.Inventory) {
        guard writtenAt <= inventory.observedAt else {
            deferredRenames += renames
            return
        }
        rename(renames, observedAt: inventory.observedAt)
    }

    private func rename(_ renames: [Rename], observedAt: TimeInterval) {
        // A new name every listing hides, an agent reply's with no record, leaves as a removal would.
        let visible = Dictionary(grouping: renames) { callbacks.isVisible($0.to.url) }
        if let hidden = visible[false] {
            Log.write("[watcher] removed \(hidden.map { "\($0.from.name), renamed to \($0.to.name)" }.joined(separator: "; "))")
            left(hidden.map { Screenshot(key: $0.from) }, observedAt: observedAt)
        }
        guard let renames = visible[true] else { return }
        Log.write("[watcher] renamed \(renames.map { "\($0.from.name) to \($0.to.name)" }.joined(separator: ", "))")
        callbacks.renameCards(renames)
        callbacks.renameDrawings(renames)
        callbacks.renameRequests(renames)
    }

    /// A listing of the folder: it settles the renames and removals held back for one.
    func listed(_ inventory: ScreenshotWatcher.Inventory) {
        guard writtenAt <= inventory.observedAt else {
            callbacks.rescan("after an app write")
            return
        }
        // Before the sweep, which would take the old name's drawing as the drawing of a file that is gone.
        let renames = deferredRenames
        deferredRenames = []
        rename(renames, observedAt: inventory.observedAt)
        callbacks.sweepDrawings(inventory)
        callbacks.reconcileRequests(inventory)
        let deferred = deferredRemovals.filter { inventory.confirmsAbsence(of: $0.url) }
        if !deferred.isEmpty { left(deferred.map(Screenshot.init(key:)), observedAt: inventory.observedAt) }
        let folder = inventory.folder.standardizedFileURL
        deferredRemovals = deferredRemovals.filter {
            $0.url.deletingLastPathComponent().standardizedFileURL != folder
                || (!inventory.names.contains($0.name) && !deferred.contains($0))
        }
    }

    /// Files gone from the folder: their cards, their drawings and any reply records go with them.
    func left(_ shots: [Screenshot], observedAt: TimeInterval) {
        for shot in shots { pendingPutBacks.remove(shot.key) }
        callbacks.removeCards(shots)
        callbacks.removeDrawings(shots.map(\.key), observedAt)
        for shot in shots { callbacks.fileRemoved(shot) }
    }
}
