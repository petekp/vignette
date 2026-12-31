import XCTest

extension CommentPickTests {
    private func waiting(_ words: [String], timers: @escaping (@escaping @MainActor @Sendable () -> Void) -> Void,
                         _ connection: CommentLineCatcher) -> (deliveries: CommentDeliveries, pin: Pin) {
        let deliveries = CommentDeliveries(store: nil, connections: [.claude: connection], now: { 0 }, schedule: { _, work in timers(work) })
        let posted = pin(words.map { Pin.Comment(text: $0) }, id: UUID())
        for count in posted.comments.indices {
            let before = count == 0 ? [] : [pin(Array(posted.comments.prefix(count)), id: posted.id)]
            deliveries.update(on: file, from: before, to: drawing([pin(Array(posted.comments.prefix(count + 1)), id: posted.id)]),
                              running: both, last: nil, onBar: claudeOnBar, grace: 3)
        }
        return (deliveries, posted)
    }

    func testWhatAHeldSendCarriesIsReadBackOnceItsSavesAreFinishedAndNotAfterItIsTakenBack() {
        let store = FileManager.default.temporaryDirectory.appendingPathComponent("comment-deliveries-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: store) }
        let deliveries = CommentDeliveries(store: store, connections: [:])
        let carried = (1...20).map { pin([Pin.Comment(text: "Comment \($0)")], id: UUID()) }
        for (index, pin) in carried.enumerated() { deliveries.sendCarried([pin], on: file, request: "\(index)", to: both[0], isHeld: true) }
        deliveries.finishSaves()
        XCTAssertEqual(CommentDeliveries(store: store, connections: [:]).sends.map(\.id), carried.indices.map(String.init))
        deliveries.sendCarried([carried[0]], on: file, request: "last", to: both[0], isHeld: true)
        deliveries.sendTakenBack("last")
        XCTAssertEqual(CommentDeliveries(store: store, connections: [:]).sends.map(\.id), carried.indices.map(String.init))
    }

    func testSendTakesTheCommentsWaitingForItsSessionAndLeavesThemToGoWhenItGoesToAnother() {
        for (index, expected) in [[], [claude]].enumerated() {
            var timers: [@MainActor @Sendable () -> Void] = []
            let connection = CommentLineCatcher()
            let (deliveries, pin) = waiting(["@ which font is this?", "And the size"], timers: { timers.append($0) }, connection)
            deliveries.sendCarried([pin], on: file, request: "r", to: both[index])
            for fire in timers { fire() }
            runTheMainQueue()
            XCTAssertEqual(connection.recipients, expected)
            deliveries.sendChanged("r", to: .sent)
            XCTAssertEqual(deliveries.heard([pin], on: file, by: claude), Set(pin.comments.map(\.id)))
            XCTAssertFalse(deliveries.isDraft(pin, on: file))
        }
    }

    func testSendLeavesWhatItsLineDoesNotSayToGoOnItsOwn() {
        var timers: [@MainActor @Sendable () -> Void] = []
        let connection = CommentLineCatcher()
        let (deliveries, asked) = waiting(["@ which font is this?", "And the size"], timers: { timers.append($0) }, connection)
        var carried = asked
        carried.comments[1].text = "And the weight"
        deliveries.sendCarried([carried], on: file, request: "r", to: both[0])
        for fire in timers { fire() }
        runTheMainQueue()
        XCTAssertEqual(connection.lines.count, 1)
        XCTAssertTrue(connection.lines[0].hasPrefix("From the user: Pin 1: And the size. [From Vignette"), connection.lines[0])
    }

    func testACommentInASendThatFailedOrWasTakenBackGoesWithTheNextOne() {
        for takenBack in [true, false] {
            var timers: [@MainActor @Sendable () -> Void] = []
            let connection = CommentLineCatcher()
            let (deliveries, asked) = waiting(["@ which font is this?"], timers: { timers.append($0) }, connection)
            let comment = asked.comments[0].id
            deliveries.sendArrived = { $0 == "second" }
            deliveries.sendCarried([asked], on: file, request: "first", to: both[0])
            XCTAssertEqual(deliveries.shown(comment: comment, on: file)?.state, .sending)
            var changed = pin([Pin.Comment(id: comment, text: "@ which typeface is this?")], id: asked.id)
            deliveries.update(on: file, from: [asked], to: drawing([changed]), running: both, last: nil, onBar: claudeOnBar, grace: 3)
            let edited = changed
            changed.resolved = Pin.Resolution(agent: false, at: Date())
            deliveries.update(on: file, from: [edited], to: drawing([changed]), running: both, last: nil, onBar: claudeOnBar, grace: 3)
            if takenBack { deliveries.sendTakenBack("first") } else { deliveries.sendChanged("first", to: .failed, reason: "Closed") }
            for fire in timers { fire() }
            runTheMainQueue()
            XCTAssertTrue(connection.lines.isEmpty)
            XCTAssertEqual(deliveries.shown(comment: comment, on: file)?.reason, takenBack ? nil : "Closed")
            XCTAssertTrue(deliveries.isDraft(asked, on: file))
            XCTAssertTrue(deliveries.heard([asked], on: file, by: claude).isEmpty)
            deliveries.sendCarried([asked], on: file, request: "second", to: both[0])
            XCTAssertNil(deliveries.shown(comment: comment, on: file))
        }
    }

    func testACommentDeletedAfterItsSendWasPressedIsADraftWhenThatSendIsTakenBackAndTheDeletionUndone() {
        var timers: [@MainActor @Sendable () -> Void] = []
        let connection = CommentLineCatcher()
        let (deliveries, asked) = waiting(["@ which font is this?"], timers: { timers.append($0) }, connection)
        deliveries.sendCarried([asked], on: file, request: "r", to: both[0])
        deliveries.update(on: file, from: [asked], to: drawing([]), running: both, last: nil, onBar: claudeOnBar, grace: 3)
        deliveries.sendTakenBack("r")
        deliveries.update(on: file, from: [], to: drawing([asked]), running: both, last: nil, onBar: pickedOnBar, grace: 3)
        for fire in timers { fire() }
        runTheMainQueue()
        XCTAssertTrue(connection.lines.isEmpty)
    }

    func testOnlyATaggedCommentPostedAfterTheSendStillGoesWhenThatSendIsTakenBack() {
        var timers: [@MainActor @Sendable () -> Void] = []
        let connection = CommentLineCatcher()
        let (deliveries, asked) = waiting(["@ which font is this?"], timers: { timers.append($0) }, connection)
        deliveries.sendCarried([asked], on: file, request: "r", to: both[0])
        var latest = asked
        func change(_ edit: (inout Pin) -> Void) {
            let before = latest
            edit(&latest)
            deliveries.update(on: file, from: [before], to: drawing([latest]), running: both, last: nil, onBar: claudeOnBar, grace: 3)
        }
        change { $0.comments.append(Pin.Comment(text: "And the size")) }
        change { $0.comments.append(Pin.Comment(text: "@ is this a link?")) }
        deliveries.sendTakenBack("r")
        for fire in timers { fire() }
        runTheMainQueue()
        XCTAssertEqual(connection.lines.count, 1)
        XCTAssertTrue(connection.lines.first?.contains("is this a link?") == true)
        XCTAssertFalse(connection.lines.first?.contains("And the size") == true)
        XCTAssertEqual(deliveries.heard([latest], on: file, by: claude), [latest.comments[2].id])
    }

    func testWordsOnlyATakenBackSendCarriedDoNotMakeALaterSendRepeatTheComment() {
        var timers: [@MainActor @Sendable () -> Void] = []
        let connection = CommentLineCatcher()
        let (deliveries, asked) = waiting(["@ whcih font is this?"], timers: { timers.append($0) }, connection)
        let fixed = pin([Pin.Comment(id: asked.comments[0].id, text: "@ which font is this?")], id: asked.id)
        deliveries.sendCarried([asked], on: file, request: "r", to: both[0])
        deliveries.sendTakenBack("r")
        deliveries.update(on: file, from: [asked], to: drawing([fixed]), running: both, last: nil, onBar: claudeOnBar, grace: 0)
        runTheMainQueue()
        XCTAssertEqual(connection.lines.count, 1)
        XCTAssertEqual(deliveries.heard([fixed], on: file, by: claude), [asked.comments[0].id])
    }

    func testSendLeavesOutACommentWhoseOwnLineIsGoingNow() {
        let connection = CommentLineCatcher()
        let deliveries = deliveries(connection)
        let tagged = pin([Pin.Comment(text: "@ which font is this?")], id: UUID())
        deliveries.update(on: file, from: [], to: drawing([tagged]), running: both, last: nil, onBar: claudeOnBar, grace: 0)
        XCTAssertEqual(deliveries.shown(comment: tagged.comments[0].id, on: file)?.state, .sending)
        XCTAssertEqual(deliveries.heard([tagged], on: file, by: claude), [tagged.comments[0].id])
        runTheMainQueue()
    }
}
