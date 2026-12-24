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

    /// Whether the hold for `session` on `file` holds a post that tags the agent on the draft pin `pin`.
    func holdsTag(on pin: Pin.ID, in file: ScreenshotKey, to session: AgentAddress) -> Bool {
        holds.values.contains { $0.file == file && $0.destination.address == session && $0.changes.holdsTag(on: pin) }
    }

    /// The comments on `file` that any session has, may have, or gets when its wait ends.
    func heardComments(on file: ScreenshotKey) -> Set<UUID> {
        let sent = unfailedLines(on: file).flatMap(\.comments)
        return Set(sent + holds.values.filter { $0.file == file }.flatMap(\.changes.comments))
    }

    func hold(on file: ScreenshotKey, comment: UUID) -> (key: String, value: Hold)? {
        holds.first { $0.value.file == file && $0.value.changes.comments.contains(comment) }
    }

    /// The comment ids on `file` that `session` has, may have, or gets when its wait ends: every
    /// delivery to it but a failed one, and its held changes.
    func known(on file: ScreenshotKey, to session: AgentAddress) -> Set<UUID> {
        let sent = unfailedLines(on: file).filter { $0.address == session }.flatMap(\.comments)
        let held = holds.values.filter { $0.file == file && $0.destination.address == session }.flatMap(\.changes.comments)
        return Set(sent + held)
    }

    // MARK: The session a change goes to

    /// The sessions a change on `pin` may go to when it does not tag the hand pick's agent, in the order
    /// they are tried. A comment that went to a session picked by hand stays with it. So does a pin no
    /// agent commented on, and neither falls to a session the person did not pick when it has ended.
    func candidates(for pin: Pin, comment: UUID? = nil, on file: ScreenshotKey, last: AgentAddress?) -> [AgentAddress] {
        if let comment, let session = pickedSession(of: comment, on: pin.id, in: file) { return [session] }
        if CommentTarget.session(of: pin) == nil, let session = pickedSession(of: pin.id, on: file) { return [session] }
        return CommentTarget.candidates(for: pin, last: last)
    }

    /// The session `comment` last went to, when it tagged that session as the person's hand pick.
    private func pickedSession(of comment: UUID, on pin: Pin.ID, in file: ScreenshotKey) -> AgentAddress? {
        let lines = unfailedLines(on: file).filter { $0.carries(comment) }
        guard let session = lines.last?.address, lines.contains(where: { $0.address == session && $0.picks?[pin] != nil }) else { return nil }
        return session
    }

    /// The session a comment on `pin` last tagged as the person's hand pick, until a later Send or Reply
    /// that carried the pin reaches another session.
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

    /// Whether `change` posts or edits a comment whose words tag the agent of `picked`, the hand pick. An
    /// undo that brings back a comment a session was sent is no new post, and goes where the comment went.
    func tagsPick(_ change: CommentChange, _ picked: AgentAddress?, on file: ScreenshotKey) -> Bool {
        guard let picked, let comment = change.comment, let words = change.words,
              CommentTarget.tagged(words, agent: picked.client) != nil else { return false }
        return !change.isPost || !wasSent(comment, on: file)
    }

    /// Whether `change` takes back, in the wait, the tag that sent `held` a comment some session already
    /// had: an undo, another edit or a deletion.
    func takesBackPick(_ change: CommentChange, held: Hold) -> Bool {
        guard held.picks[change.pin] != nil, let comment = change.comment, wasSent(comment, on: held.file) else { return false }
        return change.words.map { CommentTarget.tagged($0, agent: held.destination.address.client) == nil } ?? true
    }

    /// Whether a live line, a failed one aside, or a Send or Reply that arrived carried `comment` to any session.
    private func wasSent(_ comment: UUID, on file: ScreenshotKey) -> Bool {
        (unfailedLines(on: file) + arrivedSends(of: file)).contains { $0.carries(comment) }
    }

    /// The agent an `@` in a comment on `pin` tags: the hand pick's, or else the agent of the session the
    /// comment would go to, now or once it runs. Nil with neither.
    func agent(for pin: Pin, on file: ScreenshotKey, running: [AgentDestination], last: AgentAddress?, picked: AgentAddress? = nil) -> AgentClient? {
        if let picked { return picked.client }
        let sessions = candidates(for: pin, on: file, last: last)
        return (CommentTarget.first(of: sessions, running: running)?.address ?? sessions.first)?.client
    }

    /// The agent the popover's placeholder offers to tag on `pin`: nil on a shared pin, whose comments
    /// go as posted, and with no session the pin's comments would go to.
    func tag(for pin: Pin, on file: ScreenshotKey, running: [AgentDestination], last: AgentAddress?, picked: AgentAddress? = nil) -> AgentClient? {
        guard !CommentTarget.isShared(pin, shared: sharedPins(on: file, countingTags: true)) else { return nil }
        return agent(for: pin, on: file, running: running, last: last, picked: picked)
    }

    // MARK: What a comment shows

    /// The newest delivery of `comment` on `file`, or its wait.
    func shown(comment: UUID, on file: ScreenshotKey) -> Shown? {
        if let hold = hold(on: file, comment: comment) {
            return Shown(state: .sending, client: hold.value.destination.address.client, reason: nil)
        }
        if let refusal = refusals[comment], refusal.file == file.path {
            return Shown(state: .failed, client: refusal.client, reason: Self.notRunningReason(refusal.client))
        }
        guard let delivery = deliveries.last(where: { $0.file == file.path && $0.comments.contains(comment) }) else { return nil }
        return Shown(state: delivery.status, client: delivery.client, reason: delivery.reason)
    }

    /// The client whose turn a delivery about `pin` started is running, and when that delivery went.
    func working(pin: UUID, on file: ScreenshotKey) -> (client: AgentClient, since: Date)? {
        deliveries.last { $0.file == file.path && $0.pins.contains(pin) && turns[$0.id]?.working == true }
            .map { ($0.client, $0.at) }
    }
}
