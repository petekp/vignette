import Foundation
import os

/// A conversation in the Antigravity app. Its server lists the conversations and reads each one's
/// run state (`AntigravityServer`). A send checks the conversation with `GetConversation` first,
/// since `agentapi send-message` takes an id the server does not have without an error, then runs
/// `agentapi send-message`. An idle conversation starts a turn on it, and a running one takes it
/// when its turn ends. The agent reads the line as a message from System. Nothing keeps a line while
/// the app is closed: the send fails and says so. Vignette never starts, opens or stops an
/// Antigravity conversation.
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
    /// What the server last answered with, shared by every copy of this connection, for a call it
    /// does not answer in time.
    private let lastRead = LastRead()

    /// Each conversation as the server last answered it, and the ids of its last listing.
    private final class LastRead: Sendable {
        private struct Held {
            var listed: [String] = []
            var conversations: [String: AntigravityServer.Conversation] = [:]
        }
        private let held = OSAllocatedUnfairLock(initialState: Held())

        /// The last listing's conversations, then each in `ids` it does not hold that was read before.
        func conversations(including ids: [String]) -> [AntigravityServer.Conversation] {
            held.withLock { held in
                let wanted = held.listed + ids.filter { !held.listed.contains($0) }
                return wanted.compactMap { held.conversations[$0] }
            }
        }
        func conversation(_ id: String) -> AntigravityServer.Conversation? {
            held.withLock { $0.conversations[id] }
        }
        func keep(listed: [AntigravityServer.Conversation]) {
            held.withLock { held in
                held.listed = listed.map(\.id)
                for conversation in listed { held.conversations[conversation.id] = conversation }
            }
        }
        func keep(_ conversation: AntigravityServer.Conversation) {
            held.withLock { $0.conversations[conversation.id] = conversation }
        }
        func forget(_ id: String) {
            held.withLock { held in
                held.conversations[id] = nil
                held.listed.removeAll { $0 == id }
            }
        }
        func forgetAll() { held.withLock { $0 = Held() } }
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

    private func get(_ id: String, from hub: AntigravityServer.Hub) -> AntigravityServer.Answer {
        call(hub, "GetConversation", AntigravityServer.getBody(id))
    }

    func destinations() -> [AgentDestination] { destinations(including: []) }

    /// The conversations changed last, and each in `ids` the list does not hold, read by its id. An
    /// archived conversation and one an agent started are left out. No app running means no
    /// Antigravity destinations, which is not an error. A call the server does not answer, or answers
    /// with a server error, gives what it answered before.
    func destinations(including ids: [String]) -> [AgentDestination] {
        guard case .hub(let hub) = hub() else {
            lastRead.forgetAll()
            return []
        }
        let found = conversations(from: hub, including: ids)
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

    private func conversations(from hub: AntigravityServer.Hub, including ids: [String]) -> [AntigravityServer.Conversation] {
        let answer = call(hub, "ListConversations", AntigravityServer.listBody())
        guard case .ok(let data) = answer, var found = AntigravityServer.conversations(in: data) else {
            guard Self.mayAnswerLater(answer) else {
                Log.write("[antigravity] list failed: \(Self.failure(answer))")
                return []
            }
            // No reads by id here: each could wait as long again. A run state this old says nothing.
            let kept = lastRead.conversations(including: ids)
            Log.write("[antigravity] list failed: \(Self.failure(answer)); kept \(kept.count)")
            return kept.map(Self.withoutRunState)
        }
        lastRead.keep(listed: found)
        for id in ids where !found.contains(where: { $0.id == id }) {
            let answer = get(id, from: hub)
            if case .ok(let data) = answer, let conversation = AntigravityServer.conversation(in: data) {
                lastRead.keep(conversation)
                found.append(conversation)
            } else if Self.mayAnswerLater(answer) {
                if let kept = lastRead.conversation(id) { found.append(Self.withoutRunState(kept)) }
            } else {
                lastRead.forget(id)
            }
        }
        return found
    }

    private static func withoutRunState(_ conversation: AntigravityServer.Conversation) -> AntigravityServer.Conversation {
        var stale = conversation
        stale.runState = nil
        return stale
    }

    /// No answer or a server error, as against a refusal that asking again would repeat.
    private static func mayAnswerLater(_ answer: AntigravityServer.Answer) -> Bool {
        switch answer {
        case .ok: return false
        case .refused(let status, _): return status >= 500
        case .unreachable: return true
        }
    }

    private static func failure(_ answer: AntigravityServer.Answer) -> String {
        switch answer {
        case .ok: return "an answer that is no list"
        case .refused(let status, _): return "status \(status)"
        case .unreachable(let why): return why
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
            checkoutFolder: found.checkoutFolder,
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
        case let missing:
            let why = if case .unreadable(let why) = missing { why } else { "no hub file names a running server" }
            if gemini != nil && appIsRunning() {
                return .notSubmitted(code: .noAgent, detail: "Antigravity runs, but \(why)", reason: Self.unreachable)
            }
            return .destinationChanged(detail: "no Antigravity server is running; \(why)", reason: Self.notRunning)
        }
        // The guard: the server has to have this conversation now. send-message would take any id.
        switch get(id, from: hub) {
        case .ok(let data):
            guard let conversation = AntigravityServer.conversation(in: data) else {
                return .notSubmitted(code: .sendFailed, detail: "GetConversation answered with no conversation", reason: Self.unreachable)
            }
            if conversation.archived { return .destinationChanged(detail: "conversation=\(id) archived", reason: Self.archived) }
        case .refused(404, let body) where AntigravityServer.isNotFound(body):
            return .destinationChanged(detail: "conversation=\(id) not found: \(body)", reason: Self.notFound)
        case .refused(let status, let body):
            return .notSubmitted(code: .sendFailed, detail: "GetConversation \(status): \(body)",
                                 reason: status >= 500 ? Self.noAnswer : Self.unreachable)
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
              case .ok(let data) = get(id, from: hub) else { return nil }
        return AntigravityServer.turn(of: AntigravityServer.conversation(in: data)?.runState)
    }
}
