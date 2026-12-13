import AppKit

// MARK: Live ink's sessions

extension AppDelegate {
    /// Gives `liveInk` the sessions Send lists and Send's kept pick while it holds. Codex and
    /// Antigravity list only the sessions used last, so the kept pick and the session the note before
    /// went to are each asked for by id (`SessionListing.readByID`).
    func connectSessions(to liveInk: LiveInk) {
        liveInk.keptPick = { [weak self] in
            self?.annotator.keptPick.flatMap { $0.holds(at: Date()) ? $0 : nil }
        }
        liveInk.listSessions = { [weak self, weak liveInk] answer in
            guard let self, let liveInk else { return }
            let kept = liveInk.keptPick?()?.session
            let including = SessionListing.readByID(kept: kept, cameFrom: nil, last: liveInk.lastTarget?.target.session?.address)
            sessions.list(including: including, answer)
        }
    }
}
