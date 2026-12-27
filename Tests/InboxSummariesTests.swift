import XCTest

final class InboxSummariesTests: XCTestCase {
    func testAGoalIsReadForItsOwnClientsSessionsInTheKnownFormat() throws {
        let state = temporaryFolder(), folder = state.appendingPathComponent("inbox/summaries")
        func summarize(_ session: String, client: String = "claude-code", format: Int = 1, goal: String) throws {
            try write(#"{"format":\#(format),"sessionId":"\#(session)","client":"\#(client)","goal":\#(goal),"asks":[]}"#, to: folder.appendingPathComponent("\(client)-\(session).json"))
        }
        func read() -> (goals: [String: String], link: LinkReport.Link?) { InboxSummaries.read(of: "claude-code", in: state) }

        XCTAssertNil(read().link)
        try write("", to: state.appendingPathComponent("inbox/ledger"))
        XCTAssertEqual(read().link?.state, .missing)
        try summarize("later", format: 2, goal: #""Later""#)
        XCTAssertEqual(read().link?.state, .failed)

        try summarize("one", goal: #"" Ship it ""#)
        try summarize("none", goal: "null")
        try summarize("blank", goal: #""""#)
        try summarize("other", client: "codex", goal: #""Other""#)
        XCTAssertEqual(read().goals, ["one": "Ship it"])
        XCTAssertEqual(read().link, LinkReport.Link(with: "inbox", what: "session goals", state: .read, found: 1, of: 3, why: "1 of 5 summaries could not be read"))
    }

    func testTheLinkReportNamesEveryFieldAndNoGoal() throws {
        let state = temporaryFolder()
        let link = LinkReport.Link(with: "inbox", what: "session goals", state: .read, found: 2, of: 3)
        try LinkReport.write([LinkReport.Dated(link: link, at: Date(timeIntervalSince1970: 0))], tool: "vignette", version: "1.9.0", in: state)
        let data = try Data(contentsOf: state.appendingPathComponent("vignette/links.json"))
        let expected: NSDictionary = ["format": 1, "tool": "vignette", "version": "1.9.0", "links": [
            ["with": "inbox", "what": "session goals", "state": "read", "found": 2, "of": 3, "why": NSNull(), "at": "1970-01-01T00:00:00Z"]]]
        XCTAssertEqual(try JSONSerialization.jsonObject(with: data) as? NSDictionary, expected)
    }

    func testATestLaunchNeverReachesThePersonsState() {
        let person = URL(fileURLWithPath: "/Users/person"), scratch = URL(fileURLWithPath: "/Users/scratch")
        let test = ["VIGNETTE_SETTINGS": "/tmp/s.json"]
        func folder(_ home: URL, _ environment: [String: String]) -> String? {
            LinkReport.stateFolder(home: home, environment: environment, personHome: person)?.path
        }
        XCTAssertNil(folder(person, test))
        XCTAssertNil(folder(scratch, test.merging(["XDG_STATE_HOME": "/Users/person/.local/state"]) { $1 }))
        XCTAssertEqual(folder(scratch, test), "/Users/scratch/.local/state")
        XCTAssertEqual(folder(person, [:]), "/Users/person/.local/state")
    }

    private func temporaryFolder() -> URL {
        let url = FileManager.default.temporaryDirectory.appendingPathComponent("summaries-\(UUID().uuidString)")
        addTeardownBlock { try? FileManager.default.removeItem(at: url) }
        return url
    }

    private func write(_ text: String, to url: URL) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        try Data(text.utf8).write(to: url)
    }
}
