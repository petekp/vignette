import AppKit
import XCTest

@MainActor
final class PinDrawingTests: XCTestCase {
    var dir: URL!
    private var drawings: Drawings!

    override func setUp() async throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("vignette-pin-drawings-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        drawings = Drawings(store: DrawingStore(directory: dir.appendingPathComponent("drawings")))
    }

    override func tearDown() async throws {
        try? FileManager.default.removeItem(at: dir)
    }

    func pinned(_ name: String = "Pinned", width: Int = 300, height: Int = 200,
                        pins: [Pin] = [Pin(id: UUID(), number: 1, place: .point(CGPoint(x: 100, y: 150)), comments: [Pin.Comment(text: "Too tight")])])
        throws -> (shot: URL, drawing: Drawing) {
        let made = try writeTestImage(width: width, height: height, space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)), in: dir) { _, _ in (0, 0, 255) }
        let shot = dir.appendingPathComponent("\(name).png")
        try FileManager.default.moveItem(at: made, to: shot)
        return (shot, Drawing(key: shot.path, pixels: PixelSize(width: width, height: height), pointScale: 1, marks: [], pins: pins,
                              nextPin: (pins.map(\.number).max() ?? 0) + 1))
    }

    func pin(_ number: Int, _ place: Pin.Place, _ text: String = "Too tight") -> Pin {
        Pin(id: UUID(), number: number, place: place, comments: [Pin.Comment(text: text)])
    }

    private func colour(_ image: NSBitmapImageRep, at point: CGPoint, is test: (CGFloat, CGFloat, CGFloat) -> Bool) -> Bool {
        guard let color = image.colorAt(x: Int(point.x), y: Int(point.y))?.usingColorSpace(.sRGB) else { return false }
        return test(color.redComponent, color.greenComponent, color.blueComponent)
    }

    func isBlue(_ image: NSBitmapImageRep, at point: CGPoint) -> Bool { colour(image, at: point) { $2 > 0.8 && max($0, $1) < 0.2 } }

    func isWhite(_ image: NSBitmapImageRep, at point: CGPoint) -> Bool { colour(image, at: point) { min($0, $1, $2) > 0.97 } }

    func hasInk(_ image: NSBitmapImageRep, in rect: CGRect) -> Bool {
        stride(from: Int(rect.minX), to: Int(rect.maxX), by: 1).contains { x in
            stride(from: Int(rect.minY), to: Int(rect.maxY), by: 1).contains { y in
                colour(image, at: CGPoint(x: x, y: y)) { max($0, $1, $2) < 0.3 }
            }
        }
    }

    func isPinBlue(_ image: NSBitmapImageRep, at point: CGPoint) -> Bool {
        colour(image, at: point) { $0 < 0.2 && abs($1 - 0.52) < 0.12 && $2 > 0.85 }
    }

    func isRed(_ image: NSBitmapImageRep, at point: CGPoint) -> Bool { colour(image, at: point) { $0 > 0.6 && $2 < 0.4 } }

    func bodyPoint(of drawing: Drawing, at scale: CGFloat = 1) throws -> CGPoint {
        let pin = try XCTUnwrap(drawing.pins.first)
        let square = PinTeardrop(pin, in: drawing.pixels, pointScale: drawing.pointScale, markStyle: MarkStyle.standard).square
        return CGPoint(x: (square.minX + square.width * 0.2) * scale, y: square.midY * scale)
    }

    func testARenderingDrawsThePinsTeardropOverThePicture() throws {
        let (shot, drawing) = try pinned()
        let image = try XCTUnwrap(NSBitmapImageRep(data: Rendering.png(of: drawing, imageAt: shot, style: .standard, markStyle: .standard)))
        XCTAssertTrue(isPinBlue(image, at: try bodyPoint(of: drawing)))
        XCTAssertFalse(isPinBlue(image, at: CGPoint(x: 250, y: 50)))
    }

    func testAtZoomOneOnADrawingOfPointScaleOneTheEditorDrawsAPinsNumberOnThePixelsTheRenderingDraws() throws {
        let (shot, drawing) = try pinned()
        let rendering = try XCTUnwrap(NSBitmapImageRep(data: Rendering.png(of: drawing, imageAt: shot, style: .standard, markStyle: .standard)))
        var core = EditorCore()
        _ = core.reduce(.open(drawing, style: .standard, metrics: .standard, markStyle: .standard))
        _ = core.reduce(.viewChanged(visible: CGRect(x: 0, y: 0, width: 300, height: 200)))
        _ = core.reduce(.zoomChanged(1))
        let pins = EditorPins()
        pins.setScale(1)
        pins.show(EditorPins.Shown(placement: core.pinPlacement, outlined: [], selected: [], handles: [], markStyle: .standard,
                                   transform: .identity))
        let context = try XCTUnwrap(CGContext(data: nil, width: 300, height: 200, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: XCTUnwrap(CGColorSpace(name: CGColorSpace.sRGB)),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 300, height: 200))
        context.translateBy(x: 0, y: 200)
        context.scaleBy(x: 1, y: -1)
        pins.layer.sublayers?.filter { $0 is PinGel }.forEach { $0.isHidden = true }
        pins.layer.render(in: context)
        let editor = NSBitmapImageRep(cgImage: try XCTUnwrap(context.makeImage()))
        let square = PinTeardrop(try XCTUnwrap(drawing.pins.first), in: drawing.pixels, pointScale: 1, markStyle: MarkStyle.standard).square
        let inside = square.insetBy(dx: 4, dy: 4)
        let points = stride(from: inside.minX, through: inside.maxX, by: 1).flatMap { x in
            stride(from: inside.minY, through: inside.maxY, by: 1).map { CGPoint(x: x, y: $0) }
        }
        func isLight(_ image: NSBitmapImageRep, at point: CGPoint) -> Bool {
            guard let color = image.colorAt(x: Int(point.x), y: Int(point.y))?.usingColorSpace(.sRGB) else { return false }
            return min(color.redComponent, color.greenComponent, color.blueComponent) > 0.8
        }
        let lightInEither = points.filter { isLight(rendering, at: $0) || isLight(editor, at: $0) }
        let lightInBoth = lightInEither.filter { isLight(rendering, at: $0) && isLight(editor, at: $0) }
        XCTAssertGreaterThan(lightInBoth.count, 5)
        XCTAssertGreaterThan(Double(lightInBoth.count) / Double(lightInEither.count), 0.7)
        XCTAssertFalse(isLight(editor, at: CGPoint(x: 250, y: 50)))
    }

    func testAFlightsPinsGrowFromTheCardsSizeToTheEditorsAndMeetEachEndExactly() {
        let growth = MarkLayers.PinGrowth(from: .init(zoom: 0.1, editor: false), to: .init(zoom: 0.4, editor: true))
        XCTAssertEqual(growth.growth(atZoom: 0.1, pointScale: 2), 1, accuracy: 0.0001)
        XCTAssertEqual(growth.growth(atZoom: 0.4, pointScale: 2) * 2 * 0.4, 1, accuracy: 0.0001)
        let halfway = growth.growth(atZoom: 0.25, pointScale: 2) * 2 * 0.25
        XCTAssertEqual(halfway, (0.2 + 1) / 2, accuracy: 0.0001)
        let home = MarkLayers.PinGrowth(from: growth.to, to: growth.from)
        XCTAssertEqual(home.growth(atZoom: 0.25, pointScale: 2), growth.growth(atZoom: 0.25, pointScale: 2), accuracy: 0.0001)
        XCTAssertEqual(growth.growth(atZoom: 0.41, pointScale: 2) * 2 * 0.41, 1, accuracy: 0.0001)
    }

    private func overlapping(selecting selected: Int, overlap: CGFloat) -> (drawing: Drawing, editor: MarkLayers) {
        let side = MarkStyle.standard.pin.side
        let pins = [4, 6].enumerated().map { index, number in
            Pin(id: UUID(), number: number, place: .point(CGPoint(x: 100 + CGFloat(index) * side * (1 - overlap), y: 100)), comments: [Pin.Comment(text: "x")])
        }
        let drawing = Drawing(key: "overlap", pixels: PixelSize(width: 300, height: 200), pointScale: 1, marks: [], pins: pins)
        let front = Set(pins.filter { $0.number == selected }.map(\.id))
        let editor = MarkLayers(pixels: drawing.pixels, queue: MarkLayers.textQueue, drawsPins: false)
        let glass = EditorPins()
        glass.show(EditorPins.Shown(placement: PinPlacement(drawing, side: side, edge: 0, apart: front, style: MarkStyle.standard.pin), outlined: [],
                                    selected: front, handles: [], markStyle: .standard, transform: .identity, raised: front))
        editor.glass = glass
        return (drawing, editor)
    }

    func testAFlightHomeKeepsTheSelectedPinOverTheOthersInItsGlass() throws {
        let (drawing, editor) = overlapping(selecting: 4, overlap: 0.3)
        let four = try XCTUnwrap(drawing.pins.first?.id)
        let flight = MarkLayers(pixels: drawing.pixels, queue: MarkLayers.textQueue)
        flight.show(drawing, scale: 1, bound: drawing.pixels.bounds, style: .standard, markStyle: .standard)
        flight.goOn(from: [editor])
        flight.fly(MarkLayers.PinGrowth(from: .init(zoom: 1, editor: true), to: .init(zoom: 0.2, editor: false)), over: nil)
        flight.setZoom(0.6)
        let glass = try XCTUnwrap(flight.glass?.shown)
        XCTAssertEqual(glass.placement.front, [four])
        XCTAssertTrue(glass.showsRing(round: four))
        XCTAssertEqual(flight.flatPins.opacity, 0.769, accuracy: 0.001)
        flight.setZoom(0.2)
        XCTAssertEqual(flight.flatPins.opacity, 1)
    }

    func testAFlightTurnedRoundToAnEditorWithNothingSelectedFadesTheRingOut() throws {
        let (drawing, editor) = overlapping(selecting: 4, overlap: 0.3), (_, reopened) = overlapping(selecting: 0, overlap: 0.3)
        let four = try XCTUnwrap(drawing.pins.first?.id), opening = EditorPins()
        opening.show(EditorPins.Shown(placement: PinPlacement(drawing, side: MarkStyle.standard.pin.side, edge: 0, apart: [], style: MarkStyle.standard.pin),
                                      outlined: [], selected: [], handles: [], markStyle: .standard, transform: .identity))
        reopened.glass = opening
        func flight(from sources: [MarkLayers], home: Bool) -> MarkLayers {
            let ends = (editor: MarkLayers.PinGrowth.End(zoom: 1, editor: true), card: MarkLayers.PinGrowth.End(zoom: 0.2, editor: false))
            let flight = MarkLayers(pixels: drawing.pixels, queue: MarkLayers.textQueue)
            flight.show(drawing, scale: 1, bound: drawing.pixels.bounds, style: .standard, markStyle: .standard)
            flight.goOn(from: sources)
            flight.fly(home ? .init(from: ends.editor, to: ends.card) : .init(from: ends.card, to: ends.editor), over: nil)
            flight.setZoom(0.6)
            return flight
        }
        let home = flight(from: [editor], home: true)
        XCTAssertNil(home.glassLeaving)
        let back = flight(from: [home, reopened], home: false)
        XCTAssertEqual(back.glass?.shown?.showsRing(round: four), false)
        XCTAssertEqual(back.glassLeaving?.pins.shown?.showsRing(round: four), true)
        XCTAssertNotNil(back.glassLeaving?.pins.layer.superlayer)
    }

    func testAPinIsNeverSeeThroughOnItsWayBetweenGlassAndFlat() {
        for step in 0...100 {
            let share = CGFloat(step) / 100
            XCTAssertLessThan((1 - MarkLayers.glassOpacity(share)) * (1 - MarkLayers.flatOpacity(share)), 0.034)
        }
    }

    func testFlatPinsAreInsideTheMarkerTheyJoinWithoutTheirNumbersWhileItShowsThroughThem() throws {
        let side = MarkStyle.standard.pin.side
        let pins = (0..<3).map { pin($0 + 1, .point(CGPoint(x: 100 + CGFloat($0) * side * 0.9, y: 100 + CGFloat($0 % 2) * side * 0.6))) }
        let drawing = Drawing(key: "joins", pixels: PixelSize(width: 1000, height: 600), pointScale: 1, marks: [], pins: pins)
        let flight = MarkLayers(pixels: drawing.pixels, queue: MarkLayers.textQueue)
        flight.show(drawing, scale: 1, bound: drawing.pixels.bounds, style: .standard, markStyle: .standard)
        flight.fly(MarkLayers.PinGrowth(from: .init(zoom: 0.1, editor: false), to: .init(zoom: 0.4, editor: true)), over: nil)
        for share in [0.36, 0.6, 1] as [CGFloat] {
            flight.setZoom(0.1 + 0.3 * share)
            let shown = try XCTUnwrap(flight.glass?.shown), joined = try XCTUnwrap(shown.placement.clusters.first)
            XCTAssertEqual(joined.pins, pins.map(\.id))
            let marker = joined.frame.applying(CGAffineTransform(translationX: joined.tip.x, y: joined.tip.y).scaledBy(x: shown.size, y: shown.size)
                .translatedBy(x: -joined.tip.x, y: -joined.tip.y))
            for flat in flight.flatMarkers.map(\.flat) {
                XCTAssertTrue(marker.insetBy(dx: -0.1, dy: -0.1).contains(CGRect(origin: .zero, size: flat.square.size).applying(flat.placed)))
                XCTAssertEqual(flat.number.opacity, 0)
            }
        }
        flight.setZoom(0.1)
        XCTAssertEqual(flight.flatMarkers.map(\.flat.shift), [.zero, .zero, .zero])
        XCTAssertEqual(flight.flatMarkers.map(\.flat.number.opacity), [1, 1, 1])
    }

    func testANumberMostlyUnderAnotherPinIsHiddenWholeAndOneLessCoveredStays() throws {
        func opacity(overlap: CGFloat) throws -> Float {
            let (_, editor) = overlapping(selecting: 6, overlap: overlap)
            let faces = try XCTUnwrap(editor.glass?.layer.sublayers).filter { $0.shadowRadius == MarkStyle.standard.pin.gelFaceShadowRadius && !($0 is PinGel) }
            let numbers = faces.compactMap { $0.sublayers?.compactMap { $0 as? CAShapeLayer }.first { $0.path != nil && !$0.isHidden } }
            return try XCTUnwrap(numbers.map(\.opacity).min())
        }
        XCTAssertEqual(try opacity(overlap: 0.7), 0)
        XCTAssertEqual(try opacity(overlap: 0.3), 1)
    }

    func testADrawingHoldingOnlyPinsFollowsARename() throws {
        let (shot, drawing) = try pinned()
        drawings.write(drawing, reason: "saved")
        let renamed = dir.appendingPathComponent("Renamed.png")
        try FileManager.default.moveItem(at: shot, to: renamed)
        drawings.rename(from: shot.screenshotKey, to: renamed.screenshotKey, style: .standard)
        XCTAssertEqual(drawings.current(of: renamed.screenshotKey, style: .standard)?.pins, drawing.pins)
        XCTAssertNil(drawings.current(of: shot.screenshotKey, style: .standard))
    }

    func testADrawingHoldingOnlyPinsComesBackWithTrashUndo() throws {
        let (shot, drawing) = try pinned()
        drawings.write(drawing, reason: "saved")
        let saved = try XCTUnwrap(drawings.saved(of: shot.screenshotKey, style: .standard))
        drawings.remove([shot.screenshotKey])
        XCTAssertNil(drawings.current(of: shot.screenshotKey, style: .standard))
        drawings.write(saved.drawing, message: saved.message, history: saved.history, reason: "put back")
        let back = try XCTUnwrap(drawings.current(of: shot.screenshotKey, style: .standard))
        XCTAssertEqual(back.pins, drawing.pins)
        XCTAssertEqual(back.nextPin, 2)
    }
}
