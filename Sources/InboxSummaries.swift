import Foundation

/// The summaries the inbox plugin keeps for other tools, one file for each session, in
/// `~/.local/state/inbox/summaries`. The plugin documents their fields and gives a file whose
/// fields changed another `format`, which this does not read.
enum InboxSummaries {
    static let format = 1

    private struct Summary: Decodable {
        var format: Int
        var sessionId: String
        var client: String
        var goal: String?
    }

    /// The goal of each of `client`'s sessions, by session id, and what the read came to. The link is
    /// nil when the plugin is not there: it has no folder in `state`.
    static func read(of client: String, in state: URL) -> (goals: [String: String], link: LinkReport.Link?) {
        let inbox = state.appendingPathComponent("inbox"), manager = FileManager.default
        guard manager.fileExists(atPath: inbox.path) else { return ([:], nil) }
        var link = LinkReport.Link(with: "inbox", what: "session goals", state: .read)
        let folder = inbox.appendingPathComponent("summaries")
        guard manager.fileExists(atPath: folder.path) else {
            link.state = .missing
            return ([:], link)
        }
        guard let files = try? manager.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil).filter({ $0.pathExtension == "json" }) else {
            link.state = .failed
            link.why = "the summaries folder could not be read"
            return ([:], link)
        }
        let summaries = files.compactMap(summary(at:)), own = summaries.filter { $0.client == client }
        var goals: [String: String] = [:]
        for summary in own {
            guard let goal = summary.goal?.trimmingCharacters(in: .whitespacesAndNewlines), !goal.isEmpty else { continue }
            goals[summary.sessionId] = goal
        }
        link.found = goals.count
        link.of = own.count
        if summaries.count < files.count {
            link.why = "\(files.count - summaries.count) of \(files.count) summaries could not be read"
            if summaries.isEmpty { link.state = .failed }
        }
        return (goals, link)
    }

    /// The goals of the person's Claude Code sessions, reported in the app's `LinkReport`.
    static func claudeGoals() -> [String: String] {
        guard let state = stateFolder(home: AgentPlugin.appHome, environment: AgentPlugin.appEnvironment, personHome: AgentPlugin.personHome) else { return [:] }
        let (goals, link) = read(of: "claude-code", in: state)
        if let link { report(link, in: state) }
        return goals
    }

    /// Reads the goals once off the main thread, so a launch whose menus never open still reports the link.
    static func reportAtLaunch() {
        Task.detached(priority: .utility) { _ = claudeGoals() }
    }

    /// Where tools keep their state. Nil in a test launch whose folder would be the person's own.
    static func stateFolder(home: URL, environment: [String: String], personHome: URL) -> URL? {
        let moved = environment["XDG_STATE_HOME"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
        let state = moved ?? home.appendingPathComponent(".local/state")
        let isPersons = Launch.comparablePath(state) == Launch.comparablePath(personHome.appendingPathComponent(".local/state"))
        return Launch.isTest(in: environment) && isPersons ? nil : state
    }

    private static func summary(at file: URL) -> Summary? {
        guard let data = try? Data(contentsOf: file), let summary = try? JSONDecoder().decode(Summary.self, from: data),
              summary.format == format else { return nil }
        return summary
    }

    private static let lock = NSLock()
    private nonisolated(unsafe) static var reported: LinkReport.Link?

    /// Writes and logs `link` when it differs from this launch's last one: the menus read the goals at
    /// every opening.
    private static func report(_ link: LinkReport.Link, in state: URL) {
        lock.lock(); defer { lock.unlock() }
        guard link != reported else { return }
        reported = link
        Log.write("[sessions] inbox goals \(link.state.rawValue) \(link.found) of \(link.of)\(link.why.map { ": \($0)" } ?? "")")
        do {
            try LinkReport.write(link, tool: Identity.urlScheme, version: BuildInfo.current.version, at: Date(), in: state)
        } catch {
            Log.write("[sessions] link report not written: \(error.localizedDescription)")
        }
    }
}
