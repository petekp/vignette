import Foundation

extension FolderWrites {
    // MARK: Removals

    nonisolated static func moveToTrash(_ url: URL) throws -> URL {
        var inTrash: NSURL?
        try FileManager.default.trashItem(at: url, resultingItemURL: &inTrash)
        guard let inTrash else { throw CocoaError(.fileNoSuchFile) }
        return inTrash as URL
    }

    /// Moves the files to the Trash. Their cards leave and what is held to be sent from them is
    /// cancelled at once, and the files follow in `moves`. Once
    /// they have moved, their drawings and reply records go, and `done` gets the ones that went, with
    /// where each went, and the ones that did not, which keep theirs. A file waits its turn, and stays when
    /// another has its name by then. With `peels`, the cards peel off.
    func trash(_ shots: [Screenshot], peels: Bool = false, done: @escaping (_ trashed: [Trashed], _ failed: [Screenshot]) -> Void = { _, _ in }) {
        leaving += shots.map(\.key)
        if !shots.isEmpty { callbacks.removeCards(shots, peels) }
        shots.forEach(callbacks.cancelHeld)
        let trashItem = trashItem
        moves.add(shots.map { shot in
            let asked = FileIdentity(of: shot)
            return { @Sendable () -> Result<Trashed, NotMoved> in
                guard FileIdentity(of: shot) == asked else {
                    return .failure(NotMoved(shot: shot, why: "it has changed since the delete"))
                }
                do { return .success(Trashed(shot: shot, inTrash: try trashItem(shot.url))) }
                catch { return .failure(NotMoved(shot: shot, why: error.localizedDescription)) }
            }
        }) { [self] results in
            let (trashed, failed) = Self.sorted(results)
            leaving.removeFirst(each: shots.map(\.key))
            deferredRemovals.subtract(trashed.map(\.shot.key))
            if !trashed.isEmpty { forget(trashed.map(\.shot), observedAt: .infinity) }
            if !deferredRemovals.isDisjoint(with: failed.map(\.shot.key)) { callbacks.rescan("after a failed move to the Trash") }
            if failed.isEmpty { Commands.ok("trash", trashed.map(\.shot.url.lastPathComponent).joined(separator: ", ")) }
            else { Commands.error("trash", .writeFailed, "\(failed.map(\.named).joined(separator: "; ")); trashed \(trashed.count) of \(shots.count)") }
            done(trashed, failed.map(\.shot))
        }
    }

    /// Moves files `trash` moved to the Trash back to where they were, in `moves`. A file
    /// no longer in the Trash, or whose name in the folder is taken, stays where it is. `done` gets the
    /// files that came back, and why each other one did not.
    func putBack(_ trashed: [Trashed], done: @escaping (_ back: [Screenshot], _ failed: [String]) -> Void) {
        let keys = trashed.map(\.shot.key)
        returning += keys
        pendingPutBacks.formUnion(keys)
        moves.add(trashed.map { item in
            { @Sendable () -> Result<Screenshot, NotMoved> in
                guard !FileManager.default.fileExists(atPath: item.shot.url.path) else {
                    return .failure(NotMoved(shot: item.shot, why: "a file by that name is in the folder"))
                }
                do { try FileManager.default.moveItem(at: item.inTrash, to: item.shot.url) }
                catch { return .failure(NotMoved(shot: item.shot, why: error.localizedDescription)) }
                return .success(item.shot)
            }
        }) { [self] results in
            let (back, failed) = Self.sorted(results)
            returning.removeFirst(each: keys)
            for one in failed where pendingPutBacks.remove(one.shot.key) == nil && FileManager.default.fileExists(atPath: one.shot.url.path) {
                // The arrival reported meanwhile was another file's, which took the name.
                callbacks.present(one.shot, false)
            }
            if !back.isEmpty { writtenAt = now() }
            done(back, failed.map(\.named))
        }
    }

    private static func sorted<Moved>(_ results: [Result<Moved, NotMoved>]) -> (moved: [Moved], failed: [NotMoved]) {
        var moved: [Moved] = [], failed: [NotMoved] = []
        for result in results {
            switch result {
            case .success(let one): moved.append(one)
            case .failure(let one): failed.append(one)
            }
        }
        return (moved, failed)
    }

    /// The watcher's report that `keys` left the folder, from `inventory`.
    func removed(_ keys: [ScreenshotKey], in inventory: ScreenshotWatcher.Inventory) {
        guard writtenAt <= inventory.observedAt else {
            deferredRemovals.formUnion(keys)
            return
        }
        // What a move under way did is told once it is done.
        let moving = keys.filter(isMoving)
        deferredRemovals.formUnion(moving)
        let keys = keys.filter { !moving.contains($0) }
        let removed = keys.filter { inventory.confirmsAbsence(of: $0) }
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
        let deferred = deferredRemovals.filter { !isMoving($0) && inventory.confirmsAbsence(of: $0) }
        if !deferred.isEmpty { left(deferred.map(Screenshot.init(key:)), observedAt: inventory.observedAt) }
        let folder = inventory.folder.standardizedFileURL
        deferredRemovals = deferredRemovals.filter {
            isMoving($0) || $0.url.deletingLastPathComponent().standardizedFileURL != folder
                || (!inventory.names.contains($0.name) && !deferred.contains($0))
        }
    }

    /// Files gone from the folder: their cards, their drawings and any reply records go with them.
    func left(_ shots: [Screenshot], observedAt: TimeInterval) {
        callbacks.removeCards(shots, false)
        forget(shots, observedAt: observedAt)
    }

    /// The drawings and any reply records of files gone from the folder. One that comes back later is a new arrival.
    private func forget(_ shots: [Screenshot], observedAt: TimeInterval) {
        pendingPutBacks.subtract(shots.map(\.key))
        callbacks.removeDrawings(shots.map(\.key), observedAt)
        callbacks.filesRemoved(shots)
    }
}

private extension FolderWrites.NotMoved {
    var named: String { "\(shot.url.lastPathComponent): \(why)" }
}

private extension Array where Element: Equatable {
    /// Takes out one of each of `elements`.
    mutating func removeFirst(each elements: [Element]) {
        for element in elements { if let index = firstIndex(of: element) { remove(at: index) } }
    }
}