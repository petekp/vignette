import AppKit
import XCTest

extension PinTests {
    @MainActor
    func testSendsLineCarriesEachPinsWordsAfterTheMessageAndPinsJSONKeepsThem() async throws {
        let catcher = LineCatcher()
        let root = dir.appendingPathComponent("requests")
        let requests = ScreenshotRequests(root: root, connections: [.claude: catcher])
        var shimmer = pin(3, .area(CGRect(x: 10, y: 20, width: 30, height: 40), tip: .topLeft), "the shimmer effect is too narrow; needs more width and spread.")
        shimmer.comments.append(Pin.Comment(text: "can we have the dot indicator\npulse gently with a subtle glow?"))
        let pins = [shimmer, pin(1, .point(CGPoint(x: 5, y: 5)), "remove extra margin"), pin(2, .point(CGPoint(x: 6, y: 6)), "why such a big gap between these?")]
        let arrived = expectation(description: "the line reached the client")
        catcher.onSubmit = { arrived.fulfill() }
        let record = try requests.send(.drawing(png: Data([1]), pins: pins), source: URL(fileURLWithPath: key).screenshotKey,
                                       to: AgentDestination(id: "s", name: "A session", address: .claudeSession("session-1")),
                                       message: "Tighten the session menu", instructions: "")
        await fulfillment(of: [arrived], timeout: 3)
        let directory = ReplyProtocol.requestDirectory(root: root, requestID: record.id)
        let note = "[From Vignette: \"\(directory.appendingPathComponent("image.png").path)\".]"
        XCTAssertEqual(catcher.lines, ["From the user: Tighten the session menu. Pin 1: remove extra margin. Pin 2: why such a big gap between these? "
            + "Pin 3: the shimmer effect is too narrow; needs more width and spread. / can we have the dot indicator pulse gently with a subtle glow? "
            + note])
        func line(_ pin: Pin, _ words: String? = nil) -> String {
            ScreenshotRequests.requestLine(record: record, root: root, message: words, instructions: "", pins: [pin])
        }
        XCTAssertEqual(line(pins[1]), "From the user: Pin 1: remove extra margin. \(note)")
        XCTAssertEqual(line(pins[2], "check this :)"),
                       "From the user: check this :) Pin 2: why such a big gap between these? \(note)")
        let stored = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("pins.json"))) as? [String: Any])
        let listed = try XCTUnwrap(stored["pins"] as? [[String: Any]])
        XCTAssertEqual(listed.map { $0["number"] as? Int }, [1, 2, 3])
        XCTAssertEqual(listed.first?["id"] as? String, pins[1].id.uuidString)
        XCTAssertEqual(listed.last?["w"] as? Double, 30)
        XCTAssertEqual((listed.last?["comments"] as? [[String: Any]])?.count, 2)

        let plainArrived = expectation(description: "the plain line reached the client")
        catcher.onSubmit = { plainArrived.fulfill() }
        let plain = try requests.send(.drawing(png: Data([1])), source: URL(fileURLWithPath: key).screenshotKey,
                                      to: AgentDestination(id: "s", name: "A session", address: .claudeSession("session-1")))
        await fulfillment(of: [plainArrived], timeout: 3)
        XCTAssertEqual(catcher.lines.count, 2)
        let plainFolder = ReplyProtocol.requestDirectory(root: root, requestID: plain.id)
        XCTAssertFalse(FileManager.default.fileExists(atPath: plainFolder.appendingPathComponent("pins.json").path))
    }

    @MainActor
    func testSendsLineLeavesOutTheCommentsTheSessionHeardAsTheyWerePostedAndPinsJSONKeepsEveryPin() throws {
        let root = dir.appendingPathComponent("requests")
        let requests = ScreenshotRequests(root: root, connections: [:])
        var asked = pin(1, .point(CGPoint(x: 5, y: 5)), "@Claude is this the right font?")
        asked.comments.append(Pin.Comment(text: "And make it bold"))
        let heardOnly = pin(2, .point(CGPoint(x: 6, y: 6)), "Thanks")
        let draft = pin(3, .point(CGPoint(x: 7, y: 7)), "Too tight")
        let heard: Set<UUID> = [asked.comments[0].id, heardOnly.comments[0].id]
        let picture = ScreenshotRequests.Picture.drawing(png: Data([1]), pins: [draft, heardOnly, asked], heard: heard)
        XCTAssertEqual(picture.keptPins.map(\.number), [1, 2, 3])
        XCTAssertEqual(picture.pins.map(\.number), [1, 3])
        let record = try requests.send(picture, source: URL(fileURLWithPath: key).screenshotKey,
                                       to: AgentDestination(id: "s", name: "A session", address: .claudeSession("session-1")))
        XCTAssertEqual(record.pins?.map(\.id), [asked.id, draft.id])
        XCTAssertEqual(record.pins?.first?.comments, [asked.comments[1].id])
        let line = ScreenshotRequests.requestLine(record: record, root: root, message: nil, instructions: "", picture: picture)
        XCTAssertTrue(line.hasPrefix("From the user: Pin 1: And make it bold. Pin 3: Too tight. [From Vignette"), line)
        let directory = ReplyProtocol.requestDirectory(root: root, requestID: record.id)
        let stored = try XCTUnwrap(JSONSerialization.jsonObject(with: Data(contentsOf: directory.appendingPathComponent("pins.json"))) as? [String: Any])
        XCTAssertEqual((stored["pins"] as? [[String: Any]])?.count, 3)

        let allHeard = ScreenshotRequests.Picture.drawing(png: Data([1]), pins: [heardOnly], heard: heard)
        XCTAssertEqual(ScreenshotRequests.requestLine(record: record, root: root, message: "Looks good", instructions: "", picture: allHeard),
                       "From the user: Looks good [From Vignette: \"\(directory.appendingPathComponent("image.png").path)\".]")
    }

    @MainActor
    func testAPickGoesInOneLineWithTheWordsTheDrawingAndEachComment() async throws {
        let catcher = LineCatcher()
        let root = dir.appendingPathComponent("requests")
        let requests = ScreenshotRequests(root: root, connections: [.claude: catcher])
        let decision = try Decision.parse(["id": "flip-style", "prompt": "Which flip style should the card use?",
                                           "options": [["id": "pill", "title": "Pill with an arrow"], ["id": "corner", "title": "Folded corner"]]],
                                          marks: 0).decision
        let question = try XCTUnwrap(decision.questions.first)
        var picked = Decision.Picked([question.options[0]], of: question, in: decision)
        let pins = [pin(1, .point(CGPoint(x: 5, y: 5)), "too much padding"), pin(2, .point(CGPoint(x: 6, y: 6)), "this label wraps")]
        let arrived = expectation(description: "the line reached the client")
        catcher.onSubmit = { arrived.fulfill() }
        let record = try requests.send(.drawing(png: Data([1]), pins: pins), source: URL(fileURLWithPath: key).screenshotKey,
                                       to: AgentDestination(id: "s", name: "A session", address: .claudeSession("session-1")),
                                       message: "in brand blue", instructions: "", picked: picked)
        await fulfillment(of: [arrived], timeout: 3)
        let image = ReplyProtocol.requestDirectory(root: root, requestID: record.id).appendingPathComponent("image.png").path
        XCTAssertEqual(catcher.lines, ["From the user: Picked \"Pill with an arrow\" for \"Which flip style should the card use?\". in brand blue. "
            + "Pin 1: too much padding. Pin 2: this label wraps. [From Vignette: \"\(image)\". Decision \"flip-style\": picked \"pill\".]"])
        XCTAssertEqual(record.picked, picked, "the card reads what was sent from the record")

        picked.replaces = ["corner"]
        picked.replacesSent = Date(timeIntervalSince1970: 1_000)
        XCTAssertEqual(picked.noteWords(now: Date(timeIntervalSince1970: 1_000 + 4 * 60)),
                       "Decision \"flip-style\": picked \"pill\". This replaces the answer \"corner\" sent 4 minutes ago.")
    }

    func testWordsAloneSendTheCardsPictureWithoutTheAgentsPins() {
        let drawing = Drawing(key: key, pixels: pixels, pointScale: 1, marks: [Mark(geometry: .rectangle(CGRect(x: 1, y: 1, width: 9, height: 9)))],
                              pins: [pin(1)], nextPin: 2)
        XCTAssertTrue(ScreenshotRequests.Carried.wordsAlone.rendering(drawing).isEmpty)
        XCTAssertEqual(ScreenshotRequests.Carried.drawing.rendering(drawing), drawing)
    }

    func testAStitchsPieceNumbersSurviveItsFileAndAreCutToTheImage() throws {
        let inside = CGRect(x: 10, y: 10, width: 40, height: 40)
        let drawing = Drawing(key: key, pixels: pixels, pointScale: 2, marks: [], pins: [pin(1)], nextPin: 2,
                              pieceNumbers: [inside, CGRect(x: 780, y: 590, width: 40, height: 40), CGRect(x: 900, y: 10, width: 40, height: 40)])
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try drawing.encoded().write(to: store.url(for: key))
        let back = try XCTUnwrap(store.read(key: key, pixels: pixels, style: .standard))
        XCTAssertEqual(back.pieceNumbers, [inside, CGRect(x: 780, y: 590, width: 20, height: 10)])
        XCTAssertNotNil(try file()["pieceNumbers"])
        var plain = drawing
        plain.pieceNumbers = []
        try plain.encoded().write(to: store.url(for: key))
        XCTAssertNil(try file()["pieceNumbers"])
    }
}

private final class LineCatcher: AgentConnection, @unchecked Sendable {
    let client = AgentClient.claude
    private let lock = NSLock()
    private var sent: [String] = []
    private var arrived: (@Sendable () -> Void)?

    var onSubmit: (@Sendable () -> Void)? {
        get { lock.lock(); defer { lock.unlock() }; return arrived }
        set { lock.lock(); arrived = newValue; lock.unlock() }
    }

    var lines: [String] { lock.lock(); defer { lock.unlock() }; return sent }
    func destinations() -> [AgentDestination] { [] }
    func submit(_ line: String, to destination: AgentDestination) -> SubmissionOutcome {
        lock.lock(); sent.append(line); lock.unlock()
        onSubmit?()
        return .accepted(detail: "")
    }
}
