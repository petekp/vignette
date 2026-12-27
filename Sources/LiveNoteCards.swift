import AppKit

/// Live ink notes sent to a session this launch, by request id: writing the note card, storing the
/// request, waiting on the session's turn and making the result card. `NoteCardGroups` decides how
/// the waits end; this runs it.
@MainActor
final class LiveNoteCards {
    /// A note card sent to a session: the window it was on, where its ink was, in global top-left
    /// points, and how the window looked round it until the turn's end no longer needs it.
    struct Note {
        var shot: Screenshot
        let destination: AgentDestination
        /// What its card calls the session, as the note's target showed it at Send.
        let title: String
        let window: CGWindowID?
        let ink: CGRect
        var before: Before?
        /// The person stopped the ask before its request was stored: the ask has settled what its comments and words do.
        var stoppedEarly = false
        /// The result card made when the turn ended, which an answer that comes later is drawn on.
        var resultCard: Capture?
    }

    /// A window as it was captured: its picture, its frame in global top-left points, and its pixels
    /// per point. A result card's file is its picture.
    struct Capture {
        let image: CGImage
        let frame: CGRect
        let pointScale: CGFloat
        var file: Screenshot?
    }

    private enum Input {
        case event(NoteCardGroups.Input, at: Date)
        case looked([String], seen: (changed: Set<String>, uncompared: Set<String>, capture: Capture, inFront: Bool)?, at: Date)
        case answer(ScreenshotRequests.Record, LiveAnswer, at: Date, done: ([Int]?) -> Void)
    }

    let folder: FolderWrites
    private let drawings: Drawings
    private let requests: ScreenshotRequests
    let cards: ThumbnailController
    private let connections: [AgentClient: any AgentConnection]
    /// Pins went to a session with a note, on its card's file, as the request named.
    var onPinsSent: ([Pin], ScreenshotKey, String, AgentDestination) -> Void = { _, _, _, _ in }
    let addMarks: ([AgentMark], String?, ScreenshotKey, @escaping (Result<Int, Drawings.Failure>) -> Void) -> Void
    private var notes: [String: Note] = [:]
    private var waits = NoteCardGroups()
    private var timer: Timer?
    private var readingTurns = false
    /// An effect can answer inside the input that asked for it, as a reply's card does.
    private let hold = EventHold<Input>()

    init(folder: FolderWrites, drawings: Drawings, requests: ScreenshotRequests, cards: ThumbnailController,
         connections: [AgentClient: any AgentConnection],
         addMarks: @escaping ([AgentMark], String?, ScreenshotKey, @escaping (Result<Int, Drawings.Failure>) -> Void) -> Void) {
        self.folder = folder
        self.drawings = drawings
        self.requests = requests
        self.cards = cards
        self.connections = connections
        self.addMarks = addMarks
    }

    /// The session the note card `shot` went to, while the note is kept.
    func destination(of shot: Screenshot) -> AgentDestination? {
        notes.values.first { $0.shot.key == shot.key }?.destination
    }

    func card(of request: String) -> Screenshot? { notes[request]?.shot }

    /// The notes whose session's turn is being read: `[state] liveInk.watching`.
    var watching: Int { notes.keys.filter { waits[$0]?.isWatching == true }.count }

    /// A live ink note sent to a session (`LiveInk.share`): the window without the ink lands in the
    /// watch folder with the ink and the words as its drawing, the request names that file, and its
    /// card shows the send as a send from the editor does. Pins are drawn on that file for the session,
    /// as the editor's Send draws them, so an answer to one goes on the window without them. A send refused before it is stored takes
    /// the file and its drawing back, and the ink stays on the window, saying why.
    func send(_ note: LiveInk.NoteCard, to destination: AgentDestination, titled title: String, message: String,
              done: @escaping (Result<LiveInk.SentNote, ScreenshotRequests.Refusal>) -> Void) {
        let refused = ScreenshotRequests.Refusal(reason: SubmissionOutcome.internalReason)
        let (capture, scale) = (note.capture, note.pointScale)
        folder.writeCard(named: "Live ink note", png: { LivePacket.screenshotPNG(capture, pointScale: scale) }, from: nil) { [weak self] shot in
            guard let self, let shot else { return done(.failure(refused)) }
            let pixels = PixelSize(width: note.capture.width, height: note.capture.height)
            let pointScale = min(max(note.pointScale, Drawing.pointScales.lowerBound), Drawing.pointScales.upperBound)
            let ui = Settings.shared.data.ui
            let marks = note.marks.compactMap { $0.placed(in: pixels, pointScale: pointScale, style: ui.textStyle) }
            let drawing = Drawing(key: shot.key.path, pixels: pixels, pointScale: pointScale, marks: marks, pins: note.pins,
                                  nextPin: note.nextPin)
            drawings.write(drawing, reason: "built")
            picture(of: drawing, note, at: shot.url) { [weak self] picture in
                guard let self else { return }
                guard let picture else {
                    folder.takeBack(shot)
                    return done(.failure(refused))
                }
                store(picture, of: drawing, note, on: shot, to: destination, titled: title, message: message, done: done)
            }
        }
    }

    /// Stores the request that sends `picture`, and shows its card.
    private func store(_ picture: ScreenshotRequests.Picture, of drawing: Drawing, _ note: LiveInk.NoteCard, on shot: Screenshot,
                       to destination: AgentDestination, titled title: String, message: String,
                       done: @escaping (Result<LiveInk.SentNote, ScreenshotRequests.Refusal>) -> Void) {
        let record: ScreenshotRequests.Record
        do {
            record = try requests.send(picture, source: shot.key, to: destination, message: message,
                                       instructions: Settings.shared.data.sendInstructions, grace: Settings.shared.data.ui.sendGraceSeconds,
                                       watchingTurn: true, cardTitle: title)
        } catch {
            folder.takeBack(shot)
            return done(.failure((error as? ScreenshotRequests.Refusal) ?? ScreenshotRequests.Refusal(reason: SubmissionOutcome.internalReason)))
        }
        let sent = destination.sent(as: record)
        if !picture.pins.isEmpty { onPinsSent(picture.pins, shot.key, record.id, sent) }
        notes[record.id] = Note(shot: shot, destination: sent, title: title, window: note.window, ink: note.ink, before: note.before)
        // The card comes ahead of the watcher's report, which then finds it there.
        cards.show(shot, drawing: drawing)
        folder.ready(shot)
        let grace = requests.grace(of: record.id)
        cards.showSending(shot, request: record.id, to: sent, titled: title, grace: grace)
        done(.success((record.id, sent)))
        registerWait(record.id, held: grace != nil)
    }

    /// Starts the note's wait on its session's turn, or holds it until the line is handed over: a
    /// turn that ends during the grace is not this note's.
    private func registerWait(_ request: String, held: Bool) {
        guard let note = notes[request] else { return }
        let window = NoteCardGroups.SessionWindow(session: note.destination.id, window: note.window)
        let reportsTurns = connections[note.destination.address.client]?.reportsTurns ?? false
        let canLookAgain = note.before != nil
        let input: NoteCardGroups.Input = held
            ? .held(request, window, reportsTurns: reportsTurns, canLookAgain: canLookAgain)
            : .sent(request, window, reportsTurns: reportsTurns, canLookAgain: canLookAgain)
        hold.send(.event(input, at: Date())) { self.handle($0) }
    }

    /// Files renamed inside the watch folder: a note card, and a result card an answer may still be
    /// drawn on, follow their files, as the cards do.
    func renamed(_ renames: [FolderWrites.Rename]) {
        for rename in renames {
            for (id, note) in notes {
                if note.shot.key == rename.from { notes[id]?.shot = Screenshot(key: rename.to) }
                if note.resultCard?.file?.key == rename.from { notes[id]?.resultCard?.file = Screenshot(key: rename.to) }
            }
        }
    }

    /// `ScreenshotRequests.Callbacks.released`: the note's grace ended and its line is going to the
    /// session. Answers the note card the send notice is on, or nil when the request is not a note card's.
    func released(_ request: String) -> Screenshot? {
        guard let note = notes[request] else { return nil }
        hold.send(.event(.released(request), at: Date())) { handle($0) }
        return note.shot
    }

    /// Don't send on the note card of `request`, when its ask was stopped before it was stored. Does
    /// nothing once the line has gone.
    func unsend(request: String) {
        guard notes[request] != nil else { return }
        notes[request]?.stoppedEarly = true
        requests.unsend(request: request)
    }

    func wasStoppedEarly(_ request: String) -> Bool { notes[request]?.stoppedEarly ?? false }

    /// `ScreenshotRequests.Callbacks.cancelled`: Don't send on a note card, or its card was deleted during the
    /// send's wait. The note card is Vignette's own, so its file goes with it when its comments are on their
    /// windows. When they are not, as with live ink off or words sent with no pin, the file is the only copy of the
    /// words: it goes to the Trash as a deleted card's does, where Undo finds it. Answers the note card, or nil when the request is not a note card's.
    @discardableResult
    func cancelled(_ request: String, commentsAreBack: Bool) -> Screenshot? {
        guard let note = notes.removeValue(forKey: request) else { return nil }
        Log.write("[live-ink] note card cancelled request=\(request) before it was sent")
        hold.send(.event(.cancelled(request), at: Date())) { handle($0) }
        cards.cancelled(note.shot, request: request)
        let isInFolder = !folder.isLeaving(note.shot.key) && FileManager.default.fileExists(atPath: note.shot.url.path)
        if commentsAreBack { folder.discard(note.shot) }
        else if isInFolder { cards.timeline.trash([note.shot]) }
        return note.shot
    }

    /// The client answered. Answers the note card the send notice goes on, or nil when the request is
    /// not a note card's or its client has answered already.
    func delivered(_ request: String, failed: Bool, queued: Bool) -> Screenshot? {
        guard let note = notes[request] else { return nil }
        // A wait not registered yet has a `.sent` ahead of this answer in `hold`, so it is not answered.
        let alreadyAnswered = waits[request]?.delivered ?? false
        hold.send(.event(.delivered(request, failed: failed, queued: queued), at: Date())) { handle($0) }
        return alreadyAnswered ? nil : note.shot
    }

    /// `ScreenshotRequests.Callbacks.replyCancelled`. A wait that still runs ends the note's pins itself.
    func replyCancelled(_ request: String) {
        if waits[request] == nil { cards.endSentPins(request) }
    }

    /// `ScreenshotRequests.Callbacks.presentLive`: a session's answer to a note, as its result card.
    /// Answers nil, and the reply becomes a card on the picture the session was sent, for a request
    /// that is not a note card's this launch, or whose window cannot be captured afresh.
    func answer(_ record: ScreenshotRequests.Record, _ answer: LiveAnswer, done: @escaping ([Int]?) -> Void) {
        hold.send(.answer(record, answer, at: Date(), done: done)) { handle($0) }
    }

    // MARK: Running the waits

    private func handle(_ input: Input) {
        let event: NoteCardGroups.Input, now: Date
        switch input {
        case .event(let happened, let at): (event, now) = (happened, at)
        case .looked(let ids, let seen, let at):
            let replied = Set(ids.filter { requests.hasReply(to: $0) })
            (event, now) = (.looked(ids, changed: seen?.changed ?? [], replied: replied, uncompared: seen?.uncompared ?? [],
                                    inFront: seen?.inFront ?? false), at)
        case .answer(let record, _, let at, let done):
            guard waits[record.id] != nil, notes[record.id] != nil else { return done(nil) }
            (event, now) = (.answer(record.id), at)
        }
        let registered = Set(notes.keys.filter { waits[$0] != nil })
        for action in waits.handle(event, at: now) { run(action, input) }
        // Only a note whose wait just ended goes: one sent but not yet registered has its `.sent` held.
        for id in registered where waits[id] == nil && !requests.hasReply(to: id) { cards.endSentPins(id) }
        notes = notes.filter { !registered.contains($0.key) || waits[$0.key] != nil }
        for id in notes.keys {
            guard let wait = waits[id], !wait.isWatching, !wait.isLookingAgain else { continue }
            notes[id]?.before = nil
        }
    }

    private func run(_ action: NoteCardGroups.Action, _ input: Input) {
        switch action {
        case .watchTurn:
            guard timer == nil else { return }
            timer = Timer.scheduledTimer(withTimeInterval: 0.5, repeats: true) { [weak self] _ in
                MainActor.assumeIsolated { self?.tick() }
            }
        case .note(let id, let effect):
            runNote(effect, id, input)
        case .look(let ids):
            // Always answers `looked`, even with no picture, or these notes stay in the look for good.
            let members = ids.compactMap { id in notes[id]?.before.map { (request: id, before: $0) } }
            Task { @MainActor [weak self] in
                let seen = members.isEmpty ? nil : await Self.look(again: members)
                guard let self else { return }
                hold.send(.looked(ids, seen: seen, at: Date())) { self.handle($0) }
            }
        case .makeResultCard(let ids):
            guard case .looked(_, let seen?, _) = input, let lead = notes[ids[0]] else { return }
            addResult(seen.capture.image, pointScale: seen.capture.pointScale, marks: [], answering: ids, from: lead.destination) { [weak self] shot in
                guard let self else { return }
                guard let shot else {
                    Log.write("[live-ink] result card not made notes=\(ids.count)")
                    return hold.send(.event(.cardFailed(ids), at: Date())) { self.handle($0) }
                }
                var card = seen.capture
                card.file = shot
                for id in ids { notes[id]?.resultCard = card }
            }
        }
    }

    private func runNote(_ effect: NoteCardWait.Effect, _ id: String, _ input: Input) {
        guard let note = notes[id] else { return }
        switch effect {
        case .watchTurn, .lookAgain:
            break
        case .sayQueued:
            Log.write("[live-ink] the session holds the note, and its turn has not started request=\(id)")
            cards.sentPins(id, queued: true)
        case .turnStarted:
            Log.write("[live-ink] the session's turn started request=\(id)")
            cards.sentPins(id, queued: false)
        case .turnEnded:
            Log.write("[live-ink] session's turn ended request=\(id)")
        case .stopWaiting:
            Log.write("[live-ink] stopped waiting on the session request=\(id)")
            cards.endSentPins(id)
        case .replyIsTheResult:
            Log.write("[live-ink] the session's reply is the result request=\(id)")
        case .windowInFront:
            Log.write("[live-ink] no result card: the window is in front request=\(id)")
        case .sayAwaitingPerson:
            Log.write("[live-ink] the session waits on the person request=\(id)")
            cards.sentPins(id, wait: true)
            cards.awaitingPerson(note.shot, request: id, in: note.destination, titled: note.title)
        case .clearAwaitingPerson:
            Log.write("[live-ink] the session went on request=\(id)")
            cards.sentPins(id, wait: false)
            cards.wentOn(note.shot, request: id)
        case .sayDone, .sayDoneQuietly:
            let quietly = effect == .sayDoneQuietly
            let isShown = FileManager.default.fileExists(atPath: note.shot.url.path) && (!quietly || cards.isSeen(note.shot))
            if isShown { cards.foldSentPins([id], on: note.shot) } else { cards.dropSentPins(id) }
            guard FileManager.default.fileExists(atPath: note.shot.url.path) else { return }
            Log.write("[live-ink] done with no result card request=\(id)" + (quietly ? " quiet" : ""))
            cards.finished(note.shot, request: id, in: note.destination, titled: note.title, quietly: quietly)
        case .sayCutShort(let how, let quietly):
            cards.endSentPins(id) {
                guard FileManager.default.fileExists(atPath: note.shot.url.path) else { return }
                Log.write("[live-ink] the session's turn was cut short how=\(how) request=\(id)" + (quietly ? " quiet" : ""))
                cards.cutShort(note.shot, request: id, in: note.destination, titled: note.title, how, quietly: quietly)
            }
        case .drawReplyOnFreshCapture:
            guard case .answer(let record, let answer, _, let done) = input else { return }
            drawFresh(answer, for: record, on: note, done: done)
        case .drawReplyOnResultCard:
            guard case .answer(let record, let answer, _, let done) = input else { return }
            drawOnResultCard(answer, for: record, on: note, done: done)
        case .drawReplyOnSentPicture:
            guard case .answer(_, _, _, let done) = input else { return }
            done(nil)
        }
    }

    /// Reads the session's turn on each note twice a second, until none is watched. Nothing on the
    /// screen waits on it, so clearing the ink or a new note leaves it running. The turns are read
    /// off the main thread, once per session; a tick due while the last one's reads still run is
    /// skipped.
    private func tick() {
        if !waits.isWatchingAny {
            timer?.invalidate()
            timer = nil
            return
        }
        guard !readingTurns else { return }
        let watched = notes.filter { waits[$0.key]?.isWatching == true }.map { (request: $0.key, destination: $0.value.destination) }
        guard !watched.isEmpty else { return }
        var sessions: [String: (destination: AgentDestination, connection: (any AgentConnection)?)] = [:]
        for (_, destination) in watched where sessions[destination.id] == nil {
            sessions[destination.id] = (destination, connections[destination.address.client])
        }
        readingTurns = true
        Task { @MainActor [weak self] in
            let turns = await Task.detached(priority: .utility) {
                sessions.mapValues { $0.connection?.turn(of: $0.destination) }
            }.value
            guard let self else { return }
            readingTurns = false
            let readings = watched.map { note in
                NoteCardGroups.Reading(request: note.request, turn: turns[note.destination.id] ?? nil, replied: self.requests.hasReply(to: note.request))
            }
            // `.turn` readings come only from here, so notes ended by one reading of a session's turn arrive in one input.
            hold.send(.event(.turns(readings), at: Date())) { self.handle($0) }
        }
    }
}
