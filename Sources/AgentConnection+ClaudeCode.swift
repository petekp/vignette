import Foundation

// MARK: Claude Code, through the plugin's inbox

/// Claude Code has no command that puts a message into a session that is already running. The
/// Vignette plugin gives each session an inbox instead: a folder named by the Claude Code process,
/// which the plugin's monitor reads between turns, printing each request, which reaches Claude as
/// the person's message (agent-plugin/, docs/claude-code-without-herdr-2026-09-27.md). Vignette
/// addresses the session, and checks just before writing that the inbox still holds it: `/clear`
/// and `/resume` give the same process another session. What the menu says about a session comes
/// from its own transcript. herdr's focus is read beside this list (`SessionListing`, `HerdrFocus`).
struct ClaudeCodeConnection: AgentConnection {
    let client = AgentClient.claude
    let reportsTurns = true
    /// The inboxes, one folder per Claude Code process. Injected so a test never reads the real ones.
    var inboxes = AgentPlugin.inboxRoot
    /// Claude Code's transcripts, one folder per project, for a session whose inbox names none yet.
    var transcripts = AgentPlugin.claudeRoot?.appendingPathComponent("projects")
    /// What the inbox mod knows about each session, by session id. Injected so a test never reads the
    /// person's own store.
    var modStore: @Sendable () -> [String: InboxModStore.Entry] = { InboxModStore.read() }
    var isRunning: @Sendable (Int32) -> Bool = { kill($0, 0) == 0 }
    var now: @Sendable () -> Date = { Date() }
    /// Starts a session that is not running. Injected so a test never runs herdr.
    var launch: @Sendable (SessionStart, String) -> HerdrLauncher.Started = { HerdrLauncher().start($0, session: $1) }
    /// Runs the next look for a started session's inbox after a pause, on a pool thread. Injected so
    /// a test does not wait.
    var later: @Sendable (TimeInterval, @escaping @Sendable () -> Void) -> Void = { delay, look in
        DispatchQueue.global(qos: .userInitiated).asyncAfter(deadline: .now() + delay, execute: look)
    }

    /// The starts under way, shared by every copy of this connection. Injected so a test has its own.
    var startsUnderWay = SessionStartsUnderWay()

    /// How long a started session has to come up with its inbox before the send gives up. `claude`
    /// starts, reads the session's transcript when it resumes one, and starts the plugin's monitor,
    /// which writes the inbox.
    static let startTimeout: TimeInterval = 45
    static let startPoll: TimeInterval = 0.25

    /// The monitor touches `alive` every 3 s. An inbox older than this has no monitor reading it.
    static let aliveWindow: TimeInterval = 10

    static let closed = "This session has ended. You can send it to another one."
    static let cleared = "This session was cleared. You can send it to another one."
    static let notStarted = "Vignette couldn't open a Herdr tab for Claude Code. The log has details."
    static let notUpInTime = "Claude Code didn't open in time. You can send again once it's running."

    /// From the inbox the session was listed from, or for a session Vignette started, the live one
    /// holding it: `waiting` while a request is still in it, since the monitor hands requests over
    /// only between turns; otherwise the `turn` file the plugin's hooks write, `busy` from a prompt to
    /// the end of the turn and `idle` after it. A busy turn is `awaitingPerson` while the `asking`
    /// file is there. It reads files, so it never runs on the main thread.
    func turn(of destination: AgentDestination) -> SessionTurn? {
        guard case .claudeSession(let session) = destination.address else { return nil }
        return (destination.inbox == nil ? liveInbox(holding: session) : listedInbox(of: destination)).flatMap(Self.turn(of:))
    }

    /// The inbox `destination` was listed from, while it is live and still holds that session.
    private func listedInbox(of destination: AgentDestination) -> Inbox? {
        guard case .claudeSession(let session) = destination.address, let pid = destination.inbox,
              let inbox = Self.inbox(at: inboxes.appendingPathComponent(String(pid))),
              inbox.session == session, isLive(inbox) else { return nil }
        return inbox
    }
    /// The live inbox holding `session` now, whichever process it is in.
    func liveInbox(holding session: String) -> Inbox? {
        liveInboxes().first { $0.session == session }
    }

    /// The same, from an inbox already read.
    static func turn(of inbox: Inbox) -> SessionTurn? {
        guard let turn = try? String(contentsOf: inbox.folder.appendingPathComponent("turn"), encoding: .utf8) else { return nil }
        let names = (try? FileManager.default.contentsOfDirectory(atPath: inbox.folder.path)) ?? []
        if names.contains(where: { $0.hasSuffix(".line") }) { return .waiting }
        switch turn.trimmingCharacters(in: .whitespacesAndNewlines) {
        case "busy":
            if Self.interrupted(inbox) { return .idle }
            return FileManager.default.fileExists(atPath: inbox.folder.appendingPathComponent("asking").path) ? .awaitingPerson : .busy
        case "idle": return .idle
        default: return nil
        }
    }

    /// Stop does not run when the person interrupts a turn, so `turn` still says busy; the
    /// transcript's last entry is then Claude Code's interrupt marker. inbox.sh reads it the same way.
    static func interrupted(_ inbox: Inbox) -> Bool {
        guard let path = inbox.transcript, let tail = tail(of: URL(fileURLWithPath: path), bytes: 4096),
              let last = tail.split(separator: UInt8(ascii: "\n")).last else { return false }
        return String(decoding: last, as: UTF8.self).contains("[Request interrupted by user")
    }

    /// The inboxes a request can be written to: the process is running and its monitor is. An
    /// inbox whose process has gone is removed, since the monitor may have been stopped before it
    /// could remove it itself.
    func liveInboxes() -> [Inbox] {
        Self.inboxes(in: inboxes).filter { inbox in
            guard isRunning(inbox.pid) else {
                try? FileManager.default.removeItem(at: inbox.folder)
                return false
            }
            return isLive(inbox)
        }
    }

    /// Whether a request can be written to `inbox`: its process is running, it holds a session, and
    /// its monitor touched it within `aliveWindow`.
    func isLive(_ inbox: Inbox) -> Bool {
        guard isRunning(inbox.pid), inbox.session.map({ UUID(uuidString: $0) != nil }) == true, let alive = inbox.alive else { return false }
        return now().timeIntervalSince(alive) < Self.aliveWindow
    }

    func destinations() -> [AgentDestination] { destinations(of: liveInboxes(), withMenuFields: true) }

    /// The sessions of `inboxes`. `withMenuFields` adds what only the menus show: the place and
    /// branch, the turn, and the inbox mod's goal. Without it, a record that only
    /// needs the name, the folder and when the session was last used reads no `.git` and no store.
    /// One session can run in two processes at once, as when it is resumed in a second terminal; it
    /// is listed once, from the first inbox holding it, and a send writes to that inbox.
    func destinations(of inboxes: [Inbox], withMenuFields: Bool) -> [AgentDestination] {
        let folders = transcripts.flatMap { try? FileManager.default.contentsOfDirectory(at: $0, includingPropertiesForKeys: nil) } ?? []
        let mod = withMenuFields ? modStore() : [:]
        var places: [String: SessionPlaces.Found] = [:]
        var listed: Set<String> = []
        return inboxes.compactMap { inbox -> AgentDestination? in
            guard let session = inbox.session, listed.insert(session).inserted else { return nil }
            let file = inbox.transcript.map { URL(fileURLWithPath: $0) }.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
                ?? Self.transcriptFile(session: session, folders: folders)
            let transcript = file.flatMap { Self.tail(of: $0) }.map(Self.transcript(tail:)) ?? Transcript()
            var found = SessionPlaces.Found(place: .none, branch: nil)
            if withMenuFields {
                let key = inbox.cwd ?? ""
                found = places[key] ?? SessionPlaces.resolve(folder: inbox.cwd)
                places[key] = found
            }
            return Self.destination(session: session, cwd: inbox.cwd, transcript: transcript, inbox: inbox, mod: mod[session], found: found)
        }
    }

    /// One session as a destination. The transcript names it and says when it was last used. A
    /// session with no title yet, one nobody has written to, is named by its project. The project is
    /// the folder Claude Code runs in: the transcript's `cwd` follows the session's shell, so a
    /// session that ran `cd .scratch` would read as a project called ".scratch" (observed 2026-09-24).
    /// `inbox` adds what it knows: when the session started, a time to order it by when its
    /// transcript has no message yet, and its turn. The place comes from the inbox's folder, never
    /// the transcript's `cwd`.
    static func destination(session: String, cwd: String?, transcript: Transcript, inbox: Inbox? = nil,
                            mod: InboxModStore.Entry? = nil, found: SessionPlaces.Found? = nil,
                            home: String = NSHomeDirectory()) -> AgentDestination {
        let folder = cwd ?? transcript.cwd ?? ""
        let project = (folder as NSString).lastPathComponent
        let found = found ?? SessionPlaces.resolve(folder: cwd, home: home)
        return AgentDestination(
            id: session,
            name: transcript.title ?? (project.isEmpty ? "New session" : "New session in \(project)"),
            detail: project,
            address: .claudeSession(session),
            lastUsed: transcript.lastUsed ?? inbox?.written,
            place: found.place,
            branch: found.branch,
            checkoutFolder: found.checkoutFolder,
            started: inbox?.started,
            turn: inbox.flatMap { turn(of: $0) },
            inbox: inbox?.pid,
            goal: mod?.goal,
            hasOwnName: transcript.title != nil,
            folder: cwd)
    }

    /// Writes the request into the session's inbox. A session that is not running is started first,
    /// through `submit(_:to:completion:)`, which this does not wait for.
    func submit(_ line: String, to destination: AgentDestination) -> SubmissionOutcome {
        guard case .claudeSession(let session) = destination.address else {
            return .notSubmitted(code: .noAgent, detail: "not a Claude Code destination", reason: SubmissionOutcome.internalReason)
        }
        guard destination.start == nil else {
            return .notSubmitted(code: .noAgent, detail: "\(session) is not running; it is started through submit(_:to:completion:)",
                                 reason: SubmissionOutcome.internalReason)
        }
        // The guard: the inbox has to hold this exact session now. A session in no inbox is an
        // error; it is never redirected to another one. The inbox it was listed from comes first,
        // since that is the one `turn(of:)` watches.
        guard let inbox = listedInbox(of: destination) ?? liveInbox(holding: session) else {
            let cleared = Self.inboxes(in: inboxes).contains { $0.past.contains(session) && isRunning($0.pid) }
            return .destinationChanged(detail: "Claude Code session \(session) is in no live inbox under \(inboxes.path)",
                                       reason: cleared ? Self.cleared : Self.closed)
        }
        return write(line, into: inbox, session: session)
    }

    /// A session that was not running is started, and the line goes into the inbox it came up in.
    func submit(_ line: String, to destination: AgentDestination, watchingTurn: Bool,
                completion: @escaping @Sendable (SubmissionOutcome) -> Void) {
        DispatchQueue.global(qos: .userInitiated).async {
            guard let start = destination.start, case .claudeSession(let session) = destination.address else {
                return completion(submit(line, to: destination))
            }
            startSession(start, session: session) { answer in
                switch answer {
                case .up(let inbox): completion(write(line, into: inbox, session: session))
                case .failed(let outcome): completion(outcome)
                }
            }
        }
    }
}
