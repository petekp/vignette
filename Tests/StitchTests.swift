import ImageIO
import XCTest

final class StitchTests: XCTestCase {
    private var dir: URL!
    /// A screenshot the size of a browser window on a Retina display, the usual piece.
    private let screenshot = CGSize(width: 1760, height: 1080)

    override func setUpWithError() throws {
        dir = URL(fileURLWithPath: NSTemporaryDirectory()).appendingPathComponent("stitch-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }

    override func tearDownWithError() throws {
        try FileManager.default.removeItem(at: dir)
    }

    /// The table in `docs/stitch-2026-09-17.md`: for browser-window pieces, which layout the search
    /// picks and what a standard-tier reader leaves of it. Two and three stack, four and up go in
    /// two columns, and that choice is worth about a third at six pieces.
    func testTheLayoutMatchesTheTableItWasChosenFrom() {
        let table: [(pieces: Int, columns: Int, readerScale: CGFloat)] = [
            (2, 1, 0.54),
            (3, 1, 0.45),
            (4, 2, 0.39),
            (5, 2, 0.32),
            (6, 2, 0.32),
        ]
        for row in table {
            let plan = Stitch.layout(Array(repeating: screenshot, count: row.pieces))
            XCTAssertEqual(plan.columns, row.columns, "\(row.pieces) pieces")
            XCTAssertEqual(plan.readerScale, row.readerScale, accuracy: 0.005, "\(row.pieces) pieces")
        }
    }

    func testTheGapAndTheBadgeFollowThePieceTheyAreOn() {
        XCTAssertEqual(Stitch.gap(for: [screenshot, CGSize(width: 300, height: 200)]), 12,
                       "the smallest piece decides, and a 4 pt gap is bounded up to 12")
        XCTAssertEqual(Stitch.badgeSide(for: CGSize(width: 300, height: 200)), 32, "bounded up from 12")
        for side in [24, 30, 40, 120, 1080, 4000] {
            let piece = CGSize(width: CGFloat(side) * 1.5, height: CGFloat(side))
            XCTAssertLessThanOrEqual(Stitch.badgeSide(for: piece) * 1.25, CGFloat(side),
                                     "a \(side) pt piece wears a badge that leaves it")
        }
    }

    func testPiecesAreDrawnInOrderEachWithItsOwnBadge() throws {
        let first = try piece(600, 400, .blue)
        let second = try piece(600, 400, .green)
        let composed = try XCTUnwrap(Stitch.compose(plain([first, second]), style: .standard, markStyle: .standard, longSideLimit: 8192))
        let image = try XCTUnwrap(NSBitmapImageRep(data: composed.png))
        XCTAssertEqual(composed.size, CGSize(width: image.pixelsWide, height: image.pixelsHigh))

        let plan = Stitch.layout([CGSize(width: 600, height: 400), CGSize(width: 600, height: 400)])
        XCTAssertEqual(composed.size, plan.size, "nothing to scale: the composition is under the limit")
        XCTAssertEqual(strongest(image, at: CGPoint(x: plan.frames[0].midX, y: plan.frames[0].midY)), .blue)
        XCTAssertEqual(strongest(image, at: CGPoint(x: plan.frames[1].midX, y: plan.frames[1].midY)), .green,
                       "the second piece is below the first, not over it")

        for frame in plan.frames {
            let side = Stitch.badgeSide(for: frame.size)
            let pixel = try XCTUnwrap(image.colorAt(x: Int(frame.minX + side * 0.4), y: Int(frame.minY + side * 0.5)))
            XCTAssertLessThan(max(pixel.redComponent, pixel.greenComponent, pixel.blueComponent), 0.3,
                              "a dark badge in the piece's top-left corner, unlike a pin's red")
        }
    }

    func testACompositionLongerThanTheLimitIsScaledDownToIt() throws {
        let pieces = [try piece(600, 400, .blue), try piece(600, 400, .green)]
        let composed = try XCTUnwrap(Stitch.compose(plain(pieces), style: .standard, markStyle: .standard, longSideLimit: 400))
        XCTAssertEqual(max(composed.size.width, composed.size.height), 400)
        let full = Stitch.layout([CGSize(width: 600, height: 400), CGSize(width: 600, height: 400)]).size
        XCTAssertEqual(composed.size.width / composed.size.height, full.width / full.height, accuracy: 0.01,
                       "scaled down, not cropped or stretched")
    }

    /// A piece's drawing is drawn over it where it sits in the stitch, at the piece's scale there, and
    /// a piece without one is left as it is.
    func testAPiecesDrawingIsDrawnOverItWhereItSits() throws {
        let first = try piece(600, 400, .blue)
        let second = try piece(600, 400, .green)
        let box = CGRect(x: 100, y: 100, width: 200, height: 120)
        let drawing = Drawing(key: first.path, pixels: PixelSize(width: 600, height: 400), pointScale: 2,
                              marks: [Mark(geometry: .rectangle(box))])
        let composed = try XCTUnwrap(Stitch.compose([Stitch.Piece(url: first, drawing: drawing), Stitch.Piece(url: second, drawing: nil)],
                                                    style: .standard, markStyle: .standard, longSideLimit: 400))
        let image = try XCTUnwrap(NSBitmapImageRep(data: composed.png))
        let plan = Stitch.layout([CGSize(width: 600, height: 400), CGSize(width: 600, height: 400)])
        let scale = composed.size.width / plan.size.width
        XCTAssertLessThan(scale, 1, "the piece is scaled down in the stitch, and its marks with it")
        // A point of the piece, in px, where it lands in the stitch.
        let at = { (frame: CGRect, point: CGPoint) in CGPoint(x: (frame.minX + point.x) * scale, y: (frame.minY + point.y) * scale) }
        for edge in [CGPoint(x: box.minX, y: box.midY), CGPoint(x: box.maxX, y: box.midY), CGPoint(x: box.midX, y: box.minY), CGPoint(x: box.midX, y: box.maxY)] {
            XCTAssertEqual(strongest(image, at: at(plan.frames[0], edge)), .red, "the rectangle's edge at \(edge)")
            XCTAssertEqual(strongest(image, at: at(plan.frames[1], edge)), .green, "the second piece has no drawing")
        }
        XCTAssertEqual(strongest(image, at: at(plan.frames[0], CGPoint(x: box.midX, y: box.midY))), .blue, "inside the outline")
        XCTAssertEqual(strongest(image, at: at(plan.frames[0], CGPoint(x: box.minX - 12, y: box.midY))), .blue, "outside it")
    }

    func testEveryOrientationIsStitchedAsTheEditorShowsIt() throws {
        for orientation in 1...8 {
            let url = try storedTurned(orientation: orientation)
            let upright = orientation >= 5 ? CGSize(width: 400, height: 600) : CGSize(width: 600, height: 400)
            let composed = try XCTUnwrap(Stitch.compose(plain([url]), style: .standard, markStyle: .standard, longSideLimit: 8192))
            let plan = Stitch.layout([upright])
            XCTAssertEqual(composed.size, plan.size, "orientation \(orientation)")
            let stitched = try XCTUnwrap(NSBitmapImageRep(data: composed.png))
            let shown = try XCTUnwrap(Thumbnailer.image(at: url, maxPixel: 600, space: nil, caches: false)?
                .cgImage(forProposedRect: nil, context: nil, hints: nil))
            let editor = NSBitmapImageRep(cgImage: shown)
            XCTAssertEqual(CGSize(width: editor.pixelsWide, height: editor.pixelsHigh), upright, "orientation \(orientation)")
            var sawBlue = false
            for column in 0..<4 {
                for row in 0..<4 {
                    let point = CGPoint(x: upright.width * (CGFloat(column) + 0.5) / 4, y: upright.height * (CGFloat(row) + 0.5) / 4)
                    let expected = strongest(editor, at: point)
                    sawBlue = sawBlue || expected == .blue
                    XCTAssertEqual(strongest(stitched, at: CGPoint(x: plan.frames[0].minX + point.x, y: plan.frames[0].minY + point.y)),
                                   expected, "orientation \(orientation) at \(point)")
                }
            }
            XCTAssertTrue(sawBlue, "orientation \(orientation)")
        }
    }

    func testATurnedPieceKeepsItsDrawingAndPins() throws {
        let turned = try storedTurned(orientation: 6)
        let second = try piece(600, 400, .green)
        let pixels = PixelSize(width: 400, height: 600)
        let box = CGRect(x: 120, y: 340, width: 160, height: 140)
        let tip = CGPoint(x: 200, y: 500)
        let drawing = Drawing(key: turned.path, pixels: pixels, pointScale: 2, marks: [Mark(geometry: .rectangle(box))],
                              pins: [Pin(id: UUID(), number: 1, place: .point(tip), comments: [Pin.Comment(text: "Too tight")])])
        let composed = try XCTUnwrap(Stitch.compose([Stitch.Piece(url: turned, drawing: drawing), Stitch.Piece(url: second, drawing: nil)],
                                                    style: .standard, markStyle: .standard, longSideLimit: 8192))
        let plan = Stitch.layout([CGSize(width: 400, height: 600), CGSize(width: 600, height: 400)])
        XCTAssertEqual(composed.size, plan.size)
        let image = try XCTUnwrap(NSBitmapImageRep(data: composed.png))
        let at = { (point: CGPoint) in CGPoint(x: plan.frames[0].minX + point.x, y: plan.frames[0].minY + point.y) }
        for edge in [CGPoint(x: box.minX, y: box.midY), CGPoint(x: box.maxX, y: box.midY), CGPoint(x: box.midX, y: box.minY), CGPoint(x: box.midX, y: box.maxY)] {
            XCTAssertEqual(strongest(image, at: at(edge)), .red, "the rectangle's edge at \(edge)")
        }
        XCTAssertEqual(composed.pins.count, 1)
        XCTAssertEqual(composed.pins.first?.place, .point(at(tip)))
        XCTAssertEqual(composed.pins.first?.comments.map(\.text), ["Too tight"])
    }

    private func plain(_ urls: [URL]) -> [Stitch.Piece] { urls.map { Stitch.Piece(url: $0, drawing: nil) } }

    /// A solid PNG on disk, one of the pieces a stitch is made of.
    private func piece(_ width: Int, _ height: Int, _ color: NSColor) throws -> URL {
        let rep = try XCTUnwrap(NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: width, pixelsHigh: height,
                                                 bitsPerSample: 8, samplesPerPixel: 4, hasAlpha: true, isPlanar: false,
                                                 colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0))
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        color.setFill()
        NSRect(x: 0, y: 0, width: width, height: height).fill()
        NSGraphicsContext.restoreGraphicsState()
        let url = dir.appendingPathComponent("\(UUID().uuidString).png")
        try XCTUnwrap(rep.representation(using: .png, properties: [:])).write(to: url)
        return url
    }

    private func storedTurned(orientation: Int) throws -> URL {
        let width = 600, height = 400
        let context = try XCTUnwrap(CGContext(data: nil, width: width, height: height, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.noneSkipLast.rawValue))
        context.setFillColor(CGColor(red: 0, green: 1, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: width, height: height))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: height - 100, width: 300, height: 100))
        let image = try XCTUnwrap(context.makeImage())
        let url = dir.appendingPathComponent("\(UUID().uuidString).jpg")
        let destination = try XCTUnwrap(CGImageDestinationCreateWithURL(url as CFURL, "public.jpeg" as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyOrientation: orientation,
                                                        kCGImageDestinationLossyCompressionQuality: 1] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return url
    }

    private enum Channel { case red, green, blue, none }

    /// Which channel the pixel at `point` is made of. Channels rather than colour values: the
    /// composition is drawn in device RGB and read back through a colour space, which moves every
    /// component a little, but a blue piece stays blue. `point` is in the composition's own space:
    /// top-left origin, y down, as `Layout.frames` are.
    private func strongest(_ image: NSBitmapImageRep, at point: CGPoint) -> Channel {
        guard let pixel = image.colorAt(x: Int(point.x), y: Int(point.y)) else { return .none }
        let (r, g, b) = (pixel.redComponent, pixel.greenComponent, pixel.blueComponent)
        if r > g + 0.2 && r > b + 0.2 { return .red }
        if g > r + 0.2 && g > b + 0.2 { return .green }
        if b > r + 0.2 && b > g + 0.2 { return .blue }
        return .none
    }
}
