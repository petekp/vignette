import AppKit
import ImageIO
import XCTest

@MainActor
final class AnnotationControllerPressTests: XCTestCase {
    private let folder = FileManager.default.temporaryDirectory.appendingPathComponent("vignette-presses-\(UUID().uuidString)")
    private var controller: AnnotationController?

    override func setUpWithError() throws {
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }

    override func tearDown() async throws {
        controller?.abandon()
        controller?.window?.orderOut(nil)
        try? FileManager.default.removeItem(at: folder)
    }

    func testEveryPressOverAnUntitledImageReachesTheEditorWhereAnEarlierTitleStood() throws {
        let room = try XCTUnwrap(NSScreen.main).visibleFrame
        let untitledFrame = room.insetBy(dx: room.width * 0.1, dy: room.height * 0.1)
        let titledFrame = NSRect(x: untitledFrame.minX + untitledFrame.width * 0.1, y: untitledFrame.minY + untitledFrame.height * 0.17,
                                 width: untitledFrame.width * 0.8, height: untitledFrame.height * 0.33)
        let controller = AnnotationController()
        self.controller = controller

        let pushed = try image(named: "Pushed.png")
        Agent.record(agent: "claude", origin: nil, on: pushed)
        Agent.record(title: AgentTitle.validated(title: "Checkout page", description: "The total under the cart").value, on: pushed)
        open(pushed, id: 1, in: titledFrame, room: room, with: controller)
        let window = try XCTUnwrap(controller.window)
        let titleStood = window.convertToScreen(controller.titleView.frame)
        controller.hide()

        open(try image(named: "Screenshot.png"), id: 2, in: untitledFrame, room: room, with: controller)
        XCTAssertFalse(titleStood.isEmpty, "the pushed image showed a title")
        XCTAssertTrue(untitledFrame.contains(titleStood), "the untitled frame covers where the title stood")

        let root = try XCTUnwrap(window.contentView)
        let missed = (points(over: untitledFrame, step: 20) + points(over: titleStood, step: 4)).compactMap { point -> String? in
            let inWindow = window.convertPoint(fromScreen: point)
            let hit = root.hitTest(root.superview?.convert(inWindow, from: nil) ?? inWindow)
            let reachesEditor = hit.map { $0 === controller.editor || $0.isDescendant(of: controller.editor) } ?? false
            return reachesEditor ? nil : "\(point) went to \(hit.map { String(describing: type(of: $0)) } ?? "nothing")"
        }
        XCTAssertEqual(missed.count, 0, "presses that missed the editor: \(missed.prefix(5).joined(separator: "; "))")
    }

    func testEscInAnUntouchedMessageFieldOrAPanelWithNoFieldTypedInClosesAPinsCommentsBeforeThePicture() throws {
        let room = try XCTUnwrap(NSScreen.main).visibleFrame
        let controller = AnnotationController()
        self.controller = controller
        var closed = 0
        controller.onClosed = { _, _ in closed += 1 }
        let url = try image(named: "Screenshot.png")
        open(url, id: 1, in: NSRect(x: room.midX - 400, y: room.midY - 200, width: 800, height: 400), room: room, with: controller)
        let picture = try XCTUnwrap(NSImage(contentsOf: url)?.cgImage(forProposedRect: nil, context: nil, hints: nil))

        let escKey = try XCTUnwrap(NSEvent.keyEvent(with: .keyDown, location: .zero, modifierFlags: [], timestamp: 0, windowNumber: 0, context: nil,
                                                    characters: "\u{1B}", charactersIgnoringModifiers: "\u{1B}", isARepeat: false, keyCode: 53))
        let escsInPanels = [controller.toolbar.panel, controller.toolbar.railPanel].map { panel in
            {
                panel.makeFirstResponder(nil)
                panel.sendEvent(escKey)
            }
        }
        for esc in [controller.toolbar.onClose, controller.decisionRail.onClose] + escsInPanels {
            closed = 0
            let pin = Pin(id: UUID(), number: 1, place: .point(CGPoint(x: 200, y: 100)), comments: [Pin.Comment(text: "First")])
            controller.editor.open(Drawing(key: url.path, pixels: PixelSize(width: 400, height: 200), pointScale: 1, marks: [], pins: [pin]),
                                   image: picture, picture: controller.editor.bounds, style: .standard, metrics: .standard, markStyle: .standard)
            controller.editor.handle(.composer(.openFirst))
            XCTAssertNotNil(controller.editor.pinUI.composer)
            let press = try XCTUnwrap(esc)
            press()
            XCTAssertNil(controller.editor.pinUI.composer)
            XCTAssertEqual(closed, 0, "the first Esc closes only the comments")
            press()
            XCTAssertEqual(closed, 1)
        }
    }

    private func open(_ url: URL, id: Int, in frame: NSRect, room: NSRect, with controller: AnnotationController) {
        let key = ScreenshotKey(asGiven: url)
        controller.prepare(Screenshot(key: key), opening: Opening(id: id, key: key), in: frame, room: room)
    }

    private func points(over rect: NSRect, step: CGFloat) -> [NSPoint] {
        let inner = rect.insetBy(dx: 1, dy: 1)
        return stride(from: inner.minX, through: inner.maxX, by: step).flatMap { x in
            stride(from: inner.minY, through: inner.maxY, by: step).map { y in NSPoint(x: x, y: y) }
        }
    }

    private func image(named name: String) throws -> URL {
        let url = folder.appendingPathComponent(name)
        guard let space = CGColorSpace(name: CGColorSpace.sRGB),
              let context = CGContext(data: nil, width: 400, height: 200, bitsPerComponent: 8, bytesPerRow: 0, space: space,
                                      bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue) else {
            throw CocoaError(.featureUnsupported)
        }
        context.setFillColor(CGColor(gray: 0.9, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 400, height: 200))
        guard let picture = context.makeImage(),
              let destination = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil) else {
            throw CocoaError(.fileWriteUnknown)
        }
        CGImageDestinationAddImage(destination, picture, nil)
        guard CGImageDestinationFinalize(destination) else { throw CocoaError(.fileWriteUnknown) }
        return url
    }
}
