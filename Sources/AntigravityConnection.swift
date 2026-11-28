import Foundation

/// A conversation in the Antigravity app. Its server lists the conversations and reads each one's
/// run state (`AntigravityServer`). A send checks the conversation with `GetConversation` first,
/// since `agentapi send-message` takes an id the server does not have without an error, then runs
/// `agentapi send-message`. An idle conversation starts a turn on it, and a running one takes it
/// when its turn ends. The agent reads the line as a message from System, titled as from the user
/// through Vignette. Nothing keeps a line while the app is closed: the send fails and says so.
/// Vignette never starts, opens or stops an Antigravity conversation.
struct AntigravityConnection: AgentConnection {
    let client = AgentClient.antigravity
    let reportsTurns = true
    /// The folder that stands for `~/.gemini`. Nil in a test launch that names none.
    var gemini: URL? = AntigravityServer.geminiHome()
    var isRunning: @Sendable (Int32) -> Bool = { kill($0, 0) == 0 }
    var appIsRunning: @Sendable () -> Bool = { AntigravityServer.appIsRunning() }
    /// One call to the server. Injected so a test never reaches the person's Antigravity.
    var call: @Sendable (AntigravityServer.Hub, String, Data) -> AntigravityServer.Answer = { AntigravityServer.call($0, $1, $2) }
    var agentapi: @Sendable (URL?) -> AntigravityServer.Command? = { AntigravityServer.agentapi(gemini: $0) }
    var run: @Sendable (String, [String], TimeInterval, [String: String]) -> (status: Int32, output: String, timedOut: Bool)? = {
        Subprocess.run($0, $1, timeout: $2, environment: $3)
    }

    static let sendTimeout: TimeInterval = 15

    static let notRunning = "Antigravity isn't running. You can send again once it's open."
    static let unreachable = "Vignette can't reach Antigravity. An update to Antigravity may have changed how. The log has details."
    static let noAnswer = "Antigravity didn't answer. You can send again."
    static let notFound = "Antigravity can't find this conversation. You can send it to another one."
    static let archived = "This conversation is archived. You can unarchive it in Antigravity or send to another one."
    static let noCommand = "Sending to Antigravity needs the Antigravity app."
    static let notStarted = "Antigravity couldn't take it. The log has details."
    static let unconfirmed = "Antigravity didn't confirm it. It may still have arrived."

    /// The hub of a running server, or why there is none.
    private func hub() -> AntigravityServer.Found {
        AntigravityServer.find(in: gemini, isRunning: isRunning)
    }

    func destinations() -> [AgentDestination] { destinations(including: []) }

    /// The conversations changed last, and each in `ids` the list does not hold, read by its id. An
    /// archived conversation and one an agent started are left out. No app running means no
    /// Antigravity destinations, which is not an error.
    func destinations(including ids: [String]) -> [AgentDestination] {
        guard case .hub(let hub) = hub() else { return [] }
        guard case .ok(let data) = call(hub, "ListConversations", AntigravityServer.listBody()),
              var found = AntigravityServer.conversations(in: data) else {
            Log.write("[antigravity] list failed")
            return []
        }
        for id in ids where !found.contains(where: { $0.id == id }) {
            if case .ok(let data) = call(hub, "GetConversation", AntigravityServer.getBody(id)),
               let conversation = AntigravityServer.conversation(in: data) { found.append(conversation) }
        }
        var projects: [String: AntigravityServer.Project] = [:]
        return found.filter { !$0.archived && $0.parentID == nil }.map { conversation in
            let project = conversation.projectID.flatMap { id -> AntigravityServer.Project? in
                if let known = projects[id] { return known }
                let read = gemini.flatMap { AntigravityServer.project(id, in: $0) }
                projects[id] = read
                return read
            }
            return Self.destination(conversation, project: project)
        }
    }

    /// One conversation as a destination: named as the app names it, its title else its summary, and
    /// placed in its project's folder.
    static func destination(_ conversation: AntigravityServer.Conversation, project: AntigravityServer.Project?,
                            home: String = NSHomeDirectory()) -> AgentDestination {
        let found = SessionPlaces.resolve(folder: project?.folder, home: home)
        let named = conversation.title ?? conversation.summary
        return AgentDestination(
            id: conversation.id,
            name: named ?? "Antigravity \(conversation.id.prefix(8))",
            detail: project?.name ?? project?.folder.map { ($0 as NSString).lastPathComponent } ?? "",
            address: .antigravityConversation(conversation.id),
            lastUsed: conversation.updated,
            place: found.place,
            branch: found.branch,
            started: conversation.created,
            turn: AntigravityServer.turn(of: conversation.runState),
            hasOwnName: named != nil)
    }

    func submit(_ line: String, to destination: AgentDestination) -> SubmissionOutcome {
        guard case .antigravityConversation(let id) = destination.address else {
            return .notSubmitted(code: .noAgent, detail: "not an Antigravity destination", reason: SubmissionOutcome.internalReason)
        }
        let hub: AntigravityServer.Hub
        switch self.hub() {
        case .hub(let found): hub = found
        case .none where gemini != nil && appIsRunning():
            return .notSubmitted(code: .noAgent, detail: "Antigravity runs, but no hub file names its server", reason: Self.unreachable)
        case .none:
            return .destinationChanged(detail: "no Antigravity server is running", reason: Self.notRunning)
        case .unreadable(let why) where appIsRunning():
            return .notSubmitted(code: .noAgent, detail: why, reason: Self.unreachable)
        case .unreadable(let why):
            return .destinationChanged(detail: "no Antigravity server is running; \(why)", reason: Self.notRunning)
        }
        // The guard: the server has to have this conversation now. send-message would take any id.
        switch call(hub, "GetConversation", AntigravityServer.getBody(id)) {
        case .ok(let data):
            guard let conversation = AntigravityServer.conversation(in: data) else {
                return .notSubmitted(code: .sendFailed, detail: "GetConversation answered with no conversation", reason: Self.unreachable)
            }
            if conversation.archived { return .destinationChanged(detail: "conversation=\(id) archived", reason: Self.archived) }
        case .refused(404, let body) where AntigravityServer.isNotFound(body):
            return .destinationChanged(detail: "conversation=\(id) not found: \(body)", reason: Self.notFound)
        case .refused(let status, let body) where status >= 500:
            return .notSubmitted(code: .sendFailed, detail: "GetConversation \(status): \(body)", reason: Self.noAnswer)
        case .refused(let status, let body):
            return .notSubmitted(code: .sendFailed, detail: "GetConversation \(status): \(body)", reason: Self.unreachable)
        case .unreachable(let why):
            return .notSubmitted(code: .sendFailed, detail: "GetConversation: \(why)", reason: Self.noAnswer)
        }
        guard let command = agentapi(gemini) else {
            return .notSubmitted(code: .noAgent, detail: "no agentapi", reason: Self.noCommand)
        }
        let arguments = command.prefix + AntigravityServer.sendArguments(conversation: id, line: line)
        guard let result = run(command.binary, arguments, Self.sendTimeout, AntigravityServer.environment(of: hub)) else {
            return .notSubmitted(code: .sendFailed, detail: "agentapi did not run", reason: Self.notStarted)
        }
        if result.timedOut {
            return .uncertain(detail: "agentapi did not answer in \(Int(Self.sendTimeout)) s", reason: Self.unconfirmed)
        }
        guard result.status == 0 else {
            let detail = Subprocess.detail(result.output) ?? "exit \(result.status)"
            return .notSubmitted(code: .sendFailed, detail: "agentapi: \(detail)", reason: SubmissionOutcome.quoted("Antigravity", detail))
        }
        return .accepted(detail: "conversation=\(id)")
    }

    /// The conversation's run state, read from the server. It blocks on a call, so it never runs on
    /// the main thread. A line sent while a turn runs waits for it, so the turn read just after a
    /// send can be that earlier turn.
    func turn(of destination: AgentDestination) -> SessionTurn? {
        guard case .antigravityConversation(let id) = destination.address, case .hub(let hub) = hub(),
              case .ok(let data) = call(hub, "GetConversation", AntigravityServer.getBody(id)) else { return nil }
        return AntigravityServer.turn(of: AntigravityServer.conversation(in: data)?.runState)
    }
}
