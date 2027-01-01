import AppKit
import XCTest

final class StoreReader: AgentConnection, @unchecked Sendable {
    let client = AgentClient.claude
    let store: URL
    private let lock = NSLock()
    private var found: [String] = []
    init(store: URL) { self.store = store }
    var storeAtEachLine: [String] { lock.withLock { found } }
    func destinations() -> [AgentDestination] { [] }
    func submit(_ line: String, to destination: AgentDestination) -> SubmissionOutcome {
        let text = (try? String(contentsOf: store, encoding: .utf8)) ?? ""
        lock.withLock { found.append(text) }
        return .accepted(detail: "")
    }
}

extension NoteCardTakenBackTests {
    private func image(_ width: Int, _ height: Int) throws -> CGImage {
        try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue)?.makeImage())
    }

    private func note(ask: LiveAsks.Ask.ID, _ pins: [Pin]) throws -> LiveInk.NoteCard {
        LiveInk.NoteCard(capture: try image(60, 40), picture: nil, marks: [], pins: pins, nextPin: 2, ask: ask, pointScale: 1, window: nil, ink: .zero,
                         before: nil)
    }

    private func waitUntil(_ isDone: () -> Bool, file: StaticString = #filePath, line: UInt = #line) {
        for _ in 0..<100 where !isDone() { letTheMainRunLoopWait() }
        XCTAssertTrue(isDone(), file: file, line: line)
    }

    private func share(_ pins: [LiveInk.SentPin], showing frame: CGRect, leavesEarly: @escaping () -> Void) throws -> String {
        liveInk.sendNote = { [unowned self] note, destination, title, message, request, isSafe, done in
            noteCards.send(note, as: request, to: destination, titled: title, message: message, isSafe: {
                leavesEarly()
                isSafe()
            }, done: done)
        }
        liveInk.flyPins = { [unowned self] request, pins, leftOut in
            guard let shot = noteCards.card(of: request) else { return false }
            return trips.send(request, pins, leavingOut: leftOut, to: shot, canTakeBack: noteCards.canTakeBack(request))
        }
        let onScreen = liveInk.putBack(pins, held: false)
        liveInk.pins.open(onScreen.first?.entry.id)
        _ = liveInk.pins.pressReturn()
        XCTAssertTrue(liveInk.pins.unsent.isEmpty)
        guard case .began(let id, let about, _, _) = liveInk.asks.begin(among: liveInk.marks, following: nil, toSession: true) else {
            throw XCTSkip("the comments are on no screen")
        }
        liveInk.prepareToLeave(about, for: id)
        let packet = LivePacket(frame: frame, windowID: nil, app: "Safari", title: nil, location: nil, page: nil, lines: [], picture: Data(), detail: nil,
                                luminance: nil, capture: try image(Int(frame.width), Int(frame.height)), windows: [], alone: [], subject: .window(7),
                                shownRegions: nil)
        let request = try XCTUnwrap(liveInk.outgoing[id]?.request)
        liveInk.share(packet, words: "", pins: about, with: session, titled: "A session", from: nil, for: id)
        waitUntil { requests.requests[request] != nil }
        return request
    }

    func testEveryPinOfACommentComesBackWhenItsPictureShowsOnlySome() throws {
        for (frame, shown) in [(CGRect(x: 100, y: 100, width: 300, height: 200), 1), (CGRect(x: 500, y: 400, width: 100, height: 100), 0),
                               (CGRect(x: 0, y: 0, width: 800, height: 600), 2)] {
            turnLiveInkOn()
            var leftEarly = false
            let pins = [sentPin(UUID(), at: CGPoint(x: 200, y: 200)), sentPin(UUID(), number: 2, at: CGPoint(x: 700, y: 200), "Wider")]
            let request = try share(pins, showing: frame) { leftEarly = true }
            XCTAssertEqual(leftEarly, shown == 2, "pins leave early only with every word on disk")
            let shot = try XCTUnwrap(noteCards.card(of: request))
            XCTAssertEqual(drawing(of: shot)?.pins.count ?? 0, shown)
            _ = requests.unsend(file: shot.key)
            waitUntil { liveInk.pins.unsent.count == 2 }
            XCTAssertEqual(liveInk.pins.unsent.map(\.words), ["Make this blue", "Wider"])
            XCTAssertEqual(Set(liveInk.marks.map(\.id)), Set(pins.map(\.mark.id)))
            liveInk.clear()
            liveInk.chord = nil
        }
    }

    func testEscStopsWhatWasSentLast() throws {
        turnLiveInkOn()
        let onScreen = liveInk.putBack([sentPin()], held: false)
        liveInk.pins.open(onScreen.first?.entry.id)
        _ = liveInk.pins.pressReturn()
        guard case .began(let ask, _, _, _) = liveInk.asks.begin(among: liveInk.marks, following: nil, toSession: true) else {
            throw XCTSkip("the comment is on no screen")
        }
        var stopped: [String] = []
        liveInk.unsendNote = { request, _ in stopped.append(request) }
        liveInk.unstoredNote = { ("sent later", ask + 1) }
        liveInk.escape()
        XCTAssertEqual(stopped, ["sent later"])
        XCTAssertEqual(liveInk.asks.cancellable(sendsWait: true), ask)
        liveInk.unstoredNote = { ("sent earlier", ask - 1) }
        liveInk.escape()
        XCTAssertEqual(stopped, ["sent later"])
        XCTAssertNil(liveInk.asks.cancellable(sendsWait: true))
    }

    func testEachOfSeveralCommentsOnTheirWayComesBackAndTheNewestIsNamed() throws {
        turnLiveInkOn()
        let count = 6, requestIDs = (1...count).map { _ in ReplyProtocol.newID() }
        var areUp = false
        for (index, request) in requestIDs.enumerated() {
            let sent = sentPin(UUID(), number: index + 1, "\(index + 1)")
            let pin = Pin(id: sent.mark.id, number: index + 1, place: .point(CGPoint(x: 20, y: 20)), comments: [Pin.Comment(text: "\(index + 1)", at: Date())])
            noteCards.send(try note(ask: index + 1, [pin]), as: request, to: session, titled: "A session", message: "", isSafe: { [unowned self] in
                XCTAssertEqual(noteCards.unstored?.request, request)
                guard let shot = noteCards.card(of: request) else { return XCTFail("no card") }
                _ = trips.send(request, [sent], to: shot, canTakeBack: noteCards.canTakeBack(request))
                guard request == requestIDs.last else { return }
                areUp = true
                for request in requestIDs { noteCards.unsend(request: request, pinsLeft: true) }
            }, done: { _ in XCTFail("it was sent") })
            Thread.sleep(forTimeInterval: 0.2)
        }
        waitUntil { areUp }
        XCTAssertEqual(liveInk.pins.unsent.map(\.words).sorted(), (1...count).map(String.init))
        XCTAssertEqual(try names(in: folder), [])
    }

    func testANoteTakenBackWithNoPinToBringBackKeepsItsFileInTheTrash() throws {
        turnLiveInkOn()
        var name: String?
        noteCards.send(try note(ask: 1, [pin]), as: "r", to: session, titled: "A session", message: "", isSafe: { [unowned self] in
            name = noteCards.card(of: "r")?.key.name
            noteCards.unsend(request: "r", pinsLeft: true)
        }, done: { _ in XCTFail("it was sent") })
        waitUntil { name != nil }
        XCTAssertEqual(try names(in: trash), [name])
    }

    func testANoteOnItsWayAsVignetteQuitsIsStoredWithTheSendsTheQuitHandsOver() throws {
        turnLiveInkOn()
        let request = ReplyProtocol.newID()
        var hasQuit = false
        noteCards.send(try note(ask: 1, [pin]), as: request, to: session, titled: "A session", message: "", isSafe: { [unowned self] in
            DispatchQueue.main.async {
                XCTAssertNil(self.requests.requests[request])
                self.noteCards.storeForQuit(waitingUpTo: 5)
                hasQuit = true
            }
        }, done: { _ in })
        waitUntil { hasQuit }
        let record = try XCTUnwrap(requests.requests[request])
        XCTAssertEqual(record.pins?.count, 1)
        XCTAssertNotNil(requests.grace(of: request))
        let files = try names(in: base.appendingPathComponent("requests/\(request)"))
        XCTAssertTrue(Set(files).isSuperset(of: ["image.png", "pins.json", "request.json"]), "\(files)")
        requests.releaseHeld(waitingUpTo: 1)
        XCTAssertNil(requests.grace(of: request))
        for _ in 0..<10 { letTheMainRunLoopWait() }
        XCTAssertEqual(requests.requests.count, 1)
    }

    func testALineLeavesOnlyOnceTheRecordOfItsCommentsIsOnDiskAfterItsWaitAndAtAQuit() throws {
        turnLiveInkOn()
        let deliveries = CommentDeliveries(store: client.store, connections: [:])
        deliveries.follow(noteCards, storedIn: requests)
        for (index, quits) in [false, true].enumerated() {
            let request = ReplyProtocol.newID()
            deliveries.saves.suspend()
            deliveries.saves.async { Thread.sleep(forTimeInterval: 0.3) }
            noteCards.send(try note(ask: index + 1, [pin]), as: request, to: session, titled: "A session", message: "", isSafe: {}, done: { _ in })
            waitUntil { requests.grace(of: request) != nil }
            deliveries.saves.resume()
            if quits { requests.releaseHeld(waitingUpTo: 5) } else {
                clock += 3600
                timers.last?()
            }
            waitUntil { client.storeAtEachLine.count == index + 1 }
            XCTAssertTrue(client.storeAtEachLine.last?.contains(request) == true, quits ? "at a quit" : "after its wait")
        }
    }

    private func sendUntilItsFilesAreWrittenAhead(_ request: String) throws {
        requests.aheadQueue.suspend()
        noteCards.send(try note(ask: 1, [pin]), as: request, to: session, titled: "A session", message: "", isSafe: {}, done: { _ in })
        waitUntil { requests.ahead[request] != nil }
        requests.aheadQueue.resume()
        requests.aheadQueue.sync {}
        XCTAssertNil(requests.requests[request])
        XCTAssertTrue(try names(in: base.appendingPathComponent("requests/ahead/\(request)")).contains("request.json"))
    }

    func testAQuitOnceTheFilesAreWrittenAheadStoresTheRequestOnce() throws {
        turnLiveInkOn()
        let request = ReplyProtocol.newID(), store = base.appendingPathComponent("requests")
        try sendUntilItsFilesAreWrittenAhead(request)
        noteCards.storeForQuit(waitingUpTo: 5)
        XCTAssertNotNil(requests.grace(of: request))
        for _ in 0..<10 { letTheMainRunLoopWait() }
        XCTAssertEqual(requests.requestsInGrace, [request])
        let relaunched = ScreenshotRequests(root: store)
        relaunched.load(clearingUnsent: false)
        XCTAssertEqual(Array(relaunched.requests.keys), [request])
        XCTAssertEqual(try names(in: store.appendingPathComponent("ahead")), [])
    }

    func testDontSendOnceTheFilesAreWrittenAheadLeavesNoRequest() throws {
        turnLiveInkOn()
        let request = ReplyProtocol.newID()
        try sendUntilItsFilesAreWrittenAhead(request)
        noteCards.unsend(request: request, pinsLeft: true)
        for _ in 0..<10 { letTheMainRunLoopWait() }
        XCTAssertTrue(requests.requests.isEmpty)
        XCTAssertTrue(requests.ahead.isEmpty)
        XCTAssertEqual(try names(in: base.appendingPathComponent("requests")), ["ahead"])
        XCTAssertEqual(try names(in: base.appendingPathComponent("requests/ahead")), [])
        XCTAssertNil(noteCards.card(of: request))
    }

    func testWhatWasWrittenForARequestNeverStoredGoesAtTheNextLaunch() throws {
        let store = base.appendingPathComponent("requests")
        var isWritten = false
        requests.storeAhead(.drawing(png: Data([1]), pins: [pin]), as: ReplyProtocol.newID(), source: ScreenshotKey(asGiven: "Shot.png"), to: session,
                            message: nil, cardTitle: nil) {
            XCTAssertNil($0)
            isWritten = true
        }
        waitUntil { isWritten }
        XCTAssertEqual(try names(in: store).count, 1)
        ScreenshotRequests(root: store).load(clearingUnsent: false)
        XCTAssertEqual(try names(in: store).count, 1, "the copy it replaces may be storing it")
        ScreenshotRequests(root: store).load()
        XCTAssertEqual(try names(in: store), [])
    }
}
