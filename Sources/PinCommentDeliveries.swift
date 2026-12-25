import Foundation

/// The comments the person posts in the editor, on their way to the screenshot's session and after
/// (ADR 0035). It holds each session's changes for the wait, hands the line to the session's client,
/// keeps what came back, and watches the turn the line started. Its records are its own, apart from
/// Send's requests: a delivery writes no image, takes no request slot, and leaves the card's Send state
/// alone (`docs/rules/send.md`).
@MainActor
final class CommentDeliveries {
    struct Hold {
        var file: ScreenshotKey
        let destination: AgentDestination
        var changes: HeldChanges
        /// The pins on which a comment tagged the destination as the session on the bar, or the hand pick, and when.
        var picks: [Pin.ID: Date] = [:]
        /// The names that tag the destination (`TagSession.names`).
        var names: [String] = []
        var tagSession: TagSession { TagSession(address: destination.address, names: names) }
    }

    /// The most deliveries and Sends' words kept, together. The oldest go first.
    static let kept = 1000

    /// The store's file, nil for a test that keeps nothing on disk.
    let store: URL?
    let connections: [AgentClient: any AgentConnection]
    let now: () -> TimeInterval
    let schedule: (TimeInterval, @escaping @MainActor @Sendable () -> Void) -> Void
    /// Called with the screenshot whose comments' deliveries changed.
    var changed: (ScreenshotKey) -> Void = { _ in }
    /// Whether a Send or Reply, by its request, reached its session, which Send's records say.
    var sendArrived: (String) -> Bool = { _ in true }

    var deliveries: [Delivery] = []
    /// The words each Send or Reply carried, apart from the live lines.
    var sends: [Delivery] = []
    /// The changes in their wait, by the id their delivery will have.
    private(set) var holds: [String: Hold] = [:]
    var destinations: [String: AgentDestination] = [:]
    var turns: [String: CommentTurnWatch] = [:]
    var queues: [String: QueueWatch] = [:]
    /// Tagged comments that found no session running, by comment.
    private(set) var refusals: [UUID: Refusal] = [:]
    /// The comments deleted before any session heard them. Undo brings each back as a draft, on a shared pin too.
    private(set) var deletedDrafts: Set<UUID> = []
    let started = Date()

    nonisolated static let defaultStore = Identity.applicationSupportURL.appendingPathComponent("comment-deliveries.json")

    init(store: URL?, connections: [AgentClient: any AgentConnection],
         now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime },
         schedule: @escaping (TimeInterval, @escaping @MainActor @Sendable () -> Void) -> Void = { seconds, work in
             DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { MainActor.assumeIsolated { work() } }
         }) {
        self.store = store
        self.connections = connections
        self.now = now
        self.schedule = schedule
        load()
    }

    // MARK: Changes

    /// Takes the person's changes from `before` to `after` to the screenshot's session, or holds them
    /// back (ADR 0038, ADR 0046). A comment no session has, new or edited, goes when it tags a session,
    /// and goes alone. A new one also goes on a shared pin, or while a tag posted before it on its pin is held.
    /// Any other is a draft that waits for Send or Reply, and so is a draft that an undo brings back. On a draft pin a tag means `onBar`, the running session the
    /// bar shows. On any other it means `picked`, the person's hand pick, or else the pin's own session.
    func update(on file: ScreenshotKey, from before: [Pin], to after: Drawing, running: [AgentDestination],
                last: @autoclosure () -> AgentAddress?, picked: AgentAddress? = nil, onBar: TagSession? = nil, grace: TimeInterval) {
        for (id, hold) in holds where hold.file == file {
            holds[id]?.changes.takeOutUndoneChanges(on: after.pins)
            guard holds[id]?.changes != hold.changes else { continue }
            dropIfEmpty(id, on: file)
            changed(file)
        }
        let changes = CommentChange.between(before, after.pins)
        guard !changes.isEmpty else { return }
        let last = last()
        let width = Double(max(after.pixels.width, 1)), height = Double(max(after.pixels.height, 1))
        let shared = sharedPins(on: file, countingTags: false)
        let pinsWithTagHeld = Set(after.pins.map(\.id).filter { holdsTag(on: $0, in: file) })
        var heard = heardComments(on: file)
        var stays = 0, drafts = 0
        let refused = refusals.count
        for var change in changes {
            var reason = HeldChanges.Reason.itsOwn
            if let comment = change.comment { refusals[comment] = nil }
            let was = before.first { $0.id == change.pin }
            guard let pin = after.pins.first(where: { $0.id == change.pin }) ?? was else { continue }
            let isShared = CommentTarget.isShared(pin, shared: shared)
            let handPick = picked.map { named($0, on: file, onBar: onBar) }
            var pending = change.comment.flatMap { hold(on: file, comment: $0) }
            let leftWait = pending.map { leaveWait($0, change, isShared: isShared, chosen: handPick, on: file) } == true
            if leftWait {
                pending = nil
                heard = heardComments(on: file)
            }
            let isDraft = isDraft(pin, on: file)
            let chosen = isDraft ? onBar : handPick
            let pick = pending == nil && tagsPick(change, chosen, on: file) ? chosen?.address : nil
            let sessions = pick.map { [$0] } ?? candidates(for: pin, comment: change.comment, on: file, last: last)
            let destination = pending?.value.destination ?? CommentTarget.first(of: sessions, running: running)
            let agentWrote = was?.comments.contains { $0.id == change.comment && $0.agent } == true
            let tagHeld = !isShared && destination.map { holdsTag(on: pin.id, in: file, to: $0.address) } == true
            if case .deleted(_, let comment, _) = change {
                let isDeletedDraft = pending == nil && !leftWait && !heard.contains(comment)
                if isDeletedDraft { deletedDrafts.insert(comment) } else { deletedDrafts.remove(comment) }
            }
            if pending == nil, change.isPost || leftWait, let comment = change.comment, let words = change.words, let destination,
               sessionHas(words, for: comment, on: file, session: destination.address) { continue }
            let isNew = change.comment.map { comment in
                pick.map { !known(on: file, to: $0).contains(comment) } ?? (!heard.contains(comment) && !agentWrote)
            } == true
            if pending == nil, isNew, let comment = change.comment, let words = change.words {
                let session = tagSession(for: pin, isDraft: isDraft, on: file, running: running, last: last, picked: picked, onBar: onBar)
                let tag = CommentTarget.tagged(words, session: session)
                let postedInTagsWait = tagHeld && pinsWithTagHeld.contains(pin.id)
                let goesUntagged = change.isPost && (isShared || postedInTagsWait) && !bringsBackDraft(change, on: pin, in: file)
                let wasSentBefore = isDraft && pick == nil && session != nil
                let isDraftUndeleted = change.isPost && deletedDrafts.contains(comment)
                let goesForItsTag = tag != nil && !wasSentBefore && !isDraftUndeleted
                guard goesForItsTag || goesUntagged else {
                    drafts += 1
                    continue
                }
                change = .posted(pin: change.pin, comment: comment, text: words, reopens: change.reopens)
                guard destination != nil, !isDraft || pick != nil else {
                    if let tag { refuse(comment, on: file, client: tag) } else { stays += 1 }
                    continue
                }
                if goesForItsTag, !isShared || !goesUntagged { reason = .tag }
            }
            guard let destination else {
                stays += 1
                continue
            }
            if reason == .itsOwn, tagHeld { reason = .heldTag }
            let known = known(on: file, to: destination.address)
            let isKnown = [was, pin].contains { CommentTarget.knows(destination.address, change, pin: $0, delivered: known) }
            guard isKnown else { continue }
            let item = HeldChanges.Item(change: change, number: pin.number,
                                        x: Double(pin.extent.minX) / width, y: Double(pin.extent.minY) / height)
            add(item, for: reason, on: file, to: destination, isPick: pick != nil,
                names: named(destination.address, on: file, onBar: onBar).names, grace: grace)
        }
        if refusals.count < refused { changed(file) }
        if drafts > 0 { Log.write("[comments] draft \(file.name) comments=\(drafts): they wait for Send") }
        if stays > 0 {
            Log.write("[comments] stay \(file.name) changes=\(stays): no session they go to is running")
        }
    }

    /// Takes the comment `change` is about out of its wait in `held` when it no longer goes there: it lost
    /// the tag it was going for, or it tags `chosen`, the hand pick, by name now. True when it left.
    private func leaveWait(_ held: (key: String, value: Hold), _ change: CommentChange, isShared: Bool, chosen: TagSession?,
                           on file: ScreenshotKey) -> Bool {
        guard let comment = change.comment else { return false }
        if let words = change.words {
            let isTagged = CommentTarget.tagged(words, session: held.value.tagSession) != nil
            holds[held.key]?.changes.retag(comment, tagged: isTagged, onSharedPin: isShared)
        }
        let tookBackPick = isShared && takesBackPick(change, held: held.value)
        if tookBackPick || movesPick(change, held: held.value, to: chosen) { holds[held.key]?.changes.takeOut(comment) }
        guard hold(on: file, comment: comment) == nil else { return false }
        dropIfEmpty(held.key, on: file)
        changed(file)
        return true
    }

    /// A comment that tags `client` found no running session to go to: it says so until it goes.
    private func refuse(_ comment: UUID, on file: ScreenshotKey, client: AgentClient) {
        refusals[comment] = Refusal(file: file.path, client: client)
        Log.write("[comments] not sent \(file.name): it tags \(client.rawValue) and no session of it is running")
        changed(file)
    }

    /// Send or Reply took `pins` on `file`, so none of their comments says "Not sent" any more.
    func sendCarried(_ pins: [Pin], on file: ScreenshotKey, request: String, to destination: AgentDestination) {
        let refused = refusals.count
        for comment in pins.flatMap(\.comments) { refusals[comment.id] = nil }
        if refusals.count < refused { changed(file) }
        remember(pins, on: file, request: request, to: destination)
    }

    /// Holds `item` for `destination`, whose `names` tag it, with what already waits for it, so one line carries them all.
    private func add(_ item: HeldChanges.Item, for reason: HeldChanges.Reason, on file: ScreenshotKey, to destination: AgentDestination,
                     isPick: Bool, names: [String], grace: TimeInterval) {
        if let id = holds.first(where: { $0.value.file == file && $0.value.destination.address == destination.address })?.key {
            holds[id]?.changes.add(item, for: reason)
            let earlier = holds[id]?.names ?? []
            holds[id]?.names = TagSession(address: destination.address, names: names).keeping(earlier).names
            if isPick { holds[id]?.picks[item.change.pin] = Date() }
            dropIfEmpty(id, on: file)
            return changed(file)
        }
        var changes = HeldChanges()
        changes.add(item, for: reason)
        let id = UUID().uuidString.lowercased()
        holds[id] = Hold(file: file, destination: destination, changes: changes, picks: isPick ? [item.change.pin: Date()] : [:], names: names)
        Log.write("[comments] held \(id) \(file.name) to \(destination.address.description) for \(Int(grace * 1000))ms")
        changed(file)
        guard grace > 0 else { return release(id) }
        schedule(grace) { [weak self] in self?.release(id) }
    }

    private func dropIfEmpty(_ id: String, on file: ScreenshotKey) {
        guard holds[id]?.changes.isEmpty == true else { return }
        holds[id] = nil
        Log.write("[comments] held \(id) went empty \(file.name)")
    }

    // MARK: Handing the line over

    private func release(_ id: String) {
        guard let hold = holds.removeValue(forKey: id), !hold.changes.isEmpty else { return }
        guard let connection = connections[hold.destination.address.client] else { return }
        deliveries.append(sending(id, hold))
        destinations[id] = hold.destination
        let line = hold.changes.line(file: hold.file.url.path)
        connection.submit(line, to: hold.destination, watchingTurn: false) { outcome in
            DispatchQueue.main.async { MainActor.assumeIsolated { self.finish(id, outcome) } }
        }
        changed(hold.file)
    }

    /// The delivery `hold`'s line becomes as it goes.
    private func sending(_ id: String, _ hold: Hold) -> Delivery {
        let pins = hold.changes.items.map(\.change.pin)
        return Delivery(id: id, file: hold.file.path, client: hold.destination.address.client, session: hold.destination.address.id,
                        sessionName: hold.destination.name, comments: hold.changes.comments, words: hold.changes.words,
                        pins: pins, at: Date(), status: .sending, picks: hold.picks.filter { pins.contains($0.key) }, names: hold.names)
    }

    private func finish(_ id: String, _ outcome: SubmissionOutcome) {
        guard record(outcome, for: id), let delivery = deliveries.first(where: { $0.id == id }) else { return }
        switch outcome {
        case .accepted:
            watchTurn(id)
        case .queued:
            watchQueue(delivery)
        default:
            break
        }
        changed(ScreenshotKey(asGiven: delivery.file))
    }

    /// Writes `outcome` into delivery `id` and logs it, saving the store unless `save` is false. False
    /// when the delivery is gone.
    @discardableResult
    private func record(_ outcome: SubmissionOutcome, for id: String, save saves: Bool = true) -> Bool {
        guard let index = deliveries.firstIndex(where: { $0.id == id }) else { return false }
        switch outcome {
        case .accepted: deliveries[index].status = .sent
        case .queued(_, _, let line):
            deliveries[index].status = .queued
            deliveries[index].line = line
        case .uncertain: deliveries[index].status = .uncertain
        case .notSubmitted, .destinationChanged: deliveries[index].status = .failed
        }
        deliveries[index].reason = outcome.reason
        let delivery = deliveries[index]
        Log.write("[comments] \(delivery.status.rawValue) \(id) \(delivery.address.description) comments=\(delivery.comments.count) \(outcome.detail)")
        if saves { save() }
        return true
    }

    // MARK: Quitting, renaming, deleting

    /// Quit: every held line goes now, and the answers that come within `limit` are kept.
    func releaseHeld(waitingUpTo limit: TimeInterval = 2) {
        let group = DispatchGroup()
        let answers = Answers()
        for (id, hold) in holds where !hold.changes.isEmpty {
            guard let connection = connections[hold.destination.address.client] else { continue }
            deliveries.append(sending(id, hold))
            group.enter()
            connection.submit(hold.changes.line(file: hold.file.url.path), to: hold.destination, watchingTurn: false) { outcome in
                answers.set(id, outcome)
                group.leave()
            }
            Log.write("[comments] released at quit \(id)")
        }
        holds = [:]
        _ = group.wait(timeout: .now() + limit)
        for (id, outcome) in answers.all { record(outcome, for: id, save: false) }
        save()
    }

    private final class Answers: @unchecked Sendable {
        private let lock = NSLock()
        private var answers: [String: SubmissionOutcome] = [:]
        func set(_ id: String, _ outcome: SubmissionOutcome) { lock.lock(); answers[id] = outcome; lock.unlock() }
        var all: [String: SubmissionOutcome] { lock.lock(); defer { lock.unlock() }; return answers }
    }

    func renamed(_ renames: [FolderWrites.Rename]) {
        var moved = false
        for rename in renames {
            for (id, hold) in holds where hold.file == rename.from { holds[id]?.file = rename.to }
            for (comment, refusal) in refusals where refusal.file == rename.from.path { refusals[comment]?.file = rename.to.path }
            for index in deliveries.indices where deliveries[index].file == rename.from.path {
                deliveries[index].file = rename.to.path
                moved = true
            }
            for index in sends.indices where sends[index].file == rename.from.path {
                sends[index].file = rename.to.path
                moved = true
            }
        }
        if moved { save() }
    }

    func cancelHeld(of file: ScreenshotKey) {
        for (id, hold) in holds where hold.file == file {
            holds[id] = nil
            Log.write("[comments] cancelled \(id) \(file.name): the screenshot was deleted or left the folder")
        }
    }

    func filesRemoved(_ files: [ScreenshotKey]) {
        files.forEach(cancelHeld)
        let paths = Set(files.map(\.path))
        refusals = refusals.filter { !paths.contains($0.value.file) }
        let gone = Set(deliveries.filter { paths.contains($0.file) }.map(\.id))
        let sent = sends.count
        sends.removeAll { paths.contains($0.file) }
        guard !gone.isEmpty || sends.count < sent else { return }
        deliveries.removeAll { gone.contains($0.id) }
        for id in gone { forget(id) }
        save()
    }

    func forget(_ id: String) {
        turns[id] = nil
        queues[id] = nil
        destinations[id] = nil
    }
}
