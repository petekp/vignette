import AppKit
import XCTest

@MainActor
final class NoteCardTakenBackTests: XCTestCase {
    private(set) var base: URL!
    private(set) var folder: URL!
    private(set) var trash: URL!
    private var writes: FolderWrites!
    private var drawings: Drawings!
    private(set) var client: StoreReader!
    var clock: TimeInterval = 0
    private(set) var timers: [@MainActor @Sendable () -> Void] = []
    private(set) var requests: ScreenshotRequests!
    private(set) var controller: ThumbnailController!
    private(set) var liveInk: LiveInk!
    private(set) var trips: SentPinsTrips!
    private(set) var noteCards: LiveNoteCards!

    let session = AgentDestination(id: "s", name: "A session", address: .claudeSession("session-1"))
    let pin = Pin(id: UUID(), number: 1, place: .point(CGPoint(x: 20, y: 20)),
                          comments: [Pin.Comment(id: UUID(), text: "Make this blue", agent: false)])

    override func setUp() async throws {
        base = FileManager.default.temporaryDirectory.appendingPathComponent("vignette-taken-back-\(UUID().uuidString)")
        folder = base.appendingPathComponent("shots")
        let trash = base.appendingPathComponent("trash")
        self.trash = trash
        for directory in [base.appendingPathComponent("shots"), trash] {
            try FileManager.default.createDirectory(at: directory, withIntermediateDirectories: true)
        }
        drawings = Drawings(store: DrawingStore(directory: base.appendingPathComponent("drawings")))
        client = StoreReader(store: base.appendingPathComponent("comment-deliveries.json"))
        requests = ScreenshotRequests(root: base.appendingPathComponent("requests"), connections: [.claude: client], now: { [unowned self] in clock },
                                      schedule: { [unowned self] _, work in timers.append(work) })
        writes = FolderWrites(trash: { url in
            let inTrash = trash.appendingPathComponent(url.lastPathComponent)
            try FileManager.default.moveItem(at: url, to: inTrash)
            return inTrash
        }, moves: FolderWrites.Moves(run: { $0() }))
        controller = ThumbnailController()
        controller.isLeaving = { _ in true }
        liveInk = LiveInk(mayInk: { true })
        trips = SentPinsTrips(liveInk: liveInk, cards: controller)
        noteCards = LiveNoteCards(folder: writes, drawings: drawings, requests: requests, cards: controller, connections: [:],
                                  addMarks: { _, _, _, _ in })
        noteCards.trips = trips
        writes.callbacks = FolderWrites.Callbacks(
            folder: { [unowned self] in folder },
            removeDrawings: { [unowned self] in drawings.remove($0, observedAt: $1) },
            cancelHeld: { [unowned self] in _ = requests.cancelSendsInGrace(of: $0.key) })
        requests.callbacks = ScreenshotRequests.Callbacks(
            watchFolder: { [unowned self] in folder },
            cancelled: { [unowned self] in noteCards.cancelled($0.id, trips: trips) })
        controller.timeline.files = UndoTimeline.Files(
            trash: { [unowned self] in writes.trash($0, peels: $1, done: $2) },
            putBack: { [unowned self] in writes.putBack($0, done: $1) },
            saved: { [unowned self] in drawings.saved(of: $0.key, style: Settings.shared.data.ui.textStyle) },
            restore: { [unowned self] in drawings.restore($0) },
            settle: { [unowned self] in drawings.settle($0, cameBack: $1) })
    }

    override func tearDown() async throws {
        liveInk.chord = nil
        try? FileManager.default.removeItem(at: base)
    }

    func turnLiveInkOn() { liveInk.chord = ModifierChord([.control, .option], tag: "test", name: "the chord") { _ in } }

    func names(in directory: URL) throws -> [String] { try FileManager.default.contentsOfDirectory(atPath: directory.path) }

    private func sendNote(pins: [Pin]) throws -> (request: String, shot: Screenshot) {
        let context = try XCTUnwrap(CGContext(data: nil, width: 60, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let capture = try XCTUnwrap(context.makeImage())
        let picture = try XCTUnwrap(NSBitmapImageRep(cgImage: capture).representation(using: .png, properties: [:]))
        let note = LiveInk.NoteCard(capture: capture, picture: picture, marks: [Mark(geometry: .rectangle(CGRect(x: 4, y: 4, width: 20, height: 12)))],
                                    pins: pins, nextPin: pins.count + 1, pointScale: 1, window: nil, ink: .zero, before: nil)
        let stored = expectation(description: "stored")
        var request: String?
        noteCards.send(note, to: session, titled: "A session", message: "Make this blue") { result in
            request = try? result.get().request
            stored.fulfill()
        }
        wait(for: [stored], timeout: 5)
        let id = try XCTUnwrap(request)
        return (id, try XCTUnwrap(noteCards.card(of: id)))
    }

    func sentPin(_ id: Mark.ID? = nil, number: Int = 1, at tip: CGPoint = CGPoint(x: 200, y: 200), _ words: String = "Make this blue") -> LiveInk.SentPin {
        let style = Settings.shared.data.ui.markStyle
        var live = LivePin(number: number, at: .point(tip), on: CGRect(x: 0, y: 0, width: 800, height: 600), markStyle: style)
        live.words = words
        let mark = Mark(id: id ?? pin.id, live, markStyle: style)
        return LiveInk.SentPin(mark: mark, window: nil, origin: .zero, entry: LivePins.Entry(id: mark.id, number: number, words: words), tint: nil)
    }

    private func givePins(to note: (request: String, shot: Screenshot)) {
        XCTAssertFalse(trips.send(note.request, [sentPin()], to: note.shot, canTakeBack: true))
    }

    func letTheMainRunLoopWait() { RunLoop.main.run(until: Date().addingTimeInterval(0.05)) }

    private func assertTheFieldIsOnThePinAndEscClosesItAndLeavesThePin(file: StaticString = #filePath, line: UInt = #line) throws {
        let pin = try XCTUnwrap(liveInk.pins.unsent.first, file: file, line: line)
        XCTAssertEqual(liveInk.pins.open, pin.id, file: file, line: line)
        XCTAssertEqual(liveInk.note?.content.field.stringValue, "Make this blue", file: file, line: line)
        liveInk.escape()
        XCTAssertNil(liveInk.note, file: file, line: line)
        XCTAssertEqual(liveInk.pins.unsent.map(\.words), ["Make this blue"], file: file, line: line)
        letTheMainRunLoopWait()
        XCTAssertNil(liveInk.note, "the field stays closed", file: file, line: line)
        liveInk.escape()
        XCTAssertEqual(liveInk.pins.unsent.map(\.words), ["Make this blue"], file: file, line: line)
        XCTAssertEqual(liveInk.marks.map(\.id), [pin.id], file: file, line: line)
    }

    func drawing(of shot: Screenshot) -> Drawing? { drawings.saved(of: shot.key, style: Settings.shared.data.ui.textStyle)?.drawing }

    private func assertUndoBringsBack(_ note: (request: String, shot: Screenshot), after takeBack: () -> Void,
                                      file: StaticString = #filePath, line: UInt = #line) throws {
        let before = try XCTUnwrap(drawing(of: note.shot), file: file, line: line)
        takeBack()
        XCTAssertNil(noteCards.card(of: note.request), file: file, line: line)
        XCTAssertEqual(try names(in: folder), [], file: file, line: line)
        XCTAssertEqual(try names(in: trash), [note.shot.key.name], file: file, line: line)
        controller.timeline.undo()
        XCTAssertEqual(try names(in: folder), [note.shot.key.name], file: file, line: line)
        XCTAssertEqual(try names(in: trash), [], file: file, line: line)
        let after = try XCTUnwrap(drawing(of: note.shot), file: file, line: line)
        XCTAssertEqual(after.marks.map(\.geometry), before.marks.map(\.geometry), file: file, line: line)
        XCTAssertEqual(after.pins, before.pins, file: file, line: line)
    }

    func testANoteWithNoPinGoesToTheTrashWhenItsSendIsTakenBack() throws {
        turnLiveInkOn()
        let unsent = try sendNote(pins: [])
        try assertUndoBringsBack(unsent) { _ = requests.unsend(file: unsent.shot.key) }
        try FileManager.default.removeItem(at: unsent.shot.url)
        let deleted = try sendNote(pins: [])
        try assertUndoBringsBack(deleted) { controller.timeline.trash([deleted.shot]) }
    }

    func testANoteWhosePinsHaveNoWindowWithLiveInkOffGoesToTheTrashWhenItsSendIsTakenBack() throws {
        let unsent = try sendNote(pins: [pin])
        givePins(to: unsent)
        try assertUndoBringsBack(unsent) { _ = requests.unsend(file: unsent.shot.key) }
        try FileManager.default.removeItem(at: unsent.shot.url)
        let deleted = try sendNote(pins: [pin])
        givePins(to: deleted)
        try assertUndoBringsBack(deleted) { controller.timeline.trash([deleted.shot]) }
    }

    func testTheFieldOpensOnAPinWhoseSendIsTakenBackOnceItHasLanded() throws {
        turnLiveInkOn()
        let note = try sendNote(pins: [pin])
        givePins(to: note)
        _ = requests.unsend(file: note.shot.key)
        letTheMainRunLoopWait()
        try assertTheFieldIsOnThePinAndEscClosesItAndLeavesThePin()

        liveInk.clear()
        let flying = liveInk.putBack([sentPin()], held: true)
        letTheMainRunLoopWait()
        XCTAssertNil(liveInk.note)
        liveInk.showPutBack(Set(flying.map(\.entry.id)))
        letTheMainRunLoopWait()
        try assertTheFieldIsOnThePinAndEscClosesItAndLeavesThePin()
    }

    private func sendNoteThat(_ onceItsCardIsUp: @escaping (String) throws -> Void) throws -> Result<LiveInk.SentNote, ScreenshotRequests.Refusal>? {
        let context = try XCTUnwrap(CGContext(data: nil, width: 60, height: 40, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        let note = LiveInk.NoteCard(capture: try XCTUnwrap(context.makeImage()), picture: nil, marks: [], pins: [pin], nextPin: 2, pointScale: 1,
                                    window: nil, ink: .zero, before: nil)
        let isUp = expectation(description: "its card is up")
        var answer: Result<LiveInk.SentNote, ScreenshotRequests.Refusal>?
        noteCards.send(note, to: session, titled: "A session", message: "Make this blue", isSafe: { [unowned self] in
            XCTAssertEqual((try? names(in: folder))?.count, 1)
            do { try onceItsCardIsUp(try XCTUnwrap(noteCards.unstored?.request)) } catch { XCTFail("\(error)") }
            isUp.fulfill()
        }, done: { answer = $0 })
        wait(for: [isUp], timeout: 5)
        for _ in 0..<200 where noteCards.unstored != nil { letTheMainRunLoopWait() }
        XCTAssertNil(noteCards.unstored)
        XCTAssertEqual(try names(in: folder), [])
        return answer
    }

    func testANoteTakenBackOnceItsCardIsUpIsNeverStored() throws {
        turnLiveInkOn()
        let answer = try sendNoteThat { [unowned self] request in
            givePins(to: (request, try XCTUnwrap(noteCards.card(of: request))))
            noteCards.unsend(request: request, pinsLeft: true)
            XCTAssertEqual(liveInk.pins.unsent.map(\.words), ["Make this blue"])
        }
        for _ in 0..<10 { letTheMainRunLoopWait() }
        XCTAssertNil(answer)
        XCTAssertEqual((try? names(in: base.appendingPathComponent("requests"))) ?? [], [])
    }

    func testANoteThatCannotBeStoredOnceItsCardIsUpGivesItsPinsBack() throws {
        turnLiveInkOn()
        let store = base.appendingPathComponent("requests")
        let answer = try sendNoteThat { [unowned self] request in
            givePins(to: (request, try XCTUnwrap(noteCards.card(of: request))))
            try? FileManager.default.removeItem(at: store)
            try Data().write(to: store)
        }
        guard case .failure? = answer else { return XCTFail("the note was sent") }
        XCTAssertEqual(liveInk.pins.unsent.map(\.words), ["Make this blue"])
    }

    func testANoteStoppedBeforeItWasStoredLeavesNoFileWithLiveInkOn() throws {
        turnLiveInkOn()
        let note = try sendNote(pins: [pin])
        noteCards.unsend(request: note.request, pinsLeft: false)
        XCTAssertNil(noteCards.card(of: note.request))
        XCTAssertEqual(try names(in: folder), [])
        XCTAssertEqual(try names(in: trash), [])
    }
}
