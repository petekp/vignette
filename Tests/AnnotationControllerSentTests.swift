import AppKit
import XCTest

@MainActor
final class AnnotationControllerSentTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vignette-sent-line-\(UUID().uuidString)")
    private var controller: AnnotationController!
    private var sent: [SentMessage] = []
    private var unsettled: String?
    private var stored: [String] = []
    private var kept: [String] = []

    override func setUp() async throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        controller = AnnotationController()
        controller.sends = AnnotationController.Sends(
            has: { [unowned self] _ in !sent.isEmpty },
            messages: { [unowned self] _ in sent },
            settle: { [unowned self] _, words in
                defer { unsettled = nil }
                return unsettled == words
            },
            keepSettled: { [unowned self] in kept.append(stored.last ?? "nothing stored") })
        controller.onMessage = { [unowned self] words, _, history in
            stored.append(words)
            XCTAssertFalse(history.undo.contains(where: \.isMessage))
        }
    }

    override func tearDown() async throws {
        controller.abandon()
        controller.window?.orderOut(nil)
        controller = nil
        try? FileManager.default.removeItem(at: folder)
    }

    func testAPictureWhoseWordsWereSentOpensWithAnEmptyFieldAndPuttingThemBackIsOneUndoStep() async throws {
        sent = [message("the box scrolls", typed: "the box\nscrolls"), message("older")]
        unsettled = "the box\nscrolls"
        controller.restoreDrawing = { empty, _ in
            let typing = HistoryStep.message(MessageStep(name: .typing, before: "", after: "the box\nscrolls"))
            return DrawingStore.Restored(drawing: empty, message: "the box\nscrolls", history: EditorHistory(undo: [typing]))
        }
        try open()
        XCTAssertEqual(controller.toolbar.model.message, "")
        XCTAssertEqual(controller.editor.history.undo.count, 0)
        XCTAssertFalse(controller.titleView.sentLine.visible, "the line waits for the landing")

        controller.showSentLineSoon()
        await until { self.controller.titleView.sentLine.visible }
        XCTAssertEqual(stored, [""])
        XCTAssertEqual(kept, [""], "the emptied field is on disk before the send's record says so")

        let line = controller.titleView.sentLine
        XCTAssertTrue(line.line.takesPress())
        line.line.onPress?()
        XCTAssertEqual(controller.toolbar.model.message, "the box\nscrolls")
        controller.toolbar.model.message = "Again:"
        controller.putBack(sent[1])
        XCTAssertEqual(controller.toolbar.model.message, "Again: older")
        controller.editor.undo(nil)
        XCTAssertEqual(controller.toolbar.model.message, "Again:")
    }

    func testASendThatArrivesUnderTheOpenPictureTakesItsWordsOutOfTheFieldUnlessTheyWereChanged() async throws {
        try open()
        controller.toolbar.model.message = "the box scrolls"
        sent = [message("the box scrolls")]
        unsettled = "the box scrolls"
        controller.sendArrived(key)
        await until { self.controller.toolbar.model.message.isEmpty }
        XCTAssertFalse(controller.toolbar.model.messageLeaves)

        for words in ["and the footer", "one more thing"] {
            controller.toolbar.model.message = words
            unsettled = words
            controller.sendArrived(key)
            XCTAssertTrue(controller.toolbar.model.messageLeaves)
            if words == "and the footer" { controller.toolbar.model.message = "and the footer too" }
            controller.finishLeaving()
            XCTAssertFalse(controller.toolbar.model.messageLeaves)
            XCTAssertEqual(controller.toolbar.model.message, words == "and the footer" ? "and the footer too" : "")
        }
    }

    func testWordsPutBackAreSpacedFromTheWordsAroundThem() {
        func put(_ range: NSRange, _ text: String) -> String { AnnotatorToolbar.spaced("sent", replacing: range, in: text) }
        XCTAssertEqual(put(NSRange(location: 0, length: 0), ""), "sent")
        XCTAssertEqual(put(NSRange(location: 3, length: 0), "one two"), " sent")
        XCTAssertEqual(put(NSRange(location: 4, length: 0), "one two"), "sent ")
        XCTAssertEqual(put(NSRange(location: 0, length: 7), "one two"), "sent")
        XCTAssertEqual(put(NSRange(location: 2, length: 0), "😀😀"), " sent ")
    }

    private var key: ScreenshotKey { ScreenshotKey(asGiven: folder.appendingPathComponent("Screenshot.png")) }

    private func message(_ words: String, typed: String? = nil) -> SentMessage {
        SentMessage(client: .claude, title: "Ledger", replied: false, at: Date(), words: words, typed: typed ?? words)
    }

    private func open() throws {
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: 400, pixelsHigh: 200, bitsPerSample: 8, samplesPerPixel: 4,
                                                 hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: key.url)
        let room = try XCTUnwrap(NSScreen.main).visibleFrame
        controller.prepare(Screenshot(key: key), opening: Opening(id: 1, key: key),
                           in: NSRect(x: room.midX - 400, y: room.midY - 200, width: 800, height: 400), room: room)
        controller.toolbar.model.begin(replyTo: AgentDestination(id: "s", name: "Ledger", address: .claudeSession("session-1")), carryingTarget: false)
    }

    private func until(_ condition: () -> Bool) async {
        for _ in 0..<200 where !condition() { try? await Task.sleep(nanoseconds: 10_000_000) }
        XCTAssertTrue(condition())
    }
}
