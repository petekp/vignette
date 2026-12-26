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

    /// The goal of each of `client`'s sessions, by session id. Empty when the plugin keeps no summaries.
    static func goals(of client: String, in folder: URL?) -> [String: String] {
        guard let folder, let files = try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: nil) else { return [:] }
        var goals: [String: String] = [:]
        var unread: [String] = []
        for file in files where file.pathExtension == "json" {
            guard let summary = summary(at: file) else {
                unread.append(file.lastPathComponent)
                continue
            }
            guard summary.client == client, let goal = summary.goal?.trimmingCharacters(in: .whitespacesAndNewlines), !goal.isEmpty else { continue }
            goals[summary.sessionId] = goal
        }
        if let first = unread.first { complain("\(unread.count) of \(files.count) not read, such as \(first)") }
        return goals
    }

    static func claudeGoals() -> [String: String] {
        goals(of: "claude-code", in: folder(home: AgentPlugin.appHome, environment: AgentPlugin.appEnvironment, personHome: AgentPlugin.personHome))
    }

    /// Nil in a test launch whose folder would be the person's own.
    static func folder(home: URL, environment: [String: String], personHome: URL) -> URL? {
        let moved = environment["XDG_STATE_HOME"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
        let state = moved ?? home.appendingPathComponent(".local/state")
        let isPersons = Launch.comparablePath(state) == Launch.comparablePath(personHome.appendingPathComponent(".local/state"))
        guard !(Launch.isTest(in: environment) && isPersons) else { return nil }
        return state.appendingPathComponent("inbox/summaries")
    }

    private static func summary(at file: URL) -> Summary? {
        guard let data = try? Data(contentsOf: file), let summary = try? JSONDecoder().decode(Summary.self, from: data),
              summary.format == format else { return nil }
        return summary
    }

    private static let lock = NSLock()
    private nonisolated(unsafe) static var complained = false

    /// Logs the first failure only: the menus list the sessions at every opening.
    private static func complain(_ why: String) {
        lock.lock(); defer { lock.unlock() }
        guard !complained else { return }
        complained = true
        Log.write("[sessions] inbox summaries: \(why)")
    }
}
