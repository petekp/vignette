import XCTest

extension AgentConnectionTests {
    func testASessionsTurnIsReadFromTheInboxItWasListedFromAndNeverAnother() throws {
        let root = temporaryFolder()
        let folder = try inbox(root, pid: 102, session: session)
        try Data("busy\n".utf8).write(to: folder.appendingPathComponent("turn"))
        let other = try inbox(root, pid: 101, session: "0f0f0f0f-0000-4000-8000-000000000000")
        try Data("idle\n".utf8).write(to: other.appendingPathComponent("turn"))
        let connection = claude(inboxes: root)
        let listed = try XCTUnwrap(connection.destinations().first { $0.id == session })
        XCTAssertEqual(listed.inbox, 102)
        XCTAssertEqual(connection.turn(of: listed), .busy)
        let asking = folder.appendingPathComponent("asking")
        try Data().write(to: asking)
        XCTAssertEqual(connection.turn(of: listed), .awaitingPerson)
        try Data("idle\n".utf8).write(to: folder.appendingPathComponent("turn"))
        XCTAssertEqual(connection.turn(of: listed), .idle, "an asking file a turn's end left behind does not outlast the turn")
        let failed = folder.appendingPathComponent("failed")
        try Data().write(to: failed)
        XCTAssertEqual(connection.turn(of: listed), .cutShort(.failed))
        try Data("busy\n".utf8).write(to: folder.appendingPathComponent("turn"))
        try FileManager.default.removeItem(at: asking)
        XCTAssertEqual(connection.turn(of: listed), .busy, "a failed file left behind says nothing of a turn that runs")
        try FileManager.default.removeItem(at: failed)

        try inbox(root, pid: 102, session: "0f0f0f0f-0000-4000-8000-000000000000")
        XCTAssertNil(connection.turn(of: listed))
        try FileManager.default.removeItem(at: folder)
        XCTAssertNil(connection.turn(of: listed))
        XCTAssertNil(connection.turn(of: AgentDestination(id: session, name: "x", address: .claudeSession(session))))
    }
}
