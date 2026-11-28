import AppKit
import os

/// The Antigravity app's language server. It serves `product.v1.ConversationService` over Connect
/// HTTP+JSON on the loopback, which the app documents for its own agents and scripts
/// (`~/.gemini/antigravity/builtin/skills/conversations/SKILL.md`, app 2.36). Its agents get the
/// address and token in their shell. From outside the app they are only in the app's hub file,
/// `~/.gemini/antigravity/daemon/hub_<port>.json`, which Google has not documented for other apps
/// (ADR 0036). This is the one thing that reads it, and the one thing that speaks to the server.
///
/// The service lists and reads conversations but has no method that sends one a message. The
/// app's `agentapi send-message` does, and the app documents it for sidecars, so a send runs it
/// with the address and token in its environment.
enum AntigravityServer {
    static let bundleID = "com.google.antigravity"

    /// Where the server listens and the token it asks for.
    struct Hub: Equatable, Sendable {
        let pid: Int32
        let port: Int
        let token: String
        /// `ANTIGRAVITY_LS_ADDRESS`: host and port, no scheme. The server listens on IPv4's loopback.
        var address: String { "127.0.0.1:\(port)" }
    }

    /// What looking for the hub file found.
    enum Found: Equatable, Sendable {
        case hub(Hub)
        /// No hub file names a running server.
        case none
        /// A running server's hub file that Vignette cannot read, such as one whose keys an update renamed.
        case unreadable(String)
    }

    // MARK: Folders

    /// The folder that stands for `~/.gemini`: in a test launch only `VIGNETTE_ANTIGRAVITY_HOME`, since
    /// the person's own leads to their conversations; otherwise `<home>/.gemini`.
    static func geminiHome(environment: [String: String] = ProcessInfo.processInfo.environment,
                           home: URL = URL(fileURLWithPath: NSHomeDirectory())) -> URL? {
        guard Launch.isTest(in: environment) else { return home.appendingPathComponent(".gemini") }
        return environment["VIGNETTE_ANTIGRAVITY_HOME"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
    }

    static func hubFolder(in gemini: URL) -> URL { gemini.appendingPathComponent("antigravity/daemon") }
    static func projectsFolder(in gemini: URL) -> URL { gemini.appendingPathComponent("config/projects") }

    // MARK: The hub file

    /// The hub file of a running server: `hub_<port>.json`, holding `pid`, `httpPort` and
    /// `csrfToken`. A file whose process has ended is left from an earlier run and skipped. With
    /// two, the newest wins.
    static func find(in gemini: URL?, isRunning: (Int32) -> Bool) -> Found {
        guard let gemini else { return .none }
        let folder = hubFolder(in: gemini)
        let names = ((try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [])
            .filter { $0.hasPrefix("hub_") && $0.hasSuffix(".json") }
        var found: [(hub: Hub, modified: Date)] = []
        var unreadable: String?
        for name in names {
            let file = folder.appendingPathComponent(name)
            guard let data = try? Data(contentsOf: file),
                  let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else {
                unreadable = "\(name) is not JSON"
                continue
            }
            guard let pid = (object["pid"] as? NSNumber)?.int32Value, pid > 0, isRunning(pid) else { continue }
            guard let port = (object["httpPort"] as? NSNumber)?.intValue, port > 0,
                  let token = object["csrfToken"] as? String, !token.isEmpty else {
                unreadable = "\(name) has no httpPort or csrfToken; it has \(object.keys.sorted().joined(separator: ","))"
                continue
            }
            let modified = (try? FileManager.default.attributesOfItem(atPath: file.path))?[.modificationDate] as? Date
            found.append((Hub(pid: pid, port: port, token: token), modified ?? .distantPast))
        }
        if let newest = found.max(by: { $0.modified < $1.modified }) { return .hub(newest.hub) }
        return unreadable.map(Found.unreadable) ?? .none
    }

    /// Whether the Antigravity app runs. With no hub file to read, that tells a closed app from one an
    /// update moved the file in.
    static func appIsRunning() -> Bool {
        !NSRunningApplication.runningApplications(withBundleIdentifier: bundleID).isEmpty
    }

    // MARK: ConversationService

    /// One call's answer.
    enum Answer: Equatable, Sendable {
        case ok(Data)
        /// The server answered with an HTTP error. A Connect error's body is `{"code": …, "message": …}`.
        case refused(status: Int, body: String)
        /// No answer: nothing listens on the port, or it took longer than `timeout`.
        case unreachable(String)
    }

    static let timeout: TimeInterval = 5

    /// POSTs `body` to `ConversationService/<method>`. It blocks, so it never runs on the main thread.
    static func call(_ hub: Hub, _ method: String, _ body: Data) -> Answer {
        guard let url = URL(string: "http://\(hub.address)/product.v1.ConversationService/\(method)") else {
            return .unreachable("bad address \(hub.address)")
        }
        var request = URLRequest(url: url, timeoutInterval: timeout)
        request.httpMethod = "POST"
        request.httpBody = body
        request.setValue("application/json", forHTTPHeaderField: "Content-Type")
        request.setValue("1", forHTTPHeaderField: "Connect-Protocol-Version")
        request.setValue(hub.token, forHTTPHeaderField: "x-antigravity-csrf-token")
        let done = DispatchSemaphore(value: 0)
        let answer = OSAllocatedUnfairLock<Answer>(initialState: .unreachable("no answer in \(Int(timeout)) s"))
        let task = session.dataTask(with: request) { data, response, error in
            if let error {
                answer.withLock { $0 = .unreachable(error.localizedDescription) }
            } else if let status = (response as? HTTPURLResponse)?.statusCode, status != 200 {
                answer.withLock { $0 = .refused(status: status, body: String(decoding: (data ?? Data()).prefix(300), as: UTF8.self)) }
            } else {
                answer.withLock { $0 = .ok(data ?? Data()) }
            }
            done.signal()
        }
        task.resume()
        if done.wait(timeout: .now() + timeout + 1) == .timedOut { task.cancel() }
        return answer.withLock { $0 }
    }

    /// No cache, no cookies, no proxy: the server is on this Mac.
    private static let session: URLSession = {
        let configuration = URLSessionConfiguration.ephemeral
        configuration.connectionProxyDictionary = [:]
        configuration.requestCachePolicy = .reloadIgnoringLocalCacheData
        return URLSession(configuration: configuration)
    }()

    /// Whether a refusal is Connect's `not_found` error, the server's answer for an id it does not
    /// have. Any other 404 is a route the server does not serve.
    static func isNotFound(_ body: String) -> Bool {
        body.range(of: #""code"\s*:\s*"not_found""#, options: .regularExpression) != nil
    }

    /// How many conversations a listing asks for. The server's own default.
    static let listLimit = 20

    static func listBody() -> Data { json(["pageSize": listLimit]) }
    static func getBody(_ id: String) -> Data { json(["conversationId": id]) }

    private static func json(_ object: [String: Any]) -> Data {
        (try? JSONSerialization.data(withJSONObject: object)) ?? Data("{}".utf8)
    }

    /// A conversation as `ListConversations` and `GetConversation` give it.
    struct Conversation: Equatable, Sendable {
        let id: String
        /// `annotations.title`, the name the person gave it.
        var title: String?
        /// `state.summary`, the name the agent gave it, which the app shows when it has no title.
        var summary: String?
        var projectID: String?
        var parentID: String?
        var archived = false
        var runState: String?
        var updated: Date?
        var created: Date?
    }

    /// The conversations of a `ListConversations` answer; nil when it is not one.
    static func conversations(in data: Data) -> [Conversation]? {
        guard let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        return ((object["conversations"] as? [[String: Any]]) ?? []).compactMap(conversation)
    }

    /// The conversation of a `GetConversation` answer; nil when it is not one.
    static func conversation(in data: Data) -> Conversation? {
        (try? JSONSerialization.jsonObject(with: data) as? [String: Any]).flatMap(conversation)
    }

    static func conversation(_ object: [String: Any]) -> Conversation? {
        guard let id = object["id"] as? String, !id.isEmpty else { return nil }
        let metadata = object["metadata"] as? [String: Any] ?? [:]
        let annotations = object["annotations"] as? [String: Any] ?? [:]
        let state = object["state"] as? [String: Any] ?? [:]
        func text(_ value: Any?) -> String? {
            (value as? String).map { $0.trimmingCharacters(in: .whitespacesAndNewlines) }.flatMap { $0.isEmpty ? nil : $0 }
        }
        return Conversation(id: id, title: text(annotations["title"]), summary: text(state["summary"]),
                            projectID: text(metadata["projectId"]), parentID: text(metadata["parentConversationId"]),
                            archived: annotations["archived"] as? Bool ?? false, runState: text(state["runState"]),
                            updated: text(state["updateTime"]).flatMap(date), created: text(metadata["createTime"]).flatMap(date))
    }

    /// An RFC 3339 time. A protobuf timestamp can carry up to nine digits of a second, more than the
    /// formatter reads, so they are dropped.
    static func date(_ text: String) -> Date? {
        let whole = text.replacingOccurrences(of: #"\.\d+"#, with: "", options: .regularExpression)
        return try? Date.ISO8601FormatStyle().parse(whole)
    }

    /// Where a conversation is in its turns.
    static func turn(of runState: String?) -> SessionTurn? {
        switch runState {
        case "RUN_STATE_RUNNING", "RUN_STATE_CANCELLING": .busy
        case "RUN_STATE_IDLE": .idle
        default: nil
        }
    }

    // MARK: Projects

    /// An Antigravity project: its name, and the first folder it holds.
    struct Project: Equatable, Sendable {
        var name: String?
        var folder: String?
    }

    /// The project file the app keeps, `~/.gemini/config/projects/<id>.json`. Nil for an id that is
    /// not a plain file name and for a file that is missing or does not parse.
    static func project(_ id: String, in gemini: URL) -> Project? {
        guard !id.isEmpty, !id.hasPrefix("."), !id.contains("/") else { return nil }
        let file = projectsFolder(in: gemini).appendingPathComponent("\(id).json")
        guard let data = try? Data(contentsOf: file),
              let object = try? JSONSerialization.jsonObject(with: data) as? [String: Any] else { return nil }
        let resources = (object["projectResources"] as? [String: Any])?["resources"] as? [[String: Any]] ?? []
        let folder = resources.lazy.flatMap { $0.values.compactMap { ($0 as? [String: Any])?["folderUri"] as? String } }
            .compactMap { URL(string: $0) }.first { $0.isFileURL }?.path
        return Project(name: (object["name"] as? String).flatMap { $0.isEmpty ? nil : $0 }, folder: folder)
    }

    // MARK: agentapi

    /// What a sent line is titled. The agent reads it as a message from System, so the title says
    /// whose it is.
    static let messageTitle = "From the user, through Vignette"

    /// The command that runs `agentapi`: the wrapper the app keeps in `~/.gemini/antigravity/bin`, else
    /// the app's language server, which the wrapper runs. In a test launch, only `VIGNETTE_AGENTAPI`.
    struct Command: Equatable, Sendable {
        let binary: String
        var prefix: [String] = []
    }

    static func agentapi(gemini: URL?, environment: [String: String] = ProcessInfo.processInfo.environment,
                         exists: (String) -> Bool = { FileManager.default.isExecutableFile(atPath: $0) }) -> Command? {
        if Launch.isTest(in: environment) {
            return environment["VIGNETTE_AGENTAPI"].flatMap { exists($0) ? Command(binary: $0) : nil }
        }
        if let wrapper = gemini?.appendingPathComponent("antigravity/bin/agentapi").path, exists(wrapper) {
            return Command(binary: wrapper)
        }
        let server = NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundleID)?
            .appendingPathComponent("Contents/Resources/bin/language_server").path
        return server.flatMap { exists($0) ? Command(binary: $0, prefix: ["agentapi"]) : nil }
    }

    /// The argv after the command, built as a list: a line with quotes or spaces is one element.
    static func sendArguments(conversation: String, line: String) -> [String] {
        ["send-message", "--title=\(messageTitle)", conversation, line]
    }

    /// What `agentapi` reads to find the server.
    static func environment(of hub: Hub) -> [String: String] {
        ["ANTIGRAVITY_LS_ADDRESS": hub.address, "ANTIGRAVITY_CSRF_TOKEN": hub.token]
    }
}
