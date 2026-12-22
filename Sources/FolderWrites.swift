import Foundation

/// What Vignette itself puts into the screenshots folder and takes out of it: an agent's push
/// (`add`), a stitch, a published reply, and the trash. It holds back removals the watcher reports
/// from a listing older than the app's last write, and tells the cards, the drawings and the
/// requests when a file has left.
@MainActor
final class FolderWrites {
    typealias Rename = (from: ScreenshotKey, to: ScreenshotKey)

    /// What `add` still owes a file it put in the watch folder, by its key. The watcher reports
    /// the file like a capture; this is what makes that report skip the capture toggles.
    struct PendingAdd {
        var annotate = false
        /// The push's marks are still joining the screenshot's drawing. The presentation waits for
        /// it, so the annotator opens with them.
        var addingMarks = false
        /// The file, once there is something to present: the watcher's report, or the file itself
        /// when it was already in the folder and no report is coming.
        var waiting: Screenshot?
    }

    /// A file `trash` moved to the Trash: where it was, and where the Trash put it.
    struct Trashed: Sendable {
        let shot: Screenshot
        let inTrash: URL
    }

    /// A file that did not move, and why.
    struct NotMoved: Error {
        let shot: Screenshot
        let why: String
    }

    var callbacks = Callbacks()
    var pendingAdds: [ScreenshotKey: PendingAdd] = [:]
    /// Files `putBack` returned to the folder whose watcher report is still to come. Their cards are
    /// already back in place, so the report is neither a capture nor a new card.
    var pendingPutBacks: Set<ScreenshotKey> = []
    /// When the app last put a file in the folder. A listing observed before it may not hold that
    /// file yet, so the removals it reports wait for a newer one.
    var writtenAt: TimeInterval = 0
    var deferredRemovals: Set<ScreenshotKey> = []
    var deferredRenames: [Rename] = []
    /// The files `trash` and `putBack` are moving. A file asked for twice is in its list twice.
    var leaving: [ScreenshotKey] = []
    var returning: [ScreenshotKey] = []
    let moves: Moves
    /// Moves a file to the Trash and answers where it went; a test passes its own, so it never
    /// reaches the person's Trash.
    let trashItem: @Sendable (URL) throws -> URL
    let now: () -> TimeInterval

    init(trash: @escaping @Sendable (URL) throws -> URL = FolderWrites.moveToTrash, moves: Moves = Moves(),
         now: @escaping () -> TimeInterval = { ProcessInfo.processInfo.systemUptime }) {
        self.trashItem = trash
        self.moves = moves
        self.now = now
    }

    // MARK: Writes

    /// `add?file=<path>[&annotate][&agent=<name>][&session=<id>][&marks=<json>][&title=…][&description=…]`: a copy of an image
    /// from anywhere lands in the watch folder, where the watcher reports it like a capture;
    /// `pendingAdds` makes that report skip the capture toggles. `agent=` is recorded on the copy,
    /// which is what puts the badge on its card, and `session=` beside it, which is where Reply goes, and `title=` and `description=` beside them. `marks=` joins the screenshot's drawing before the card appears, so the
    /// user opens the agent's drawing and edits it like their own.
    func add(_ request: CommandRequest) {
        // A push that asks a question has a binary waiting for its answer (`PushCommand`).
        func refuse(_ code: CommandError, _ detail: String) {
            if let id = request.decision { PushCommand.answer(id, .init(accepted: false, error: detail)) }
            Commands.error("add", code, detail)
        }
        let watchFolder = callbacks.folder()
        guard let source = request.files.first else { refuse(.missingFile, "no file given"); return }
        guard FileManager.default.fileExists(atPath: source.path) else { refuse(.missingFile, source.path); return }
        guard Commands.isReadableImage(source) else { refuse(.unreadableImage, source.path); return }
        var marks: [AgentMark] = []
        if let value = request.marks {
            // Checked before anything is copied: a push with bad marks is one error line and no file.
            do { marks = try AgentMark.parse(value) } catch { refuse(.invalidMarks, "\(error)"); return }
        }
        var pins: [AgentPin] = []
        if let value = request.pins {
            do { pins = try AgentPin.parse(value) } catch { refuse(.invalidPins, "\(error)"); return }
        }
        var decision: Decision?
        if let id = request.decision {
            switch PushCommand.pushedDecision(id, marks: marks.count) {
            case .success(let read): decision = read
            case .failure(let problem): refuse(.invalidDecision, "\(problem)"); return
            }
        }
        let inFolder = Commands.policyError(for: source, watchFolder: watchFolder, debug: false) == nil
        guard !inFolder || Agent.of(source) != nil else {
            refuse(.unsupportedType, "\(source.lastPathComponent) is the user's own screenshot; vignette://show points them at it"); return
        }
        guard !inFolder || ScreenshotKey(resolving: source, in: watchFolder).map(isLeaving) != true else {
            refuse(.missingFile, "\(source.path): it is on its way to the Trash"); return
        }
        // An answer needs a pin to answer, which only a file already in the folder can hold.
        let current = inFolder ? ScreenshotKey(resolving: source, in: watchFolder).flatMap(callbacks.currentDrawing) : nil
        if let problem = AgentPin.problem(pins, on: current, name: source.lastPathComponent) {
            refuse(.invalidPins, problem); return
        }
        var destination = source
        if !inFolder {
            guard ScreenshotWatcher.isCandidate(source.lastPathComponent) else {
                refuse(.unsupportedType, "\(source.lastPathComponent): needs a png, jpg, jpeg, or heic name without \(Config.annotatedSuffix)"); return
            }
            // `Agent reply <uuid>.png` is the one name Vignette writes itself. A copy landing on it
            // would have no reply record, and `isVisible` fails closed, so it would never be shown.
            guard ReplyProtocol.replyID(fromFileName: source.lastPathComponent) == nil else {
                refuse(.unsupportedType, "\(source.lastPathComponent): that name belongs to an agent reply"); return
            }
            destination = Commands.destination(for: source, in: watchFolder, exists: isTaken)
        }
        let name = destination.lastPathComponent
        // A file already in the folder may be in a subfolder of it, which its name alone would drop.
        let key = ScreenshotKey(resolving: destination, in: watchFolder) ?? ScreenshotKey(folder: watchFolder, name: name)
        // Already in the folder means no watcher report is coming, so the file itself waits here.
        pendingAdds[key] = PendingAdd(annotate: request.annotate, addingMarks: !marks.isEmpty || !pins.isEmpty,
                                       waiting: inFolder ? Screenshot(key: key) : nil)
        if !inFolder {
            do {
                try FileManager.default.copyItem(at: source, to: destination)
            } catch {
                pendingAdds[key] = nil
                refuse(.writeFailed, "\(destination.path): \(error.localizedDescription)"); return
            }
        }
        writtenAt = now()
        let origin = Agent.pushOrigin(agent: request.agent, session: request.session)
        let title = recordAgent(of: request, origin: origin, on: key, at: destination)
        if let decision {
            Agent.record(decision: DecisionCard(decision: decision, areas: DecisionCard.areas(of: marks), asked: Date()), on: destination)
        }
        // The agent saw the drawing only when the file had none before this push.
        let agentsDrawing = origin != nil && (callbacks.storedDrawing(key)?.isEmpty ?? true)
        guard !marks.isEmpty || !pins.isEmpty else {
            recordSentDrawing(of: key, at: destination, agentsDrawing)
            presentAdd(key)
            accept(request)
            Commands.ok("add", "\(name)\(inFolder ? " already in the watch folder" : "")\(detail(request, origin, titled: title.value != nil))")
            return
        }
        let from = request.agent == nil ? nil : Agent.cleanSender(request.from).name
        let additions = AgentAdditions(marks: marks, pins: pins, agent: request.agent, session: origin, sessionName: from, at: Date())
        callbacks.joinMarks(additions, key) { [weak self] result in
            guard let self else { return }
            switch result {
            case .success(let joined):
                if from == nil, let origin { nameJoinedComments(of: origin, on: key, at: destination) }
                recordSentDrawing(of: key, at: destination, agentsDrawing)
                accept(request)
                Commands.ok("add", "\(name)\(detail(request, origin, titled: title.value != nil)) marks=\(joined.marks)\(pins.isEmpty ? "" : " pins=\(joined.pins)")")
            case .failure(let failure):
                Agent.forgetSentDrawing(on: destination)
                if decision != nil { Agent.record(decision: nil, on: destination) }
                refuse(failure.code, "\(name): the image is in the folder, its marks are not: \(failure)")
            }
            pendingAdds[key]?.addingMarks = false
            presentAdd(key)
        }
    }

    /// Tells a push's waiting binary its decision is on the card.
    private func accept(_ request: CommandRequest) {
        if let id = request.decision { PushCommand.answer(id, .init(accepted: true)) }
    }

    /// Records the drawing a push that names its session sent, so Reply can tell the person changed
    /// nothing. Not for a file already drawn on, whose marks, the agent's included, the person may
    /// have moved since.
    private func recordSentDrawing(of key: ScreenshotKey, at url: URL, _ agentsDrawing: Bool) {
        if agentsDrawing { Agent.record(sentDrawing: callbacks.storedDrawing(key), on: url) } else { Agent.forgetSentDrawing(on: url) }
    }

    /// The watcher reported `key`. True when it is a file `add` is waiting for or one `putBack`
    /// returned, so it is not a capture.
    func arrived(_ key: ScreenshotKey) -> Bool {
        if pendingPutBacks.remove(key) != nil { return true }
        guard pendingAdds[key] != nil else { return false }
        pendingAdds[key]?.waiting = Screenshot(key: key)
        presentAdd(key)   // waits when the push's marks are still joining its drawing
        return true
    }

    /// Writes a stitch without reserving its name, so the watcher reports it as a capture, which is
    /// how annotateOnCapture opens it. It records no write time. A name already taken gets a counter,
    /// as an `add` does, and answers the file it wrote.
    func writeStitch(_ png: Data, in folder: URL, as name: String) throws -> ScreenshotKey {
        let named = Commands.destination(for: URL(fileURLWithPath: name), in: folder, exists: isTaken)
        try png.write(to: named, options: .withoutOverwriting)
        return ScreenshotKey(folder: folder, name: named.lastPathComponent)
    }

    /// A reply ScreenshotRequests has written and published: its card comes up.
    func published(_ reply: Screenshot) {
        writtenAt = now()
        callbacks.showCard(reply)
    }

    /// Shows the added file once nothing is owed on it: the watcher has reported it and its marks,
    /// if any, are in its stored drawing.
    func presentAdd(_ key: ScreenshotKey) {
        guard let pending = pendingAdds[key], !pending.addingMarks, let shot = pending.waiting else { return }
        pendingAdds[key] = nil
        callbacks.present(shot, pending.annotate)
    }

    /// What an `[add] ok` line says about the request beyond the file name.
    private func detail(_ request: CommandRequest, _ origin: AgentAddress?, titled: Bool) -> String {
        (request.annotate ? " annotate" : "") + (request.agent.map { " agent=\($0)" } ?? "") + (titled ? " title" : "")
            + (request.from != nil && request.agent != nil ? " from" : "") + (origin.map { " session=\($0.id)" } ?? "")
    }
}
