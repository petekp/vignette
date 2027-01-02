import AppKit
import XCTest

@MainActor
class LiveInkWaitingCase: LiveInkListeningCase {
    struct Window {
        var id: CGWindowID
        let pid: pid_t
        let app: String
        var frame: CGRect
        var level = 0
        var isOnScreen = true

        var entry: [String: Any] {
            [kCGWindowNumber as String: id, kCGWindowOwnerPID as String: pid, kCGWindowOwnerName as String: app, kCGWindowLayer as String: level,
             kCGWindowIsOnscreen as String: isOnScreen, kCGWindowBounds as String: frame.dictionaryRepresentation]
        }
    }

    var page = Window(id: .max - 1, pid: .max - 1, app: "Safari", frame: .zero)
    var article = Window(id: .max - 2, pid: .max - 2, app: "Preview", frame: .zero)
    var inFront: [Window] = []
    var frontApp: pid_t?
    var mayInk = true
    var counts: [Int] = []

    override func setUp() async throws {
        try await super.setUp()
        let screen = StateReport.flipped(try XCTUnwrap(NSScreen.main, "a window needs a screen").visibleFrame)
        try XCTSkipIf(screen.width < 900 || screen.height < 500)
        page.frame = CGRect(x: screen.minX + 20, y: screen.minY + 20, width: 400, height: 300)
        article.frame = page.frame.offsetBy(dx: 450, dy: 0)
    }

    override func tearDown() async throws {
        liveInk.setOn(false)
        liveInk.windows.removeAll()
        liveInk.waiting.end()
        liveInk.waiting.notice?.close(after: 0)
        try await super.tearDown()
    }

    func write(_ words: String) throws -> LiveNotePopover {
        let note = openNote(on: a, mayInk: { [weak self] in self?.mayInk ?? true })
        liveInk.isInking = false
        liveInk.chord = ModifierChord([.control, .option], tag: "test", name: "the chord") { _ in }
        liveInk.waiting.onCount = { [weak self] in self.map { $0.counts.append($0.liveInk.waiting.pins.count) } }
        liveInk.waiting.frontApp = { [weak self] in self?.frontApp }
        liveInk.waiting.activations = NotificationCenter()
        liveInk.windows.reader = WindowReader(onScreen: { [weak self] in self?.listed.filter(\.isOnScreen).map(\.entry) ?? [] },
                                              describe: { [weak self] ids in self?.listed.filter { ids.contains($0.id) }.map(\.entry) ?? [] })
        pin(a, number: 1, to: page)
        try type(words, in: note)
        return note
    }

    func goOnWriting(_ words: String, in note: LiveNotePopover) throws {
        pin(b, number: 2, to: article)
        liveInk.pins.place(b)
        liveInk.openField(on: b)
        try type(words, in: note)
    }

    func pin(_ id: Mark.ID, number: Int, to window: Window) {
        let style = UITweaks().markStyle, area = CGRect(x: 60, y: 60, width: 120, height: 80).offsetBy(dx: window.frame.minX, dy: window.frame.minY)
        let pin = LivePin(number: number, at: .area(area, tip: .bottomRight), on: window.frame, markStyle: style)
        liveInk.windows.pin(Mark(id: id, pin, markStyle: style), to: LiveWindows.Target(id: window.id, pid: window.pid, app: window.app, frame: window.frame))
        liveInk.showMarks()
    }

    var listed: [Window] {
        inFront + [page, article].flatMap { window in
            let overlay = liveInk.windows.windows[window.id].map {
                Window(id: CGWindowID($0.overlay.windowNumber), pid: ProcessInfo.processInfo.processIdentifier, app: "", frame: window.frame, isOnScreen: window.isOnScreen)
            }
            return [overlay, window].compactMap { $0 }
        }
    }

    func cover(_ app: String = "Notes", pid: pid_t = .max - 3, level: Int = 0) {
        inFront = [Window(id: .max - 3, pid: pid, app: app, frame: page.frame.insetBy(dx: -10, dy: -10), level: level)]
        look()
    }

    func uncover() {
        inFront = []
        look()
    }

    func look() {
        liveInk.windows.lastCoverLook = 0
        liveInk.windows.look()
    }

    func comeForward(_ pid: pid_t) {
        frontApp = pid
        for center in [NSWorkspace.shared.notificationCenter, liveInk.waiting.activations] {
            center.post(name: NSWorkspace.didActivateApplicationNotification, object: nil)
        }
        look()
    }

    func waitForField(on id: Mark.ID) {
        runTheMainQueue(within: 3) { self.liveInk.pins.open == id }
        XCTAssertEqual(liveInk.pins.open, id)
    }
}
