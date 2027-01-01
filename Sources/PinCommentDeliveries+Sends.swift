import Foundation

// MARK: The comments a Send or Reply carries

extension CommentDeliveries {
    /// Records the comments each of `noteCards` carries. The record of a line that waits is saved off the main thread, and is on disk
    /// before that line leaves, or a crash could show a comment that went as not sent.
    func follow(_ noteCards: LiveNoteCards, storedIn requests: ScreenshotRequests) {
        noteCards.onPinsSent = { [weak self, unowned requests] pins, key, request, destination in
            self?.sendCarried(pins, on: key, request: request, to: destination, isHeld: requests.grace(of: request) != nil)
        }
        requests.callbacks.handsOver = { [weak self] in self?.finishSaves() }
    }

    /// Send or Reply took `pins` on `file`, so none of their comments says "Not sent" any more, and those
    /// waiting for the same session go in its line alone. `isHeld`: the line has not left, and does not before `finishSaves`.
    func sendCarried(_ pins: [Pin], on file: ScreenshotKey, request: String, to destination: AgentDestination, isHeld: Bool = false) {
        let refused = refusals.count
        for comment in pins.flatMap(\.comments) { refusals[comment.id] = nil }
        let joined = joinSend(pins, on: file, request: request, to: destination.address)
        if joined || refusals.count < refused { changed(file) }
        remember(pins, on: file, request: request, to: destination, savesLater: isHeld)
    }

    /// Moves the comments of `pins` that wait for `session` into a delivery with the id of Send's
    /// `request`, which follows that request from here. True when there were any.
    private func joinSend(_ pins: [Pin], on file: ScreenshotKey, request: String, to session: AgentAddress) -> Bool {
        guard let id = holds.first(where: { $0.value.file == file && $0.value.destination.address == session })?.key,
              var joining = holds[id] else { return false }
        let carried = Dictionary(pins.flatMap(\.comments).map { ($0.id, $0.text) }, uniquingKeysWith: { _, last in last })
        var left = joining.changes
        joining.changes = left.takeOut(carried: carried)
        guard !joining.changes.isEmpty else { return false }
        holds[id]?.changes = left
        deliveries.append(sending(request, joining))
        destinations[request] = joining.destination
        Log.write("[comments] joined \(request) \(session.description) comments=\(joining.changes.comments.count)")
        dropIfEmpty(id, on: file)
        return true
    }

    /// Whether `delivery` is comments that joined a Send, whose line has its request's id.
    func joinedSend(_ delivery: Delivery) -> Bool {
        sends.contains { $0.id == delivery.id }
    }

    /// Send's `request` stands at `status` now, and so do the comments that joined it. A failure is final.
    /// `line` is the one a Codex thread's queue holds, which the next launch watches.
    func sendChanged(_ request: String, to status: Status, reason: String? = nil, line: QueuedLine? = nil) {
        guard let send = sends.last(where: { $0.id == request }) else { return }
        defer { changed(ScreenshotKey(asGiven: send.file)) }
        guard let index = deliveries.firstIndex(where: { $0.id == request }) else { return }
        let was = deliveries[index]
        let isNew = was.status != status || reason != nil && was.reason != reason
        let forgetsItWasSent = was.status == .sent && status == .uncertain
        guard was.status != .failed, isNew, !forgetsItWasSent else { return }
        deliveries[index].status = status
        deliveries[index].reason = reason
        deliveries[index].line = status == .queued ? line ?? was.line : nil
        Log.write("[comments] \(status.rawValue) \(request) \(was.address.description) comments=\(was.comments.count) with its send")
        if status == .failed { lose(was) }
        save()
        if status == .sent, was.status != .sent { watchTurn(request) }
    }

    /// Send's `request` was taken back before its session got it, so the comments that joined it are drafts again.
    func sendTakenBack(_ request: String) {
        guard let send = sends.last(where: { $0.id == request }) else { return }
        sends.removeAll { $0.id == request }
        if let index = deliveries.firstIndex(where: { $0.id == request }) {
            let delivery = deliveries.remove(at: index)
            Log.write("[comments] taken back \(request) \(delivery.address.description) comments=\(delivery.comments.count) with its send")
            forget(request)
            lose(delivery)
        }
        save()
        changed(ScreenshotKey(asGiven: send.file))
    }

    /// The session never got `delivery`: its comments are drafts, and what is held about them is dropped.
    private func lose(_ delivery: Delivery) {
        let file = ScreenshotKey(asGiven: delivery.file)
        let has = unfailedLines(on: file).filter { $0.address == delivery.address }.flatMap(\.comments)
        let lost = Set(delivery.comments).subtracting(has)
        deletedDrafts.formUnion(lost)
        for (id, hold) in holds where hold.file == file && hold.destination.address == delivery.address {
            holds[id]?.changes.takeOut(lost: lost) { CommentTarget.tagged($0, session: hold.tagSession) != nil }
            dropIfEmpty(id, on: file)
        }
    }

    /// The Sends that comments joined and whose answer was not in the store when the app last quit.
    var unansweredSends: [String] {
        deliveries.filter { $0.status == .uncertain && $0.reason == nil && joinedSend($0) }.map(\.id)
    }
}
