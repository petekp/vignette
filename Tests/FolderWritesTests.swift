import AppKit
import XCTest

@MainActor
final class FolderWritesTests: XCTestCase {
    enum Event: Equatable {
        case present(URL, Bool)
        case showCard(URL)
        case removeCards([URL], peels: Bool = false)
        case removeDrawings([ScreenshotKey], TimeInterval)
        case fileRemoved(URL)
        case renameCards([ScreenshotKey], [ScreenshotKey])
        case renameDrawings([ScreenshotKey], [ScreenshotKey])
        case sweepDrawings(TimeInterval)
        case reconcileRequests(TimeInterval)
        case rescan(String)
    }

    var base: URL!
    var folder: URL!
    var sources: URL!
    var writes: FolderWrites!
    var events: [Event] = []
    var agentsAtPresent: [String?] = []
    var clock: TimeInterval = 10
    var holdsJoin = false
    var heldJoin: ((Result<Drawings.Joined, Drawings.Failure>) -> Void)?
    var joinResult: Result<Drawings.Joined, Drawings.Failure> = .success(Drawings.Joined(marks: 1))
    var joinedKeys: [ScreenshotKey] = []
    nonisolated(unsafe) var trashFailsFor: String?
    var holdsMoves = false
    var held: [() -> Void] = []

    let marks = #"[{"type":"ellipse","x":0.1,"y":0.1,"w":0.2,"h":0.2}]"#

    override func setUp() async throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("vignette-folder-writes-\(UUID().uuidString)")
        folder = base.appendingPathComponent("folder")
        sources = base.appendingPathComponent("sources")
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: sources, withIntermediateDirectories: true)
        writes = FolderWrites(
            trash: { [unowned self] url in
                if url.lastPathComponent == trashFailsFor { throw CocoaError(.fileWriteNoPermission) }
                try FileManager.default.removeItem(at: url)
                return url
            },
            moves: FolderWrites.Moves(run: { [unowned self] move in if holdsMoves { held.append(move) } else { move() } }),
            now: { [unowned self] in clock })
        writes.callbacks = FolderWrites.Callbacks(
            folder: { [unowned self] in self.folder },
            present: { [unowned self] shot, annotate in
                self.agentsAtPresent.append(Agent.of(shot.url))
                self.events.append(.present(shot.url, annotate))
            },
            showCard: { [unowned self] shot in self.events.append(.showCard(shot.url)) },
            joinMarks: { [unowned self] _, key, done in
                self.joinedKeys.append(key)
                if self.holdsJoin { self.heldJoin = done } else { done(self.joinResult) }
            },
            removeCards: { [unowned self] shots, peels in self.events.append(.removeCards(shots.map(\.url), peels: peels)) },
            removeDrawings: { [unowned self] keys, observedAt in self.events.append(.removeDrawings(keys, observedAt)) },
            filesRemoved: { [unowned self] shots in self.events += shots.map { .fileRemoved($0.url) } },
            renameCards: { [unowned self] renames in self.events.append(.renameCards(renames.map(\.from), renames.map(\.to))) },
            renameDrawings: { [unowned self] renames in self.events.append(.renameDrawings(renames.map(\.from), renames.map(\.to))) },
            sweepDrawings: { [unowned self] inventory in self.events.append(.sweepDrawings(inventory.observedAt)) },
            reconcileRequests: { [unowned self] inventory in self.events.append(.reconcileRequests(inventory.observedAt)) },
            rescan: { [unowned self] reason in self.events.append(.rescan(reason)) })
    }

    override func tearDown() async throws {
        try? FileManager.default.setAttributes([.posixPermissions: 0o755], ofItemAtPath: folder.path)
        try? FileManager.default.removeItem(at: base)
    }

    // MARK: Helpers

    func png(_ side: Int = 4) -> Data {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: side, pixelsHigh: side, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        return rep.representation(using: .png, properties: [:])!
    }

    func source(_ name: String = "src.png", in directory: URL? = nil) throws -> URL {
        let url = (directory ?? sources).appendingPathComponent(name)
        try png().write(to: url)
        return url
    }

    func request(file: URL, annotate: Bool = false, agent: String? = nil, session: String? = nil,
                         marks: String? = nil, title: String? = nil, description: String? = nil) -> CommandRequest {
        CommandRequest(name: "add", files: [file], tag: nil, annotate: annotate, agent: agent, session: session,
                       marks: marks, title: title, description: description, root: nil, clear: nil)
    }

    func listing() throws -> Set<String> {
        Set(try FileManager.default.contentsOfDirectory(atPath: folder.path))
    }

    func inventory(observedAt: TimeInterval) throws -> ScreenshotWatcher.Inventory {
        ScreenshotWatcher.Inventory(folder: folder, names: try listing(), dates: [:], observedAt: observedAt)
    }

    func settled(_ observedAt: TimeInterval) -> [Event] {
        [.sweepDrawings(observedAt), .reconcileRequests(observedAt)]
    }

    func leaves(_ url: URL, _ observedAt: TimeInterval) -> [Event] {
        [.removeCards([url]), .removeDrawings([url.screenshotKey], observedAt), .fileRemoved(url)]
    }

    // MARK: Adds

    func testAReportBeforeTheMarksJoinPresentsOnceAfterThem() throws {
        holdsJoin = true
        writes.add(request(file: try source(), annotate: true, marks: marks))
        let destination = folder.appendingPathComponent("src.png")
        XCTAssertTrue(writes.arrived(destination.screenshotKey))
        XCTAssertEqual(events, [])
        heldJoin?(.success(Drawings.Joined(marks: 1)))
        XCTAssertEqual(events, [.present(destination, true)])
        XCTAssertFalse(writes.arrived(destination.screenshotKey))
        XCTAssertEqual(events, [.present(destination, true)])
    }

    func testMarksJoiningBeforeTheReportWaitForIt() throws {
        writes.add(request(file: try source(), marks: marks))
        let destination = folder.appendingPathComponent("src.png")
        XCTAssertEqual(events, [])
        XCTAssertTrue(writes.arrived(destination.screenshotKey))
        XCTAssertEqual(events, [.present(destination, false)])
    }

    func testAnAddAlreadyInTheFolderPresentsWithoutAReport() throws {
        let file = try source("inside.png", in: folder)
        Agent.record(agent: "claude", origin: nil, on: file)
        let before = try listing()
        writes.add(request(file: file, agent: "claude"))
        XCTAssertEqual(events, [.present(file, false)])
        XCTAssertEqual(agentsAtPresent, ["claude"])
        XCTAssertEqual(try listing(), before)
        XCTAssertFalse(writes.arrived(file.screenshotKey))
    }

    func testAnAddRefusesTheUsersOwnScreenshotInTheFolder() throws {
        let file = try source("capture.png", in: folder)
        writes.add(request(file: file, agent: "claude", marks: marks))
        XCTAssertEqual(events, [])
        XCTAssertEqual(joinedKeys, [])
        XCTAssertNil(Agent.of(file))
    }

    func testMarksOnAFileInASubfolderJoinThatFilesDrawing() throws {
        let sub = folder.appendingPathComponent("sub")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        let file = try source("inside.png", in: sub)
        Agent.record(agent: "codex", origin: nil, on: file)
        writes.add(request(file: file, marks: marks))
        XCTAssertEqual(joinedKeys, [file.screenshotKey])
        XCTAssertEqual(events, [.present(file, false)])
    }

    func testARenameToANameEveryListingHidesLeavesAsARemoval() throws {
        writes.callbacks.isVisible = { $0.lastPathComponent != "hidden.png" }
        let from = folder.appendingPathComponent("a.png"), to = folder.appendingPathComponent("hidden.png")
        writes.renamed([(from: from.screenshotKey, to: to.screenshotKey)], in: try inventory(observedAt: 20))
        XCTAssertEqual(events, [.removeCards([from]), .removeDrawings([from.screenshotKey], 20), .fileRemoved(from)])
    }

    func testACaptureNamedLikeAPushInASubfolderIsStillACapture() throws {
        let sub = folder.appendingPathComponent("sub")
        try FileManager.default.createDirectory(at: sub, withIntermediateDirectories: true)
        holdsJoin = true
        writes.add(request(file: try source("inside.png", in: sub), marks: marks))
        XCTAssertFalse(writes.arrived(folder.appendingPathComponent("inside.png").screenshotKey))
    }

    func testAnAddHoldsBackRemovalsFromAnOlderListing() throws {
        writes.add(request(file: try source()))
        XCTAssertTrue(writes.arrived(folder.appendingPathComponent("src.png").screenshotKey))
        events = []
        writes.removed([folder.appendingPathComponent("gone.png")].map(\.screenshotKey), in: try inventory(observedAt: 5))
        XCTAssertEqual(events, [])
        writes.listed(try inventory(observedAt: 5))
        XCTAssertEqual(events, [.rescan("after an app write")])
    }

    // MARK: Live ink cards

    func card(from destination: AgentDestination? = nil, fails: Bool = false) async -> Screenshot? {
        let data: Data? = fails ? nil : png()
        let answered = expectation(description: "written")
        var written: Screenshot?
        writes.writeCard(named: "Live ink result", png: { data }, from: destination) {
            written = $0
            answered.fulfill()
        }
        await fulfillment(of: [answered], timeout: 5)
        return written
    }

    func testALiveCardWaitsForItsReportAndItsMarks() async throws {
        let thread = UUID().uuidString.lowercased()
        let written = await card(from: AgentDestination(id: thread, name: "Codex", address: .codexThread(uuid: thread)))
        let shot = try XCTUnwrap(written)
        XCTAssertTrue(FileManager.default.fileExists(atPath: shot.url.path))
        XCTAssertEqual(Agent.origin(of: shot.url)?.id, thread)
        XCTAssertTrue(writes.arrived(shot.key))
        XCTAssertEqual(events, [])
        writes.ready(shot)
        XCTAssertEqual(events, [.present(shot.url, false)])
        XCTAssertFalse(writes.arrived(shot.key))
    }

    func testALiveCardReadyBeforeItsReportWaitsForIt() async throws {
        let written = await card()
        let shot = try XCTUnwrap(written)
        writes.ready(shot)
        XCTAssertEqual(events, [])
        XCTAssertTrue(writes.arrived(shot.key))
        XCTAssertEqual(events, [.present(shot.url, false)])
    }

    func testALiveCardHoldsBackRemovalsFromAnOlderListing() async throws {
        let written = await card()
        XCTAssertNotNil(written)
        writes.listed(try inventory(observedAt: 5))
        XCTAssertEqual(events, [.rescan("after an app write")])
    }

    func testATakenBackCardLeavesNothing() async throws {
        let written = await card()
        let shot = try XCTUnwrap(written)
        writes.takeBack(shot)
        XCTAssertFalse(FileManager.default.fileExists(atPath: shot.url.path))
        XCTAssertEqual(events, [.removeDrawings([shot.key], .infinity)])
        XCTAssertFalse(writes.arrived(shot.key))
    }

    func testADiscardedCardLeavesNothingBehind() async throws {
        let written = await card()
        let shot = try XCTUnwrap(written)
        writes.discard(shot)
        XCTAssertFalse(FileManager.default.fileExists(atPath: shot.url.path))
        XCTAssertEqual(events, leaves(shot.url, .infinity))
        XCTAssertFalse(writes.arrived(shot.key))
    }

    func testACardThatIsNotWrittenLeavesNothing() async throws {
        let shot = await card(fails: true)
        XCTAssertNil(shot)
        XCTAssertEqual(try listing(), [])
        writes.listed(try inventory(observedAt: 5))
        XCTAssertEqual(events, settled(5))
    }

    func testTwoCardsInOneSecondTakeTwoNames() async throws {
        let data = png()
        let answered = expectation(description: "both written")
        answered.expectedFulfillmentCount = 2
        var shots: [Screenshot] = []
        for _ in 0..<2 {
            writes.writeCard(named: "Live ink note", png: { data }, from: nil) {
                if let shot = $0 { shots.append(shot) }
                answered.fulfill()
            }
        }
        await fulfillment(of: [answered], timeout: 5)
        XCTAssertEqual(Set(shots.map(\.key)).count, 2)
        XCTAssertEqual(try listing().count, 2)
    }

    func testMarksThatFailKeepTheImageAndStillPresent() throws {
        joinResult = .failure(Drawings.Failure(code: .writeFailed, description: "x"))
        writes.add(request(file: try source(), marks: marks))
        let destination = folder.appendingPathComponent("src.png")
        XCTAssertTrue(writes.arrived(destination.screenshotKey))
        XCTAssertTrue(FileManager.default.fileExists(atPath: destination.path))
        XCTAssertEqual(events, [.present(destination, false)])
    }

    func testBadMarksCopyNothing() throws {
        writes.add(request(file: try source(), marks: #"{"type":"ellipse"}"#))
        XCTAssertEqual(try listing(), [])
        XCTAssertFalse(writes.arrived(folder.appendingPathComponent("src.png").screenshotKey))
    }

    func testAnAddRefusesAReplyName() throws {
        let file = try source("Agent reply \(UUID().uuidString.lowercased()).png")
        writes.add(request(file: file))
        XCTAssertEqual(try listing(), [])
        XCTAssertFalse(writes.arrived(folder.appendingPathComponent(file.lastPathComponent).screenshotKey))
        XCTAssertEqual(events, [])
    }

    func testACopyThatFailsLeavesNothingWaitingAndRecordsNoWrite() throws {
        try FileManager.default.setAttributes([.posixPermissions: 0o555], ofItemAtPath: folder.path)
        writes.add(request(file: try source()))
        XCTAssertEqual(try listing(), [])
        XCTAssertFalse(writes.arrived(folder.appendingPathComponent("src.png").screenshotKey))
        let gone = folder.appendingPathComponent("gone.png")
        writes.removed([gone].map(\.screenshotKey), in: try inventory(observedAt: 5))
        XCTAssertEqual(events, leaves(gone, 5))
    }

    func testAnAddRecordsItsAgentAndSessionOnTheCopy() throws {
        let session = UUID().uuidString
        writes.add(request(file: try source(), agent: "claude", session: session,
                           title: "Checkout", description: String(repeating: "after the fix ", count: 20)))
        let first = folder.appendingPathComponent("src.png")
        XCTAssertEqual(events, [])
        XCTAssertEqual(Agent.of(first), "claude")
        XCTAssertEqual(Agent.origin(of: first)?.id, session.lowercased())
        XCTAssertEqual(Agent.title(of: first)?.title, "Checkout")
        XCTAssertEqual(Agent.title(of: first)?.description?.hasSuffix(" fix…"), true)
        writes.add(request(file: first, agent: "claude"))
        XCTAssertNil(Agent.origin(of: first))
        XCTAssertNil(Agent.title(of: first))

        writes.add(request(file: try source(), agent: "claude", session: "not-a-uuid"))
        let second = folder.appendingPathComponent("src 2.png")
        XCTAssertTrue(FileManager.default.fileExists(atPath: second.path))
        XCTAssertEqual(Agent.of(second), "claude")
        XCTAssertNil(Agent.origin(of: second))
        XCTAssertNil(Agent.title(of: second))

        let thread = UUID().uuidString
        writes.add(request(file: try source(), agent: "codex", session: thread))
        XCTAssertEqual(Agent.origin(of: folder.appendingPathComponent("src 3.png"))?.address, .codexThread(uuid: thread.lowercased()))
    }

    // MARK: Stitches and replies

    func testAStitchIsNotReservedAndRecordsNoWriteTime() throws {
        let bytes = png()
        let out = try writes.writeStitch(bytes, in: folder, as: "Stitch x.png").url
        XCTAssertEqual(try Data(contentsOf: out), bytes)
        XCTAssertFalse(writes.arrived(out.screenshotKey))
        let gone = folder.appendingPathComponent("gone.png")
        writes.removed([gone].map(\.screenshotKey), in: try inventory(observedAt: 5))
        XCTAssertEqual(events, leaves(gone, 5))
    }

    func testAPublishedReplyRecordsTheWriteTimeAndShowsItsCard() throws {
        let reply = folder.appendingPathComponent("r.png")
        writes.published(Screenshot(key: reply.screenshotKey))
        XCTAssertEqual(events, [.showCard(reply)])
        writes.removed([folder.appendingPathComponent("gone.png")].map(\.screenshotKey), in: try inventory(observedAt: 5))
        XCTAssertEqual(events, [.showCard(reply)])
    }
}
