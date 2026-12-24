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
        /// The pins on which a comment tagged the destination while it was the person's hand pick, and when.
        var picks: [Pin.ID: Date] = [:]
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
    /// The words each Send or Reply carried, which `heard` reads, apart from the live lines.
    var sends: [Delivery] = []
    /// The changes in their wait, by the id their delivery will have.
    private(set) var holds: [String: Hold] = [:]
    var destinations: [String: AgentDestination] = [:]
    var turns: [String: CommentTurnWatch] = [:]
    var queues: [String: QueueWatch] = [:]
    /// Tagged comments that found no session running, by comment.
    private(set) var refusals: [UUID: Refusal] = [:]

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
    /// back (ADR 0038). A new comment goes on a shared pin, or when it tags the agent. Any other new
    /// comment, or an edit of one no session has, is a draft that waits for Send or Reply. `picked` is
    /// the session the person picked by hand in the bar, which a comment that tags its agent goes to.
    func update(on file: ScreenshotKey, from before: [Pin], to after: Drawing, running: [AgentDestination],
                last: @autoclosure () -> AgentAddress?, picked: AgentAddress? = nil, grace: TimeInterval) {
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
        let shared = sharedPins(on: file, countingTags: false), heard = heardComments(on: file)
        var stays = 0, drafts = 0
        let refused = refusals.count
        for var change in changes {
            var reason = HeldChanges.Reason.itsOwn, drafted: [HeldChanges.Item] = []
            if let comment = change.comment { refusals[comment] = nil }
            let was = before.first { $0.id == change.pin }
            guard let pin = after.pins.first(where: { $0.id == change.pin }) ?? was else { continue }
            let isShared = CommentTarget.isShared(pin, shared: shared)
            var pending = change.comment.flatMap { hold(on: file, comment: $0) }
            let tookBackPick = pending.map { isShared && takesBackPick(change, held: $0.value) } == true
            if tookBackPick, let held = pending, let comment = change.comment {
                holds[held.key]?.changes.takeOut(comment)
                dropIfEmpty(held.key, on: file)
                changed(file)
                pending = nil
            }
            let pick = pending == nil && tagsPick(change, picked, on: file) ? picked : nil
            let sessions = pick.map { [$0] } ?? candidates(for: pin, comment: change.comment, on: file, last: last)
            let destination = pending?.value.destination ?? CommentTarget.first(of: sessions, running: running)
            let agentWrote = was?.comments.contains { $0.id == change.comment && $0.agent } == true
            let tagHeld = !isShared && destination.map { holdsTag(on: pin.id, in: file, to: $0.address) } == true
            if let pending, let comment = change.comment, let words = change.words, !isShared {
                holds[pending.key]?.changes.retag(comment, tagged: CommentTarget.tagged(words, agent: pending.value.destination.address.client) != nil)
                if hold(on: file, comment: comment) == nil {
                    dropIfEmpty(pending.key, on: file)
                    changed(file)
                    drafts += 1
                    continue
                }
            }
            if pending == nil, change.isPost || tookBackPick, let comment = change.comment, let words = change.words, let destination,
               sessionHas(words, for: comment, on: file, session: destination.address) { continue }
            let isNew = change.comment.map { comment in
                pick.map { !known(on: file, to: $0).contains(comment) } ?? (!heard.contains(comment) && !agentWrote)
            } == true
            if pending == nil, isNew, let comment = change.comment, let words = change.words {
                let tag = CommentTarget.tagged(words, agent: agent(for: pin, on: file, running: running, last: last, picked: picked))
                guard tag != nil || (change.isPost && (isShared || tagHeld)) else {
                    drafts += 1
                    continue
                }
                change = .posted(pin: change.pin, comment: comment, text: words, reopens: change.reopens)
                guard let destination else {
                    if let tag { refuse(comment, on: file, client: tag) } else { stays += 1 }
                    continue
                }
                if !isShared, tag != nil {
                    reason = .tag
                    drafted = draftItems(on: pin, besides: comment, heard: heard, file: file, place: (width, height))
                }
            }
            guard let destination else {
                stays += 1
                continue
            }
            if reason == .itsOwn, tagHeld { reason = .heldTag }
            let known = known(on: file, to: destination.address)
            guard CommentTarget.knows(destination.address, change, pin: was ?? pin, delivered: known) else { continue }
            let item = HeldChanges.Item(change: change, number: pin.number,
                                        x: Double(pin.extent.minX) / width, y: Double(pin.extent.minY) / height)
            add(item, for: reason, drafts: drafted, on: file, to: destination, isPick: pick != nil, grace: grace)
        }
        if refusals.count < refused { changed(file) }
        if drafts > 0 { Log.write("[comments] draft \(file.name) comments=\(drafts): they wait for Send") }
        if stays > 0 {
            Log.write("[comments] stay \(file.name) changes=\(stays): no session they go to is running")
        }
    }

    /// The draft pin `pin`'s other drafts, which go with a comment that tags the agent, in the pin's
    /// order, since the tag may be about them: the person's comments no session has or is holding.
    private func draftItems(on pin: Pin, besides tagged: UUID, heard: Set<UUID>, file: ScreenshotKey,
                            place: (width: Double, height: Double)) -> [HeldChanges.Item] {
        pin.comments.filter { $0.id != tagged && !$0.agent && !heard.contains($0.id) && hold(on: file, comment: $0.id) == nil }
            .map { comment in
                HeldChanges.Item(change: .posted(pin: pin.id, comment: comment.id, text: comment.text, reopens: false),
                                 number: pin.number, x: Double(pin.extent.minX) / place.width, y: Double(pin.extent.minY) / place.height)
            }
    }

    /// A comment that tags `client` found no running session to go to: it says so until it goes.
    private func refuse(_ comment: UUID, on file: ScreenshotKey, client: AgentClient) {
        refusals[comment] = Refusal(file: file.path, client: client)
        Log.write("[comments] not sent \(file.name): it tags \(client.rawValue) and no session of it is running")
        changed(file)
    }

    /// Send or Reply took `comments` on `file`, so none of them says "Not sent" any more.
    func sendCarried(_ pins: [Pin], on file: ScreenshotKey, request: String, to destination: AgentDestination) {
        let refused = refusals.count
        for comment in pins.flatMap(\.comments) { refusals[comment.id] = nil }
        if refusals.count < refused { changed(file) }
        remember(pins, on: file, request: request, to: destination)
    }

    /// Holds `item`, and a tag's drafts, for `destination`, so one line carries them all.
    private func add(_ item: HeldChanges.Item, for reason: HeldChanges.Reason, drafts: [HeldChanges.Item], on file: ScreenshotKey,
                     to destination: AgentDestination, isPick: Bool, grace: TimeInterval) {
        for comment in (drafts + [item]).compactMap(\.change.comment) { refusals[comment] = nil }
        if let id = holds.first(where: { $0.value.file == file && $0.value.destination.address == destination.address })?.key {
            holds[id]?.changes.add(item, for: reason, drafts: drafts)
            if isPick { holds[id]?.picks[item.change.pin] = Date() }
            dropIfEmpty(id, on: file)
            return changed(file)
        }
        var changes = HeldChanges()
        changes.add(item, for: reason, drafts: drafts)
        let id = UUID().uuidString.lowercased()
        holds[id] = Hold(file: file, destination: destination, changes: changes, picks: isPick ? [item.change.pin: Date()] : [:])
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
                        pins: pins, at: Date(), status: .sending, picks: hold.picks.filter { pins.contains($0.key) })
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

    /// A rename carries the held changes and the records to the new name.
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

    /// The screenshot was deleted, or left the folder: its held changes go nowhere.
    func cancelHeld(of file: ScreenshotKey) {
        for (id, hold) in holds where hold.file == file {
            holds[id] = nil
            Log.write("[comments] cancelled \(id) \(file.name): the screenshot was deleted or left the folder")
        }
    }

    /// The screenshots left the folder: their held changes go nowhere, and their deliveries and their
    /// watches go.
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
