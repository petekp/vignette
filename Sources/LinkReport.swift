import Foundation

/// What this app managed to read from another tool, in `~/.local/state/<URL scheme>/links.json`, so a
/// check of the person's tools can tell a link that broke from a tool that is not there. It holds
/// counts only: no goal, session name or path.
struct LinkReport: Encodable {
    struct Link: Encodable, Equatable {
        enum State: String, Encodable {
            case read, failed
            /// The other tool is there and its data is not.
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

    private struct Dated: Encodable {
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

    static func write(_ link: Link, tool: String, version: String, at date: Date, in state: URL) throws {
        let encoder = JSONEncoder()
        encoder.dateEncodingStrategy = .iso8601
        encoder.outputFormatting = [.prettyPrinted, .sortedKeys]
        let folder = state.appendingPathComponent(tool)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try encoder.encode(LinkReport(tool: tool, version: version, links: [Dated(link: link, at: date)]))
            .write(to: folder.appendingPathComponent("links.json"), options: .atomic)
    }
}
