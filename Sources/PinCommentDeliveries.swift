import Foundation

/// The comments the person posts in the editor, on their way to the screenshot's session and after
/// (ADR 0035). It holds each session's changes for the wait, hands the line to the session's client,
/// keeps what came back, and watches the turn the line started. Its records are its own, apart from
/// Send's requests: a delivery writes no image, takes no request slot, and leaves the card's Send state
/// alone (`docs/rules/send.md`).
@MainActor
final class CommentDeliveries {
    private struct Hold {
        var file: ScreenshotKey
        let destination: AgentDestination
        var changes: HeldChanges
    }

    /// The most deliveries kept. The oldest go first.
    static let kept = 1000

    /// The store's file, nil for a test that keeps nothing on disk.
    let store: URL?
    let connections: [AgentClient: any AgentConnection]
    let now: () -> TimeInterval
    let schedule: (TimeInterval, @escaping @MainActor @Sendable () -> Void) -> Void
    /// Called with the screenshot whose comments' deliveries changed.
    var changed: (ScreenshotKey) -> Void = { _ in }

    var deliveries: [Delivery] = []
    /// The changes in their wait, by the id their delivery will have.
    private var holds: [String: Hold] = [:]
    var destinations: [String: AgentDestination] = [:]
    var turns: [String: CommentTurnWatch] = [:]
    var queues: [String: QueueWatch] = [:]
    /// Tagged comments that found no session running, by comment.
    private var refusals: [UUID: Refusal] = [:]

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
    /// comment, or an edit of one no session has, is a draft that waits for Send or Reply.
    func update(on file: ScreenshotKey, from before: [Pin], to after: Drawing, running: [AgentDestination],
                last: @autoclosure () -> AgentAddress?, grace: TimeInterval) {
        let changes = CommentChange.between(before, after.pins)
        guard !changes.isEmpty else { return }
        let last = last()
        let width = Double(max(after.pixels.width, 1)), height = Double(max(after.pixels.height, 1))
        let shared = sharedPins(on: file), heard = heardComments(on: file)
        var stays = 0, drafts = 0
        let refused = refusals.count
        for var change in changes {
            var drafted: [HeldChanges.Item] = []
            if let comment = change.comment { refusals[comment] = nil }
            let was = before.first { $0.id == change.pin }
            guard let pin = after.pins.first(where: { $0.id == change.pin }) ?? was else { continue }
            let pending = change.comment.flatMap { hold(on: file, comment: $0) }
            let destination = pending?.destination ?? CommentTarget.destination(for: pin, last: last, running: running)
            let agentWrote = was?.comments.contains { $0.id == change.comment && $0.agent } == true
            if pending == nil, let comment = change.comment, let words = change.words, !heard.contains(comment), !agentWrote {
                let isShared = CommentTarget.isShared(pin, shared: shared)
                let tag = CommentTarget.tagged(words, agent: Self.agent(for: pin, destination: destination, last: last))
                guard tag != nil || (change.isPost && isShared) else {
                    drafts += 1
                    continue
                }
                change = .posted(pin: change.pin, comment: comment, text: words, reopens: change.reopens)
                guard let destination else {
                    if let tag { refuse(comment, on: file, client: tag) } else { stays += 1 }
                    continue
                }
                if !isShared { drafted = draftItems(on: pin, besides: comment, heard: heard, file: file, place: (width, height)) }
            }
            guard let destination else {
                stays += 1
                continue
            }
            let known = known(on: file, to: destination.address)
            guard CommentTarget.knows(destination.address, change, pin: was ?? pin, delivered: known) else { continue }
            let item = HeldChanges.Item(change: change, number: pin.number,
                                        x: Double(pin.extent.minX) / width, y: Double(pin.extent.minY) / height)
            add(item, along: drafted, on: file, to: destination, grace: grace)
        }
        if refusals.count < refused { changed(file) }
        if drafts > 0 { Log.write("[comments] draft \(file.name) comments=\(drafts): they wait for Send") }
        if stays > 0 {
            Log.write("[comments] stay \(file.name) changes=\(stays): \(last.map { "\($0.description) is not running" } ?? "no session")")
        }
    }

    /// The agent a comment on `pin` names to go at once: the destination's, or else the agent of the
    /// session it would go to once running.
    private static func agent(for pin: Pin, destination: AgentDestination?, last: AgentAddress?) -> AgentClient? {
        destination?.address.client ?? CommentTarget.candidates(for: pin, last: last).first?.client
    }

    /// The agent the popover's placeholder offers to tag on `pin`: nil on a shared pin, whose comments
    /// go as posted, and with no session the pin's comments would go to.
    func tag(for pin: Pin, on file: ScreenshotKey, running: [AgentDestination], last: AgentAddress?) -> AgentClient? {
        guard !CommentTarget.isShared(pin, shared: sharedPins(on: file)) else { return nil }
        return Self.agent(for: pin, destination: CommentTarget.destination(for: pin, last: last, running: running), last: last)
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
    func sendCarried(_ comments: [UUID], on file: ScreenshotKey) {
        let refused = refusals.count
        for comment in comments { refusals[comment] = nil }
        if refusals.count < refused { changed(file) }
    }

    /// The pins on `file` that a line took, or is holding, a comment of to a session.
    private func sharedPins(on file: ScreenshotKey) -> Set<Pin.ID> {
        let sent = deliveries.filter { $0.file == file.path && $0.status != .failed }.flatMap(\.pins)
        let held = holds.values.filter { $0.file == file }.flatMap { $0.changes.items.map(\.change.pin) }
        return Set(sent + held)
    }

    /// The comments on `file` that any session has, may have, or gets when its wait ends.
    private func heardComments(on file: ScreenshotKey) -> Set<UUID> {
        let sent = deliveries.filter { $0.file == file.path && $0.status != .failed }.flatMap(\.comments)
        return Set(sent + holds.values.filter { $0.file == file }.flatMap(\.changes.comments))
    }

    /// The comments on `pins` that `session` took in from a line that went after the second their words
    /// were written in: what Send and Reply leave out. One edited since has words the session never got.
    func heard(_ pins: [Pin], on file: ScreenshotKey, by session: AgentAddress) -> Set<UUID> {
        let lines = deliveries.filter { $0.file == file.path && $0.address == session && $0.status == .sent }
        let told = pins.flatMap(\.comments).filter { comment in
            lines.contains { $0.comments.contains(comment.id) && $0.at >= comment.at.map { $0 + 1 } ?? .distantPast }
        }
        return Set(told.map(\.id))
    }

    private func hold(on file: ScreenshotKey, comment: UUID) -> Hold? {
        holds.values.first { $0.file == file && $0.changes.comments.contains(comment) }
    }

    /// Holds `item` and the drafts it takes along for `destination`, so one line carries them all.
    private func add(_ item: HeldChanges.Item, along drafts: [HeldChanges.Item], on file: ScreenshotKey,
                     to destination: AgentDestination, grace: TimeInterval) {
        for comment in (drafts + [item]).compactMap(\.change.comment) { refusals[comment] = nil }
        if let id = holds.first(where: { $0.value.file == file && $0.value.destination.address == destination.address })?.key {
            holds[id]?.changes.add(item, along: drafts)
            if holds[id]?.changes.isEmpty == true {
                holds[id] = nil
                Log.write("[comments] held \(id) went empty \(file.name)")
            }
            return changed(file)
        }
        var changes = HeldChanges()
        changes.add(item, along: drafts)
        let id = UUID().uuidString.lowercased()
        holds[id] = Hold(file: file, destination: destination, changes: changes)
        Log.write("[comments] held \(id) \(file.name) to \(destination.address.description) for \(Int(grace * 1000))ms")
        changed(file)
        guard grace > 0 else { return release(id) }
        schedule(grace) { [weak self] in self?.release(id) }
    }

    /// The comment ids on `file` that `session` has, may have, or gets when its wait ends: every
    /// delivery to it but a failed one, and its held changes.
    private func known(on file: ScreenshotKey, to session: AgentAddress) -> Set<UUID> {
        let sent = deliveries.filter { $0.file == file.path && $0.address == session && $0.status != .failed }.flatMap(\.comments)
        let held = holds.values.filter { $0.file == file && $0.destination.address == session }.flatMap(\.changes.comments)
        return Set(sent + held)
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
        Delivery(id: id, file: hold.file.path, client: hold.destination.address.client, session: hold.destination.address.id,
                 sessionName: hold.destination.name, comments: hold.changes.comments,
                 pins: hold.changes.items.map(\.change.pin), at: Date(), status: .sending)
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
        }
        if moved { save() }
    }

    /// The screenshot left the folder: its held changes go nowhere, and its deliveries and their
    /// watches go.
    func fileRemoved(_ file: ScreenshotKey) {
        for (id, hold) in holds where hold.file == file {
            holds[id] = nil
            Log.write("[comments] cancelled \(id) \(file.name): the file left the folder")
        }
        refusals = refusals.filter { $0.value.file != file.path }
        let gone = Set(deliveries.filter { $0.file == file.path }.map(\.id))
        guard !gone.isEmpty else { return }
        deliveries.removeAll { gone.contains($0.id) }
        for id in gone { forget(id) }
        save()
    }

    private func forget(_ id: String) {
        turns[id] = nil
        queues[id] = nil
        destinations[id] = nil
    }

    // MARK: What the popover and the comments command read

    /// The newest delivery of `comment` on `file`, or its wait.
    func shown(comment: UUID, on file: ScreenshotKey) -> Shown? {
        if let hold = hold(on: file, comment: comment) {
            return Shown(state: .sending, client: hold.destination.address.client, reason: nil)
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

    /// Each comment's deliveries on `file`, oldest first, as the `comments` command writes them.
    func report(on file: ScreenshotKey) -> [UUID: [[String: Any]]] {
        var report: [UUID: [[String: Any]]] = [:]
        for delivery in deliveries where delivery.file == file.path {
            for comment in delivery.comments {
                report[comment, default: []].append(["agent": delivery.client.rawValue, "session": delivery.session, "to": delivery.sessionName,
                                                     "at": Pin.Comment.written(delivery.at), "status": delivery.status.rawValue])
            }
        }
        return report
    }

    // MARK: The store

    private func load() {
        guard let store, let data = try? Data(contentsOf: store) else { return }
        guard let read = try? JSONDecoder().decode([Delivery].self, from: data) else {
            return Log.write("[comments] error the delivery records at \(store.path) did not decode")
        }
        // A line still going when the app stopped may or may not have reached its session.
        deliveries = read.map { delivery in
            var delivery = delivery
            if delivery.status == .sending { delivery.status = .uncertain }
            return delivery
        }
        // A line Codex still held is watched again, as often as its age calls for (`QueueWatch.nextLook`).
        for delivery in deliveries where delivery.status == .queued {
            watchQueue(delivery, waited: Date().timeIntervalSince(delivery.at))
        }
    }

    func save() {
        if deliveries.count > Self.kept {
            let pruned = deliveries.prefix(deliveries.count - Self.kept).map(\.id)
            deliveries.removeFirst(pruned.count)
            pruned.forEach(forget)
        }
        guard let store else { return }
        do {
            try FileManager.default.createDirectory(at: store.deletingLastPathComponent(), withIntermediateDirectories: true)
            try JSONEncoder().encode(deliveries).write(to: store, options: .atomic)
        } catch {
            Log.write("[comments] error \(CommandError.writeFailed.rawValue) \(store.path): \(error.localizedDescription)")
        }
    }
}
