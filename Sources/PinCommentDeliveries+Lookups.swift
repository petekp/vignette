import Foundation

// MARK: What the holds and deliveries say about a comment or a pin

extension CommentDeliveries {
    /// The pins on `file` that a line took, or is holding, a comment of to a session. A draft pin whose
    /// tag is held counts only with `countingTags`: its posts go only for the tag.
    func sharedPins(on file: ScreenshotKey, countingTags: Bool) -> Set<Pin.ID> {
        let sent = deliveries.filter { $0.file == file.path && $0.status != .failed }.flatMap(\.pins)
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
        let sent = deliveries.filter { $0.file == file.path && $0.status != .failed }.flatMap(\.comments)
        return Set(sent + holds.values.filter { $0.file == file }.flatMap(\.changes.comments))
    }

    func hold(on file: ScreenshotKey, comment: UUID) -> (key: String, value: Hold)? {
        holds.first { $0.value.file == file && $0.value.changes.comments.contains(comment) }
    }

    /// The comment ids on `file` that `session` has, may have, or gets when its wait ends: every
    /// delivery to it but a failed one, and its held changes.
    func known(on file: ScreenshotKey, to session: AgentAddress) -> Set<UUID> {
        let sent = deliveries.filter { $0.file == file.path && $0.address == session && $0.status != .failed }.flatMap(\.comments)
        let held = holds.values.filter { $0.file == file && $0.destination.address == session }.flatMap(\.changes.comments)
        return Set(sent + held)
    }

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
