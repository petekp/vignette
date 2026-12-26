import Foundation
import os

/// What this app managed to read from other tools, in `~/.local/state/<URL scheme>/links.json`, so a
/// check of the person's tools can tell a link that broke from a tool that is not there. It holds
/// counts only: no goal, session name or path.
struct LinkReport: Encodable {
    struct Link: Encodable, Equatable {
        enum State: String, Encodable {
            case read, failed
            /// The other tool is installed and its data is not there, as while Herdr's window is closed.
            case missing
        }

        var with: String
        var what: String
        var state: State
        /// The entries that held the thing, of the entries this app can use.
        var found = 0
        var of = 0
        var why: String?
    }

    struct Dated: Encodable {
        var link: Link
        var at: Date
        private enum Key: CodingKey { case with, what, state, found, of, why, at }

        func encode(to encoder: Encoder) throws {
            var fields = encoder.container(keyedBy: Key.self)
            try fields.encode(link.with, forKey: .with)
            try fields.encode(link.what, forKey: .what)
            try fields.encode(link.state, forKey: .state)
            try fields.encode(link.found, forKey: .found)
            try fields.encode(link.of, forKey: .of)
            try fields.encode(link.why, forKey: .why)
            try fields.encode(at, forKey: .at)
        }
    }

    private var format = 1
    private var tool: String
    private var version: String
    private var links: [Dated]

    static func write(_ links: [Dated], tool: String, version: String, in state: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let folder = state.appendingPathComponent(tool)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try encoder.encode(LinkReport(tool: tool, version: version, links: links))
            .write(to: folder.appendingPathComponent("links.json"), options: .atomic)
    }

    private static let noted = OSAllocatedUnfairLock<[Dated]>(initialState: [])

    /// Writes and logs `link` when it differs from this launch's last one for the same tool: the menus
    /// read the other tools at every opening.
    static func note(_ link: Link) {
        guard let state = appStateFolder() else { return }
        noted.withLock { links in
            let index = links.firstIndex { $0.link.with == link.with }
            if let index, links[index].link == link { return }
            let dated = Dated(link: link, at: Date())
            if let index { links[index] = dated } else { links.append(dated) }
            Log.write("[links] \(link.with) \(link.what) \(link.state.rawValue) \(link.found) of \(link.of)\(link.why.map { ": \($0)" } ?? "")")
            do {
                try write(links, tool: Identity.urlScheme, version: BuildInfo.current.version, in: state)
            } catch {
                Log.write("[links] report not written: \(error.localizedDescription)")
            }
        }
    }

    /// Reads each tool once off the main thread, so a launch whose menus never open still reports.
    static func readAtLaunch() {
        Task.detached(priority: .utility) {
            _ = InboxSummaries.claudeGoals()
            _ = HerdrFocus.read()
        }
    }

    static func appStateFolder() -> URL? {
        stateFolder(home: AgentPlugin.appHome, environment: AgentPlugin.appEnvironment, personHome: AgentPlugin.personHome)
    }

    /// Where tools keep their state. Nil in a test launch whose folder would be the person's own.
    static func stateFolder(home: URL, environment: [String: String], personHome: URL) -> URL? {
        let moved = environment["XDG_STATE_HOME"].flatMap { $0.isEmpty ? nil : URL(fileURLWithPath: $0) }
        let state = moved ?? home.appendingPathComponent(".local/state")
        let isPersons = Launch.comparablePath(state) == Launch.comparablePath(personHome.appendingPathComponent(".local/state"))
        return Launch.isTest(in: environment) && isPersons ? nil : state
    }
}
