import AppKit
import XCTest

final class LiveScreenshotPickTests: XCTestCase {
    @MainActor
    func testAWindowScreenshotPassesOverTheWindowsThatHoldPins() throws {
        let screen = try XCTUnwrap(NSScreen.screens.first)
        let surface = LiveInkOverlay(screen: screen, display: CGMainDisplayID())
        let veil = LiveVeilPanel(screen: screen)
        let overlay = WindowOverlay(target: 1)
        defer { [surface, veil, overlay].forEach { $0.close() } }
        for window in [surface, veil, overlay] {
            XCTAssertTrue(window.isPassedOverInWindowScreenshots, "\(type(of: window))")
        }
        surface.setInking(true)
        surface.setInking(false)
        XCTAssertTrue(surface.isPassedOverInWindowScreenshots)
    }

    @MainActor
    func testAWindowScreenshotPassesOverAPopoverEachTimeAppKitShowsIt() throws {
        let host = NSPanel(contentRect: CGRect(x: 200, y: 200, width: 300, height: 200), styleMask: [.borderless, .nonactivatingPanel],
                           backing: .buffered, defer: false)
        host.isReleasedWhenClosed = false
        host.orderFrontRegardless()
        defer { host.close() }
        let view = try XCTUnwrap(host.contentView)
        let hanging = HangingPopover()
        hanging.popover.animates = false
        hanging.popover.contentViewController = NSViewController()
        hanging.popover.contentViewController?.view = NSView(frame: CGRect(x: 0, y: 0, width: 80, height: 30))
        for edge in [PopoverPlace.Edge.below, .above] {
            let place = PopoverPlace(at: .zero, edge: edge, body: .zero, foot: .zero)
            hanging.hang(from: view, at: CGRect(x: 100, y: 100, width: 10, height: 10), place: place, animated: false)
            XCTAssertTrue(try XCTUnwrap(hanging.window).isPassedOverInWindowScreenshots, "\(edge)")
        }
        hanging.popover.close()
        hanging.hang(from: view, at: CGRect(x: 100, y: 100, width: 10, height: 10),
                     place: PopoverPlace(at: .zero, edge: .above, body: .zero, foot: .zero), animated: false)
        XCTAssertTrue(try XCTUnwrap(hanging.window).isPassedOverInWindowScreenshots)
        hanging.popover.close()
    }

    @MainActor
    func testAWindowScreenshotPassesOverAnAnswersButtons() {
        let reply = ReplyPopover(host: NSView())
        let close = LiveDismissButton(at: CGPoint(x: 200, y: 200), over: reply)
        let actions = LiveAnswerActions([], answerer: "Claude", at: CGPoint(x: 200, y: 200), width: 240, over: reply, draft: "")
        defer { [close, actions].forEach { $0.close() } }
        XCTAssertTrue(close.isPassedOverInWindowScreenshots)
        XCTAssertTrue(actions.isPassedOverInWindowScreenshots)
    }
}

extension NSWindow {
    var isPassedOverInWindowScreenshots: Bool {
        typealias MainConnection = @convention(c) () -> Int32
        typealias CopyProperty = @convention(c) (Int32, CGWindowID, CFString, UnsafeMutablePointer<Unmanaged<CFTypeRef>?>) -> Int32
        let here = UnsafeMutableRawPointer(bitPattern: -2)
        guard windowNumber > 0, let connection = dlsym(here, "CGSMainConnectionID"), let copy = dlsym(here, "CGSCopyWindowProperty") else { return false }
        var value: Unmanaged<CFTypeRef>?
        let error = unsafeBitCast(copy, to: CopyProperty.self)(unsafeBitCast(connection, to: MainConnection.self)(), CGWindowID(windowNumber),
                                                               "IgnoreForScreencaptureWindowSelection" as CFString, &value)
        return error == 0 && value?.takeRetainedValue() === kCFBooleanTrue
    }
}
