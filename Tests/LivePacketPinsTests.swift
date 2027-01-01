import AppKit
import XCTest

@MainActor
final class LivePacketPinsTests: XCTestCase {
    private let style = UITweaks().markStyle
    private let window = CGRect(x: 100, y: 200, width: 400, height: 300)
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)

    private func pinned(_ number: Int, _ place: Pin.Place, _ words: String) -> Mark {
        var pin = LivePin(number: number, at: place, on: screen, markStyle: style)
        pin.words = words
        return Mark(pin, markStyle: style)
    }

    private func packet(alone: [LivePacket.Alone] = [], windows: [LivePacket.Shown] = []) throws -> LivePacket {
        let context = try XCTUnwrap(CGContext(data: nil, width: 800, height: 600, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        return LivePacket(frame: window, windowID: 7, app: "Google Chrome", title: "Postcard", location: nil, page: nil, lines: [], picture: Data(),
                          detail: nil, luminance: nil, capture: try XCTUnwrap(context.makeImage()), windows: windows, alone: alone,
                          subject: .window(7), shownRegions: nil)
    }

    private func json(_ message: String) throws -> [String: Any] {
        try XCTUnwrap(JSONSerialization.jsonObject(with: Data(message.utf8)) as? [String: Any])
    }

    func testAMessageGivesEachPinItsNumberPlaceAndWords() throws {
        let point = pinned(2, .point(CGPoint(x: 200, y: 350)), "Bolder")
        let area = pinned(4, .area(CGRect(x: 420, y: 230, width: 160, height: 60), tip: .bottomRight), "Too wide")
        let message = try json(packet().message(note: "", pins: [point, area], new: [area.id], freshPicture: true))
        XCTAssertNil(message["note"])
        let pins = try XCTUnwrap(message["pins"] as? [[String: Any]])
        XCTAssertEqual(pins.map { $0["n"] as? Int }, [2, 4])
        XCTAssertEqual(pins.map { $0["new"] as? Bool }, [false, true])
        XCTAssertEqual(pins.map { $0["words"] as? String }, ["Bolder", "Too wide"])
        XCTAssertEqual(pins[0]["at"] as? [Int], [250, 500])
        XCTAssertEqual(pins[1]["box"] as? [Int], [800, 100, 200, 200], "cut to the picture")
    }

    func testANewPinNoPictureShowsStillGoesWithItsWordsAndNoPlace() throws {
        let shown = pinned(1, .point(CGPoint(x: 200, y: 350)), "Bolder")
        let elsewhere = pinned(2, .point(CGPoint(x: 900, y: 350)), "Shorter"), earlier = pinned(3, .point(CGPoint(x: 950, y: 350)), "Wider")
        let onPanel = pinned(4, .point(CGPoint(x: 300, y: 350)), "Rename this")
        var packet = try packet()
        packet.onPanels = [onPanel.id]
        let new: Set = [shown.id, elsewhere.id, onPanel.id]
        let named = packet.named(in: [shown, elsewhere, earlier, onPanel], new: new)
        let pins = try XCTUnwrap(json(packet.message(note: "", pins: named, new: new, freshPicture: true))["pins"] as? [[String: Any]])
        XCTAssertEqual(pins.map { $0["words"] as? String }, ["Bolder", "Shorter", "Rename this"])
        XCTAssertEqual(pins.map { $0["at"] != nil }, [true, false, false])
        XCTAssertEqual(pins.map { $0["unseen"] as? Bool }, [nil, true, true])
        XCTAssertTrue(packet.sessionLine(pins: named).hasSuffix(" The picture does not show pin 2: Shorter. The picture does not show pin 4: Rename this."))
    }

    func testACardsPinsKeepTheirNumbersAndPlacesInTheCapturesPixels() throws {
        let point = pinned(2, .point(CGPoint(x: 200, y: 350)), "Bolder")
        let area = pinned(4, .area(CGRect(x: 420, y: 230, width: 160, height: 60), tip: .topLeft), "Too wide")
        let elsewhere = pinned(5, .point(CGPoint(x: 900, y: 350)), "Shorter")
        let pins = LivePacket.drawingPins([point, area, elsewhere], in: window, scale: 2)
        XCTAssertEqual(pins.map(\.number), [2, 4])
        XCTAssertEqual(pins.map(\.place), [.point(CGPoint(x: 200, y: 300)), .area(CGRect(x: 640, y: 60, width: 160, height: 120), tip: .topLeft)])
        XCTAssertEqual(pins.map { $0.comments.map(\.text) }, [["Bolder"], ["Too wide"]])
        XCTAssertTrue(pins.allSatisfy { $0.color == .person })
    }

    func testASessionsLineNamesThePinsItsPictureDoesNotShow() throws {
        let shown = pinned(1, .point(CGPoint(x: 200, y: 350)), "Bolder")
        let covered = pinned(2, .point(CGPoint(x: 300, y: 350)), "Move this\nup"), outside = pinned(3, .point(CGPoint(x: 900, y: 350)), "Shorter?")
        XCTAssertEqual(try packet().sessionLine(pins: [shown]), "Pinned with Vignette's live ink on Google Chrome, \"Postcard\".")
        let notes = LivePacket.Alone(window: 9, app: "Notes", title: "Groceries", picture: Data(), ink: [covered.id, outside.id],
                                     covered: [covered.id], outside: [outside.id], capture: try packet().capture, frame: window,
                                     drawn: [covered.id, outside.id])
        let windows = [LivePacket.Shown(app: "Google Chrome", title: "Postcard", frame: window), LivePacket.Shown(app: "Notes", title: "Groceries", frame: window)]
        XCTAssertEqual(try packet(alone: [notes], windows: windows).sessionLine(pins: [outside, covered, shown]),
                       "Pinned with Vignette's live ink on the screen, across Google Chrome \"Postcard\" and Notes \"Groceries\"."
                       + " The picture does not show pin 2, on Notes \"Groceries\": Move this up."
                       + " The picture does not show pin 3, on Notes \"Groceries\": Shorter?")
    }

    func testHerdrsWindowIsNotKeptToLookForAChange() throws {
        let ink = CGRect(x: 200, y: 300, width: 40, height: 40)
        var packet = try packet()
        XCTAssertNotNil(LiveNoteCards.before(packet, ink: ink))
        packet.appBundleID = HerdrFocus.bundleID
        XCTAssertNil(LiveNoteCards.before(packet, ink: ink))
    }

    func testATooltipIsInThePictureOfItsWindowAndNotInWhatTheWindowIsComparedWith() throws {
        func filled(_ color: NSColor, _ width: Int, _ height: Int) throws -> CGImage {
            let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                                  space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
            context.setFillColor(color.cgColor)
            context.fill(CGRect(x: 0, y: 0, width: width, height: height))
            return try XCTUnwrap(context.makeImage())
        }
        func isRed(_ image: CGImage, _ x: Int, _ y: Int) throws -> Bool {
            let color = try XCTUnwrap(NSBitmapImageRep(cgImage: image).colorAt(x: x, y: y))
            return color.redComponent > 0.9 && color.greenComponent < 0.1
        }
        let bare = try filled(.white, 800, 600), tooltip = try filled(.red, 200, 40)
        let shown = try XCTUnwrap(LivePacket.draw([(tooltip, CGRect(x: 450, y: 240, width: 100, height: 20))], over: bare, frame: window))
        XCTAssertEqual([shown.width, shown.height], [800, 600])
        XCTAssertTrue(try isRed(shown, 702, 82))
        XCTAssertTrue(try isRed(shown, 798, 118))
        XCTAssertFalse(try isRed(shown, 698, 100))
        XCTAssertFalse(try isRed(shown, 750, 78))
        XCTAssertFalse(try isRed(shown, 750, 122))

        let packet = LivePacket(frame: window, windowID: 7, app: "Safari", title: nil, location: nil, page: nil, lines: [], picture: Data(), detail: nil,
                                luminance: nil, capture: shown, bareWindow: bare, windows: [], alone: [], subject: .window(7), shownRegions: nil)
        let before = try XCTUnwrap(LiveNoteCards.before(packet, ink: CGRect(x: 460, y: 245, width: 20, height: 10)))
        let x = Int((470 - window.minX - before.region.minX) * 2), y = Int((250 - window.minY - before.region.minY) * 2)
        XCTAssertFalse(try isRed(before.picture, x, y))
    }

    func testAPointPinIsAskedAboutAtItsTipNotItsTeardrop() throws {
        let pin = pinned(1, .point(CGPoint(x: 200, y: 350)), "")
        let asked = try XCTUnwrap(pin.askedExtent())
        XCTAssertEqual(CGPoint(x: asked.midX, y: asked.midY), CGPoint(x: 200, y: 350))
        XCTAssertLessThan(asked.width, style.pin.side / 2)
        let area = CGRect(x: 420, y: 230, width: 160, height: 60)
        XCTAssertEqual(pinned(1, .area(area, tip: .topLeft), "").askedExtent(), area)
    }

    func testAPictureShowsEachPinWithItsOwnNumber() throws {
        let capture = try packet().capture
        let pin = pinned(3, .point(CGPoint(x: 300, y: 350)), "")
        let ui = UITweaks()
        let drawn = try XCTUnwrap(LivePacket.draw([pin], on: capture, frame: window, style: ui.textStyle, markStyle: style))
        let rep = NSBitmapImageRep(cgImage: drawn)
        let teardrop = try XCTUnwrap(pin.livePin).teardrop(style.pin).square
        let x = Int((teardrop.minX - window.minX) * 2 + 6), y = Int((teardrop.midY - window.minY) * 2)
        XCTAssertGreaterThan(try XCTUnwrap(rep.colorAt(x: x, y: y)).alphaComponent, 0.9)
        XCTAssertEqual(try XCTUnwrap(rep.colorAt(x: 40, y: 40)).alphaComponent, 0)
    }
}
