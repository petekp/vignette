import AppKit
import XCTest

@MainActor
final class EditorPinPopoverTests: XCTestCase {
    private let home = CGRect(x: 0, y: 0, width: 1000, height: 600)
    private let panned = CGRect(x: -900, y: 0, width: 1900, height: 1140)
    private var window: EditorWindow!
    private var view: EditorView!
    private var heard: [String] = []
    private let clear = PopoverOutline.standOff + MarkStyle.standard.pin.gelRingReach

    override func setUp() async throws {
        KeyWindows.begin()
        view = EditorView(pasteboard: NSPasteboard(name: NSPasteboard.Name("com.petepetrash.vignette.tests.\(UUID().uuidString)")))
        window = EditorWindow(contentRect: NSRect(x: 100, y: 100, width: 1000, height: 600), styleMask: .borderless, backing: .buffered, defer: false)
        window.isReleasedWhenClosed = false
        window.contentView = view
        window.makeKey()
        heard = []
        view.onClose = { [unowned self] in heard.append("close") }
        view.takesTyping = { [unowned self] event, _ in view.hiddenPopoverTakes(event) }
        view.pinUI.onReveal = { [unowned self] _ in view.pictureRect = home }
    }

    override func tearDown() async throws {
        _ = view.park()
        window.close()
        KeyWindows.end()
    }

    private func openPin(comments: [String], at point: CGPoint = CGPoint(x: 200, y: 300)) throws -> PinPopover {
        let pin = Pin(id: UUID(), number: comments.isEmpty ? 0 : 1, place: .point(point), comments: comments.map { Pin.Comment(text: $0) })
        let context = try XCTUnwrap(CGContext(data: nil, width: 100, height: 60, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        view.open(Drawing(key: "/tmp/Screenshot test.png", pixels: PixelSize(width: 1000, height: 600), pointScale: 1, marks: [], pins: [pin]),
                  image: try XCTUnwrap(context.makeImage()), picture: home, style: .standard, metrics: .standard, markStyle: .standard)
        view.openInView(pin.id)
        return try XCTUnwrap(view.pinUI.composer)
    }

    private func type(_ words: String, in popover: PinPopover) throws {
        let editor = try XCTUnwrap(popover.field.currentEditor() as? NSTextView)
        editor.insertText(words, replacementRange: NSRange(location: NSNotFound, length: 0))
    }

    private func key(_ characters: String, _ code: UInt16, _ flags: NSEvent.ModifierFlags = []) throws {
        let event = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: flags, timestamp: 0, windowNumber: window.windowNumber,
                                                   context: nil, characters: characters, charactersIgnoringModifiers: characters, isARepeat: false, keyCode: code))
        window.sendEvent(event)
    }

    private var comments: [String] { view.core.drawing.pins.flatMap { $0.comments.map(\.text) } }

    func testAParkedEditorKeepsTheOpenPinAsItWasForTheFlightHome() throws {
        let popover = try openPin(comments: ["First"])
        XCTAssertEqual(view.pinUI.pins.shown?.outlined.map(\.id), [popover.pin])
        _ = view.park()
        view.pictureRect = panned
        let parked = try XCTUnwrap(view.pinUI.pins.shown)
        XCTAssertEqual(parked.outlined.map(\.id), [popover.pin])
        XCTAssertEqual(parked.placement.front, [popover.pin])
        XCTAssertEqual(parked.placement.side * parked.transform.a, MarkStyle.standard.pin.side, accuracy: 0.001)
    }

    func testAccessibilityFindsAPinWhereItIsDrawn() throws {
        let popover = try openPin(comments: ["First"], at: CGPoint(x: 200, y: 120))
        let drop = try XCTUnwrap(view.core.pinPlacement.drops.first { $0.id == popover.pin })
        let drawn = window.convertToScreen(view.convert(drop.square.applying(view.toView), to: nil))
        let element = try XCTUnwrap(view.accessibilityChildren()?.compactMap { $0 as? PinElement }.first)
        XCTAssertEqual(element.accessibilityFrame().midX, drawn.midX, accuracy: 0.5)
        XCTAssertEqual(element.accessibilityFrame().midY, drawn.midY, accuracy: 0.5)
        XCTAssertGreaterThan(abs(drawn.midY - window.frame.midY), drawn.height)
    }

    func testTheWorkingAndTheResolvedRowMakeTheCommentTallerWithItsArrowOnItsPin() throws {
        Settings.shared.update { $0.ui.motion = 0 }
        defer { Settings.shared.update { $0.ui.motion = 1 } }
        let popover = try openPin(comments: ["First"])
        func height() -> CGFloat { popover.window.panel.bodyOnScreen?.height ?? 0 }
        func assertOnItsPin(_ named: String) throws {
            let drop = try XCTUnwrap(view.core.pinPlacement.drops.first { $0.id == popover.pin })
            let teardrop = window.convertToScreen(view.convert(drop.square.applying(view.toView), to: nil)), panel = popover.window.panel.frame
            XCTAssertEqual(try XCTUnwrap(popover.window.panel.drawn).tip.x, teardrop.maxX + clear, accuracy: 1, named)
            XCTAssertTrue(panel.minY < teardrop.midY && teardrop.midY < panel.maxY, named)
        }
        let plain = height()
        try assertOnItsPin("plain")
        view.pinUI.live = { _ in PinLiveComments(working: .claude) }
        view.refreshLiveComments()
        XCTAssertGreaterThan(height(), plain)
        try assertOnItsPin("working")
        view.pinUI.live = nil
        view.refreshLiveComments()
        XCTAssertEqual(height(), plain)
        view.handle(.composer(.resolve))
        XCTAssertGreaterThan(height(), plain)
        try assertOnItsPin("resolved")
    }

    func testACommentThatChangesSidesLeavesFromWhereItsPinIsNow() throws {
        var block: NSRect?
        view.pinUI.neighbours = { block.map { [$0] } ?? [] }
        Settings.shared.update { $0.ui.motion = 0 }
        defer { Settings.shared.update { $0.ui.motion = 1 } }
        let popover = try openPin(comments: ["First"])
        Settings.shared.update { $0.ui.motion = 1 }
        try XCTSkipIf(Settings.shared.motionScale == 0, "Reduce Motion is on, so the comment changes sides at once")
        func teardrop() throws -> NSRect {
            let drop = try XCTUnwrap(view.core.pinPlacement.drops.first { $0.id == popover.pin })
            return window.convertToScreen(view.convert(drop.square.applying(view.toView), to: nil))
        }
        XCTAssertEqual(try XCTUnwrap(popover.window.panel.drawn).tip.x, try teardrop().maxX + clear, accuracy: 1)
        block = NSRect(x: try teardrop().maxX + 60, y: -2000, width: 4000, height: 6000)
        view.pictureRect = home.offsetBy(dx: 40, dy: 0)
        XCTAssertEqual(try XCTUnwrap(popover.window.panel.drawn).tip.x, try teardrop().maxX + clear, accuracy: 1)
    }

    func testAnUnsentReplyComesBackWithItsPinAndNoKeyReachesItWhileItIsOutOfView() throws {
        let popover = try openPin(comments: ["First"])
        try type("Half a rep", in: popover)
        XCTAssertTrue(popover.window.panel.isKeyWindow, "the comment has the keys")

        view.pictureRect = panned
        XCTAssertTrue(popover.window.isAway)
        XCTAssertFalse(popover.window.panel.canBecomeKey)
        XCTAssertEqual(comments, ["First"])

        view.pictureRect = home
        XCTAssertFalse(popover.window.isAway)
        XCTAssertEqual(popover.field.words, "Half a rep")
        XCTAssertNotNil(popover.field.currentEditor(), "typing goes on")
        try type("ly", in: popover)
        XCTAssertEqual(popover.field.words, "Half a reply")
    }

    func testAKeyMeantForAHiddenReplyBringsItBackAndIsTyped() throws {
        let popover = try openPin(comments: ["First"])
        try type("Half", in: popover)
        view.pictureRect = panned
        try key("y", 16)
        XCTAssertFalse(popover.window.isAway)
        XCTAssertEqual(popover.field.words, "Halfy")
        view.pictureRect = panned
        try key("\r", 36, .shift)
        XCTAssertEqual(popover.field.words, "Halfy\n")
        XCTAssertEqual(comments, ["First"])
    }

    func testAKeyPressedBeforeTheHiddenReplyIsBackWaitsForIt() throws {
        let popover = try openPin(comments: ["First"])
        view.pinUI.onReveal = { _ in }
        view.pictureRect = panned
        try key("y", 16)
        try key("\r", 36)
        XCTAssertTrue(popover.window.isAway)
        XCTAssertEqual(popover.field.words, "")
        view.pictureRect = home
        XCTAssertEqual(popover.field.words, "y")
        XCTAssertEqual(comments, ["First"])
    }

    func testReturnAndEscapeOnlyBringBackAHiddenReplyWithUnsentWords() throws {
        for (characters, code, flags) in [("\r", 36, []), ("\r", 36, .command), ("\u{1b}", 53, [])] as [(String, UInt16, NSEvent.ModifierFlags)] {
            let popover = try openPin(comments: ["First"])
            try type("Half", in: popover)
            view.pictureRect = panned
            try key(characters, code, flags)
            XCTAssertFalse(popover.window.isAway)
            XCTAssertEqual(popover.field.words, "Half")
            XCTAssertEqual(comments, ["First"])
            XCTAssertEqual(heard, [])
            _ = view.park()
        }
    }

    func testEscapeClosesAHiddenCommentWithNothingUnsentAndNotTheEditor() throws {
        _ = try openPin(comments: ["First"])
        view.pictureRect = panned
        try key("\u{1b}", 53)
        XCTAssertNil(view.pinUI.composer)
        XCTAssertEqual(view.pictureRect, panned)
        XCTAssertEqual(heard, [])
    }

    func testOnceAnotherWindowHasTakenTheKeysLettersAreThePicturesAgain() throws {
        let popover = try openPin(comments: ["First"])
        try type("Half", in: popover)
        view.pictureRect = panned
        let messageField = EditorWindow()
        messageField.makeKey()
        window.makeKey()
        try key("r", 15)
        XCTAssertTrue(popover.window.isAway)
        XCTAssertEqual(view.core.tool, .rectangle)
        view.pictureRect = home
        XCTAssertEqual(popover.field.words, "Half")
        XCTAssertFalse(popover.window.panel.isKeyWindow)
    }

    func testReturnBringsBackAHiddenReplyThePersonHadLeft() throws {
        let popover = try openPin(comments: ["First"])
        try type("Half", in: popover)
        window.makeKey()
        view.pictureRect = panned
        try key("\r", 36)
        XCTAssertFalse(popover.window.isAway)
        XCTAssertEqual(comments, ["First"])
        XCTAssertFalse(popover.window.panel.isKeyWindow, "typing goes on only where the person was typing")
    }

    func testAKeyThatWouldPostOrDeleteAHiddenReplyThePersonHadLeftOnlyBringsItBack() throws {
        for (characters, code, flags) in [("\u{7f}", 51, []), ("z", 6, .command), ("x", 7, .command)] as [(String, UInt16, NSEvent.ModifierFlags)] {
            let popover = try openPin(comments: ["First"])
            try type("Half", in: popover)
            window.makeKey()
            view.pictureRect = panned
            try key(characters, code, flags)
            XCTAssertFalse(popover.window.isAway)
            XCTAssertEqual(popover.field.words, "Half")
            XCTAssertEqual(comments, ["First"])
            _ = view.park()
        }
    }

    func testOpeningThePinOfAHiddenReplyAgainBringsItBackWithItsWordsAndTheKeys() throws {
        let popover = try openPin(comments: ["First"])
        try type("Half", in: popover)
        window.makeKey()
        for open in [{ self.view.openInView(popover.pin) }, { try? self.key("\r", 36, .shift) }] as [() -> Void] {
            window.makeKey()
            view.pictureRect = panned
            open()
            runTheMainQueue()
            XCTAssertFalse(popover.window.isAway)
            XCTAssertEqual(popover.field.words, "Half")
            XCTAssertTrue(popover.window.panel.isKeyWindow)
        }
        XCTAssertEqual(comments, ["First"])
    }

    func testDeletingAPinPostsItsUnsentReplySoUndoBringsItBack() throws {
        let popover = try openPin(comments: ["First"])
        try type("Half", in: popover)
        window.makeKey()
        try key("\u{7f}", 51)
        XCTAssertEqual(comments, [])
        try key("z", 6, .command)
        XCTAssertEqual(comments, ["First", "Half"])
    }

    func testAWordStillBeingComposedIsPostedAsTheCommentCloses() throws {
        let popover = try openPin(comments: ["First"])
        try type("Half ", in: popover)
        let editor = try XCTUnwrap(popover.field.currentEditor() as? NSTextView)
        editor.setMarkedText("ka", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        XCTAssertEqual(view.park()?.pins.first?.comments.map(\.text), ["First", "Half ka"])
    }

    func testKeysWaitingForAHiddenReplyAreKeptWhenItClosesOrComesBackWithoutTheKeys() throws {
        view.pinUI.onReveal = { _ in }
        var popover = try openPin(comments: ["First"])
        try type("Half", in: popover)
        view.pictureRect = panned
        try key("y", 16)
        try key("\u{7f}", 51)
        try key("o", 31)
        XCTAssertEqual(view.park()?.pins.first?.comments.map(\.text), ["First", "Halfo"])

        popover = try openPin(comments: ["First"])
        try type("Half", in: popover)
        view.pictureRect = panned
        try key("y", 16)
        let messageField = EditorWindow()
        messageField.makeKey()
        view.pictureRect = home
        XCTAssertTrue(messageField.isKeyWindow)
        XCTAssertEqual(popover.field.words, "Halfy")
    }

    func testAWordStillBeingComposedIsPostedOnceByThePostButton() throws {
        let popover = try openPin(comments: ["First"])
        try type("Half ", in: popover)
        let editor = try XCTUnwrap(popover.field.currentEditor() as? NSTextView)
        editor.setMarkedText("ka", selectedRange: NSRange(location: 2, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        popover.post.performClick(nil)
        XCTAssertEqual(comments, ["First", "Half ka"])
        XCTAssertEqual(popover.field.words, "")
        XCTAssertEqual(view.park()?.pins.first?.comments.map(\.text), ["First", "Half ka"])
    }

    func testEditingAnotherCommentWhilePartOfANameIsComposedPostsTheWordsAndTakesTheOtherComments() throws {
        view.pinUI.live = { _ in PinLiveComments(session: TagSession(address: .claudeSession("a"))) }
        let popover = try openPin(comments: ["Ok"])
        try type("Ask @", in: popover)
        let editor = try XCTUnwrap(popover.field.currentEditor() as? NSTextView)
        editor.setMarkedText("c", selectedRange: NSRange(location: 1, length: 0), replacementRange: NSRange(location: NSNotFound, length: 0))
        view.handle(.composer(.edit(0)))
        XCTAssertEqual(comments, ["Ok", "Ask @c"])
        XCTAssertEqual(popover.field.words, "Ok")
        try type("ay", in: popover)
        XCTAssertEqual(view.park()?.pins.first?.comments.map(\.text), ["Okay", "Ask @c"])
    }

    func testKeysWaitingForAHiddenReplyArePostedOnceWhenItsPinIsResolvedFirst() throws {
        view.pinUI.onReveal = { _ in }
        let popover = try openPin(comments: ["First"])
        try type("Half", in: popover)
        view.pictureRect = panned
        try key("y", 16)
        view.handle(.composer(.resolve))
        view.pictureRect = home
        let pin = try XCTUnwrap(view.park()?.pins.first)
        XCTAssertEqual(pin.comments.map(\.text), ["First", "Halfy"])
        XCTAssertTrue(pin.isResolved)
    }

    func testOpeningThePinOfAHiddenCommentBeingEditedBringsItBackForANewOne() throws {
        let popover = try openPin(comments: ["First"])
        view.handle(.composer(.edit(0)))
        XCTAssertEqual(popover.field.words, "First")
        window.makeKey()
        view.pictureRect = panned
        try key("\r", 36, .shift)
        runTheMainQueue()
        XCTAssertFalse(popover.window.isAway)
        XCTAssertTrue(popover.window.panel.isKeyWindow)
        XCTAssertEqual(popover.field.words, "")
        XCTAssertEqual(comments, ["First"])
    }

    func testUndoFromTheMenuOnlyBringsBackAHiddenReplyWithUnsentWords() throws {
        let popover = try openPin(comments: ["First"])
        try type("Half", in: popover)
        view.pictureRect = panned
        view.undo(nil)
        XCTAssertFalse(popover.window.isAway)
        XCTAssertEqual(popover.field.words, "Half")
        XCTAssertEqual(comments, ["First"])
    }

    func testUndoStillTakesBackTypedWordsOnceAHiddenReplyIsBack() throws {
        let popover = try openPin(comments: ["First"])
        try type("Half", in: popover)
        view.pictureRect = panned
        view.pictureRect = home
        let editor = try XCTUnwrap(popover.field.currentEditor() as? NSTextView)
        XCTAssertEqual(editor.undoManager?.canUndo, true)
        editor.undoManager?.undo()
        XCTAssertEqual(popover.field.words, "")
    }

    func testClosingAHiddenCommentPostsItsWords() throws {
        let popover = try openPin(comments: ["First"])
        try type("Whole reply", in: popover)
        view.pictureRect = panned
        let parked = view.park()
        XCTAssertEqual(parked?.pins.first?.comments.map(\.text), ["First", "Whole reply"])
    }

    func testADoublePressOnAPinLeavesTheKeysInItsCommentsField() throws {
        let id = try openPin(comments: ["First"]).pin
        view.handle(.composer(.close))
        let body = try XCTUnwrap(view.core.pinPlacement.drops.first { $0.id == id }).square
        let pointer = EditorCore.Pointer(location: CGPoint(x: body.midX, y: body.midY), modifiers: [], time: 0)
        func press(clickCount: Int) {
            window.makeKey()
            view.handle(.pointerPressed(pointer, clickCount: clickCount))
            view.handle(.pointerReleased(pointer))
        }
        press(clickCount: 1)
        let popover = try XCTUnwrap(view.pinUI.composer)
        try type("Ha", in: popover)
        press(clickCount: 2)
        XCTAssertTrue(view.pinUI.composer === popover)
        XCTAssertTrue(popover.window.panel.isKeyWindow)
        try type("lf", in: popover)
        XCTAssertEqual(popover.field.words, "Half")
    }

    func testAChosenPinOutOfViewComesIntoViewWithItsComment() throws {
        let popover = try openPin(comments: ["First"])
        view.pictureRect = panned
        view.handle(.composer(.close))
        view.handle(.composer(.open(popover.pin)))
        XCTAssertEqual(view.pinUI.composer?.window.isAway, true)
        runTheMainQueue()
        XCTAssertEqual(view.pinUI.composer?.window.isAway, false)
    }
}

private final class EditorWindow: NSWindow {
    override var canBecomeKey: Bool { true }
}

@MainActor
private enum KeyWindows {
    private static weak var current: NSWindow?
    private static var replaced: [(Method, IMP)] = []

    static func begin() {
        let isKey: @convention(block) (NSWindow) -> Bool = { window in MainActor.assumeIsolated { window === current } }
        let makeKey: @convention(block) (NSWindow) -> Void = { window in
            MainActor.assumeIsolated {
                guard window.canBecomeKey, window !== current else { return }
                current = window
                NotificationCenter.default.post(name: NSWindow.didBecomeKeyNotification, object: window)
            }
        }
        replace(#selector(getter: NSWindow.isKeyWindow), with: isKey)
        replace(#selector(NSWindow.makeKey), with: makeKey)
    }

    static func end() {
        for (method, original) in replaced { method_setImplementation(method, original) }
        replaced = []
        current = nil
    }

    private static func replace(_ selector: Selector, with block: Any) {
        guard let method = class_getInstanceMethod(NSWindow.self, selector) else { return XCTFail("NSWindow has no \(selector)") }
        replaced.append((method, method_setImplementation(method, imp_implementationWithBlock(block))))
    }
}
