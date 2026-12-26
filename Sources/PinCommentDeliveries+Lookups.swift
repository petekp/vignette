import Foundation

// MARK: What the holds and deliveries say about a comment or a pin

extension CommentDeliveries {
    /// The live lines about `file` that reached a session or may have: all but the failed ones.
    func unfailedLines(on file: ScreenshotKey) -> [Delivery] {
        deliveries.filter { $0.file == file.path && $0.status != .failed }
    }

    /// The pins on `file` that a line took, or is holding, a comment of to a session. A draft pin whose
    /// tag is held counts only with `countingTags`: its posts go only for the tag.
    func sharedPins(on file: ScreenshotKey, countingTags: Bool) -> Set<Pin.ID> {
        let sent = unfailedLines(on: file).flatMap(\.pins)
        let held = holds.values.filter { $0.file == file }.flatMap { hold in
            countingTags ? hold.changes.items.map(\.change.pin) : hold.changes.sharedPins
        }
        return Set(sent + held)
    }

    /// Whether a tagged comment on `pin` waits to go to `session`, or to any session with none given.
    func holdsTag(on pin: Pin.ID, in file: ScreenshotKey, to session: AgentAddress? = nil) -> Bool {
        holds.values.contains { $0.file == file && (session == nil || $0.destination.address == session) && $0.changes.holdsTag(on: pin) }
    }

    /// The comments on `file` that any session has, may have, or gets when its wait ends.
    func heardComments(on file: ScreenshotKey) -> Set<UUID> {
        let sent = unfailedLines(on: file).flatMap(\.comments)
        return Set(sent + holds.values.filter { $0.file == file }.flatMap(\.changes.comments))
    }

    func hold(on file: ScreenshotKey, comment: UUID) -> (key: String, value: Hold)? {
        holds.first { $0.value.file == file && $0.value.changes.comments.contains(comment) }
    }

    /// The comment ids on `file` that `session` has, may have, or gets when its wait ends.
    func known(on file: ScreenshotKey, to session: AgentAddress) -> Set<UUID> {
        let sent = unfailedLines(on: file).filter { $0.address == session }.flatMap(\.comments)
        let held = holds.values.filter { $0.file == file && $0.destination.address == session }.flatMap(\.changes.comments)
        return Set(sent + held)
    }

    // MARK: The session a change goes to

    /// The sessions a change on `pin` may go to when no tag in it chooses one, in the order they are
    /// tried. A comment that a tag took to a session stays with it. So does a pin with no agent comment
    /// that named a session, and neither falls to a session the person did not tag when it has ended.
    func candidates(for pin: Pin, comment: UUID? = nil, on file: ScreenshotKey, last: AgentAddress?) -> [AgentAddress] {
        if let comment, let session = pickedSession(of: comment, on: pin.id, in: file) { return [session] }
        if CommentTarget.session(of: pin) == nil, let session = pickedSession(of: pin.id, on: file) { return [session] }
        return CommentTarget.candidates(for: pin, last: last)
    }

    /// The session `comment` last went to, when a line that carried it there had a tag on `pin`.
    private func pickedSession(of comment: UUID, on pin: Pin.ID, in file: ScreenshotKey) -> AgentAddress? {
        let lines = unfailedLines(on: file).filter { $0.carries(comment) }
        guard let session = lines.last?.address, lines.contains(where: { $0.address == session && $0.picks?[pin] != nil }) else { return nil }
        return session
    }

    /// The session a comment on `pin` last tagged, as the one on the bar or the hand pick, until a later
    /// Send or Reply that carried the pin reaches another session.
    private func pickedSession(of pin: Pin.ID, on file: ScreenshotKey) -> AgentAddress? {
        let held = holds.values.filter { $0.file == file && $0.changes.items.contains { $0.change.pin == pin } }
            .compactMap { hold in hold.picks[pin].map { (session: hold.destination.address, at: $0) } }
        let sent = unfailedLines(on: file)
            .compactMap { delivery in delivery.picks?[pin].map { (session: delivery.address, at: $0) } }
        guard let newest = (sent + held).max(by: { $0.at < $1.at }) else { return nil }
        let sentElsewhere = arrivedSends(of: file).contains { $0.pins.contains(pin) && $0.address != newest.session && $0.at > newest.at }
        return sentElsewhere ? nil : newest.session
    }

    private func arrivedSends(of file: ScreenshotKey) -> [Delivery] {
        sends.filter { $0.file == file.path && $0.request.map(sendArrived) != false }
    }

    /// Whether `change` posts or edits a comment whose words tag `chosen`, the session on the bar or the
    /// hand pick. An undo that brings back a comment a session was sent is no new post, and goes where
    /// the comment went.
    func tagsPick(_ change: CommentChange, _ chosen: TagSession?, on file: ScreenshotKey) -> Bool {
        guard let chosen, let comment = change.comment, let words = change.words,
              CommentTarget.tagged(words, session: chosen) != nil else { return false }
        return !change.isPost || !wasSent(comment, on: file)
    }

    /// Whether `change`, in the wait, now tags `chosen` and not the session `held` goes to. A bare `@`
    /// tags both, and stays.
    func movesPick(_ change: CommentChange, held: Hold, to chosen: TagSession?) -> Bool {
        guard let chosen, chosen.address != held.destination.address, let words = change.words else { return false }
        return CommentTarget.tagged(words, session: chosen) != nil && CommentTarget.tagged(words, session: held.tagSession) == nil
    }

    /// Whether `change` is an undo that brings back a draft: one deleted since the app started, or one
    /// written before it started that no session was sent.
    func bringsBackDraft(_ change: CommentChange, on pin: Pin, in file: ScreenshotKey) -> Bool {
        guard change.isPost, let comment = change.comment else { return false }
        if deletedDrafts.contains(comment) { return true }
        guard let written = pin.comments.first(where: { $0.id == comment })?.at else { return false }
        return written < started && !wasSent(comment, on: file)
    }

    /// Whether `change` takes back, in the wait, the tag that sent `held` a comment some session already
    /// had: an undo, another edit or a deletion.
    func takesBackPick(_ change: CommentChange, held: Hold) -> Bool {
        guard held.picks[change.pin] != nil, let comment = change.comment, wasSent(comment, on: held.file) else { return false }
        return change.words.map { CommentTarget.tagged($0, session: held.tagSession) == nil } ?? true
    }

    /// Whether a live line, a failed one aside, or a Send or Reply that arrived carried `comment` to any session.
    private func wasSent(_ comment: UUID, on file: ScreenshotKey) -> Bool {
        (unfailedLines(on: file) + arrivedSends(of: file)).contains { $0.carries(comment) }
    }

    /// Whether `pin` is a draft pin with no tag on it held.
    func isDraft(_ pin: Pin, on file: ScreenshotKey) -> Bool {
        !CommentTarget.isShared(pin, shared: sharedPins(on: file, countingTags: true))
    }

    /// The session an `@` in a comment on `pin` tags. On a draft pin it is `onBar`, the running session
    /// the bar shows. On any other it is the hand pick, or else the session the comment would go to, now
    /// or once it runs. Nil where `@` is plain text.
    func tagSession(for pin: Pin, isDraft: Bool, on file: ScreenshotKey, running: [AgentDestination], last: AgentAddress?,
                    picked: AgentAddress?, onBar: TagSession?) -> TagSession? {
        if isDraft { return onBar }
        if let picked { return named(picked, on: file, onBar: onBar) }
        let sessions = candidates(for: pin, on: file, last: last)
        return (CommentTarget.first(of: sessions, running: running)?.address ?? sessions.first).map { named($0, on: file, onBar: onBar) }
    }

    /// `session` with its names: the bar's when the bar shows it, else those that last tagged it on `file`.
    func named(_ session: AgentAddress, on file: ScreenshotKey, onBar: TagSession?) -> TagSession {
        if let onBar, onBar.address == session { return onBar }
        if let held = holds.values.first(where: { $0.file == file && $0.destination.address == session }) { return held.tagSession }
        let line = deliveries.last { $0.file == file.path && $0.address == session && $0.names?.isEmpty == false }
        return line?.tagSession ?? TagSession(address: session)
    }

    // MARK: What a comment shows

    func shown(comment: UUID, on file: ScreenshotKey) -> Shown? {
        if let hold = hold(on: file, comment: comment) {
            return Shown(state: .sending, client: hold.value.destination.address.client, reason: nil, session: hold.value.tagSession)
        }
        if let refusal = refusals[comment], refusal.file == file.path {
            return Shown(state: .failed, client: refusal.client, reason: Self.notRunningReason(refusal.client))
        }
        guard let delivery = deliveries.last(where: { $0.file == file.path && $0.comments.contains(comment) }) else { return nil }
        let hasGoneWithSend = delivery.status == .failed && arrivedSends(of: file).contains {
            $0.id != delivery.id && $0.at > delivery.at && $0.carries(comment)
        }
        guard !hasGoneWithSend else { return nil }
        return Shown(state: delivery.status, client: delivery.client, reason: delivery.reason, session: delivery.tagSession)
    }

    /// The client whose turn a delivery about `pin` started is running, and when that delivery went.
    func working(pin: UUID, on file: ScreenshotKey) -> (client: AgentClient, since: Date)? {
        guard turns.values.contains(where: \.working) else { return nil }
        return deliveries.last { $0.file == file.path && $0.pins.contains(pin) && turns[$0.id]?.working == true }
            .map { ($0.client, $0.at) }
    }

    /// The client whose running turn a line with `comment` started. Nil when a newer line about it is held up or did
    /// not go, which the comment says instead.
    func working(on comment: UUID, in file: ScreenshotKey) -> AgentClient? {
        guard turns.values.contains(where: \.working), let state = shown(comment: comment, on: file)?.state,
              state == .sent || state == .sending else { return nil }
        return deliveries.last { $0.file == file.path && $0.comments.contains(comment) && turns[$0.id]?.working == true }?.client
    }
}
