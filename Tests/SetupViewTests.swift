import SwiftUI
import XCTest

@MainActor
final class SetupViewTests: XCTestCase {
    private var window: NSWindow?

    override func tearDown() async throws {
        window?.contentView = nil
        window = nil
    }

    private func open(_ model: SetupModel) -> SetupView {
        let view = SetupView(model: model)
        let window = NSWindow(contentRect: view.frame, styleMask: [.titled, .fullSizeContentView], backing: .buffered, defer: true)
        window.isReleasedWhenClosed = false
        window.contentView = view
        view.layoutSubtreeIfNeeded()
        self.window = window
        wait(0.2)
        return view
    }

    private func wait(_ seconds: Double) { RunLoop.main.run(until: Date(timeIntervalSinceNow: seconds)) }

    private func pressReturn() throws -> Bool {
        let window = try XCTUnwrap(window)
        let key = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0,
                                                 windowNumber: window.windowNumber, context: nil, characters: "\r",
                                                 charactersIgnoringModifiers: "\r", isARepeat: false, keyCode: 36))
        return window.performKeyEquivalent(with: key)
    }

    private func conditions(folder: FolderAccess) -> SetupConditions {
        SetupConditions(trusted: true, screenRecording: true, pickerQuestion: .answered, protectedArea: "your Desktop", folder: folder,
                        hasScreenshots: true, saveTarget: "file", menuBarIconVisible: true)
    }

    func testReturnOnTheLiveInkPageUsesLiveInkThoughAnotherPageStillAsksForTheFolder() throws {
        var asked = 0
        var callbacks = SetupWindowController.Callbacks()
        callbacks.conditions = { self.conditions(folder: .ask) }
        callbacks.askFolder = { asked += 1 }
        let model = SetupModel(callbacks: callbacks, scope: .whole, start: .liveInk)
        _ = open(model)
        XCTAssertTrue(try pressReturn())
        wait(0.2)
        XCTAssertEqual(asked, 0)
        XCTAssertEqual(model.page, .liveInkSetup)
    }

    func testReturnOnTheWelcomePageAllowsTheFolderFirst() throws {
        var folder = FolderAccess.ask
        var callbacks = SetupWindowController.Callbacks()
        callbacks.conditions = { self.conditions(folder: folder) }
        callbacks.askFolder = { folder = .granted }
        let model = SetupModel(callbacks: callbacks, scope: .whole, start: .welcome)
        _ = open(model)
        XCTAssertTrue(try pressReturn())
        wait(0.2)
        XCTAssertEqual(folder, .granted)
        XCTAssertEqual(model.page, .welcome)
        XCTAssertTrue(try pressReturn())
        wait(0.2)
        XCTAssertEqual(model.page, .shortcut)
    }

    func testMovingOnWithoutAllowStillAsksForTheFolder() {
        var folder = FolderAccess.ask
        var callbacks = SetupWindowController.Callbacks()
        callbacks.conditions = { self.conditions(folder: folder) }
        callbacks.askFolder = { folder = .waiting }
        let model = SetupModel(callbacks: callbacks, scope: .whole, start: .welcome)
        _ = open(model)
        model.next()
        wait(2)
        XCTAssertEqual(model.page, .shortcut)
        XCTAssertEqual(folder, .waiting)
    }

    func testUseLiveInkIsKeptWhenSetupClosesDuringTheSlide() {
        var chosen: [Bool] = []
        var callbacks = SetupWindowController.Callbacks()
        callbacks.choseLiveInk = { chosen.append($0) }
        let model = SetupModel(callbacks: callbacks, scope: .whole, start: .liveInk)
        model.useLiveInk(true)
        model.applyLiveInkChoice()
        XCTAssertEqual(chosen, [true])
        wait(1.5)
        XCTAssertEqual(chosen, [true])
    }
}
