import AppKit
import ImageIO
import XCTest

final class ThumbnailerTests: XCTestCase {
    private var dir: URL!
    private var savedBudget = 0

    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("vignette-thumbs-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        savedBudget = Thumbnailer.budgetBytes
    }

    override func tearDownWithError() throws {
        Thumbnailer.budgetBytes = savedBudget
        try FileManager.default.removeItem(at: dir)
    }

    /// A PNG of `w`x`h` pixels; `dpi` sets the resolution metadata a Retina capture carries.
    private func png(_ name: String, w: Int, h: Int, dpi: Double = 72, dpiY: Double? = nil, orientation: Int = 1) throws -> URL {
        let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                                   hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0)!
        let url = dir.appendingPathComponent(name)
        let dest = CGImageDestinationCreateWithURL(url as CFURL, "public.png" as CFString, 1, nil)!
        CGImageDestinationAddImage(dest, rep.cgImage!, [kCGImagePropertyDPIWidth: dpi, kCGImagePropertyDPIHeight: dpiY ?? dpi,
                                                 kCGImagePropertyOrientation: orientation] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(dest))
        return url
    }

    @MainActor
    func testACardAndEditorShareAnOverlappingDecodeOfTheSameImage() throws {
        let file = try png("overlap.png", w: 1800, h: 1200)
        let ready = expectation(description: "Both image requests completed")
        ready.expectedFulfillmentCount = 2
        var card: NSImage?
        var editor: NSImage?
        Thumbnailer.loadCard(at: file, maxPixel: 900, space: nil) { image, _ in
            card = image
            ready.fulfill()
        }
        Thumbnailer.load(at: file, maxPixel: 900, space: nil) { image in
            editor = image
            ready.fulfill()
        }
        wait(for: [ready], timeout: 10)
        let decoded = try XCTUnwrap(card)
        XCTAssertTrue(decoded === editor)
        XCTAssertTrue(decoded === Thumbnailer.cached(at: file, maxPixel: 900, space: nil))
    }

    func testPointSizeFollowsTheFileDPI() throws {
        let plain = try png("plain.png", w: 300, h: 200)
        XCTAssertEqual(Thumbnailer.pointSize(of: plain), NSSize(width: 300, height: 200))
        let retina = try png("retina.png", w: 300, h: 200, dpi: 144)
        XCTAssertEqual(Thumbnailer.pointSize(of: retina), NSSize(width: 150, height: 100))
        XCTAssertEqual(Thumbnailer.pointSize(of: retina), NSImage(contentsOf: retina)?.size, "must agree with what AppKit reports")
        XCTAssertNil(Thumbnailer.pointSize(of: dir.appendingPathComponent("missing.png")))
    }

    @MainActor
    func testLoadsFollowARenameAndRejectReplacedPixelsBeforeDelivery() throws {
        let old = try png("first.png", w: 60, h: 30)
        let renamed = dir.appendingPathComponent("second.png")
        let moved = expectation(description: "Card followed the renamed file")
        Thumbnailer.loadCard(at: old, maxPixel: 60, space: nil, current: { renamed }) { image, _ in
            XCTAssertEqual(image?.size, NSSize(width: 60, height: 30))
            moved.fulfill()
        }
        try FileManager.default.moveItem(at: old, to: renamed)
        wait(for: [moved], timeout: 5)
        let replacement = try png("portrait.png", w: 30, h: 60)
        let fresh = expectation(description: "The old cache hit never reached the editor")
        Thumbnailer.load(at: renamed, maxPixel: 60, space: nil, current: {
            if FileManager.default.fileExists(atPath: replacement.path) {
                do {
                    try FileManager.default.removeItem(at: renamed)
                    try FileManager.default.moveItem(at: replacement, to: renamed)
                } catch { XCTFail("Could not replace the image: \(error)") }
            }
            return renamed
        }) { image in
            XCTAssertEqual(image?.size, NSSize(width: 30, height: 60))
            fresh.fulfill()
        }
        wait(for: [fresh], timeout: 5)
    }

    func testReplacingAFileWithTheSameDateInvalidatesItsPictureAndHeader() throws {
        let url = try png("replace.png", w: 200, h: 100)
        let date = Date(timeIntervalSince1970: 1_700_000_000)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        XCTAssertEqual(Thumbnailer.pointSize(of: url), NSSize(width: 200, height: 100))
        XCTAssertNotNil(Thumbnailer.image(at: url, maxPixel: 200, space: nil))
        let replacement = try png("replacement.png", w: 100, h: 200)
        try Data(contentsOf: replacement).write(to: url, options: .atomic)
        try FileManager.default.setAttributes([.modificationDate: date], ofItemAtPath: url.path)
        XCTAssertNil(Thumbnailer.cached(at: url, maxPixel: 200, space: nil))
        XCTAssertEqual(Thumbnailer.pointSize(of: url), NSSize(width: 100, height: 200))
        XCTAssertNotNil(Thumbnailer.image(at: url, maxPixel: 200, space: nil, caches: false))
        XCTAssertNil(Thumbnailer.cached(at: url, maxPixel: 200, space: nil))
    }

    func testAPortraitPhotosSizeIsTurnedByItsOrientationFlag() throws {
        let photo = try png("photo.png", w: 300, h: 200, dpi: 144, dpiY: 72, orientation: 6)
        XCTAssertEqual(Thumbnailer.pointSize(of: photo), NSSize(width: 200, height: 150))
        guard case .read(let header) = Thumbnailer.lookUp(photo) else { return XCTFail("the photo's header was not read") }
        XCTAssertEqual(header.pixels, NSSize(width: 200, height: 300))
        XCTAssertEqual(PixelSize(imageAt: photo), PixelSize(width: 200, height: 300))
    }

    func testAPhotosPNGIsTurnedUprightByItsOrientationFlag() throws {
        let jpeg = try photo(type: "public.jpeg", orientation: 6)
        let fromData = try XCTUnwrap(Thumbnailer.png(from: jpeg))
        let png = try photo(type: "public.png", orientation: 6)
        let file = dir.appendingPathComponent("photo.png")
        try png.write(to: file)
        let fromFile = try XCTUnwrap(Thumbnailer.png(from: file))
        for converted in [fromData, fromFile] {
            let source = try XCTUnwrap(CGImageSourceCreateWithData(converted as CFData, nil))
            let properties = CGImageSourceCopyPropertiesAtIndex(source, 0, nil) as? [CFString: Any]
            XCTAssertEqual(properties?[kCGImagePropertyOrientation] as? Int ?? 1, 1)
            let image = try XCTUnwrap(CGImageSourceCreateImageAtIndex(source, 0, nil))
            XCTAssertEqual([image.width, image.height], [20, 30])
            let bytes = try pixels(of: image)
            func isRed(row: Int) -> Bool {
                let i = (row * image.width + image.width / 2) * 4
                return bytes[i] > 200 && bytes[i + 2] < 60
            }
            XCTAssertTrue(isRed(row: 2))
            XCTAssertFalse(isRed(row: 27))
        }
        let upright = try photo(type: "public.png", orientation: 1)
        XCTAssertEqual(Thumbnailer.png(from: upright), upright)
    }

    /// A 30x20 image whose left third is red and the rest blue, encoded as `type` with `orientation`.
    private func photo(type: String, orientation: Int) throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: 30, height: 20, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(),
                                              bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(red: 0, green: 0, blue: 1, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 30, height: 20))
        context.setFillColor(CGColor(red: 1, green: 0, blue: 0, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 10, height: 20))
        let image = try XCTUnwrap(context.makeImage())
        let data = NSMutableData()
        let destination = try XCTUnwrap(CGImageDestinationCreateWithData(data, type as CFString, 1, nil))
        CGImageDestinationAddImage(destination, image, [kCGImagePropertyOrientation: orientation,
                                                        kCGImageDestinationLossyCompressionQuality: 1] as CFDictionary)
        XCTAssertTrue(CGImageDestinationFinalize(destination))
        return data as Data
    }

    func testCacheEvictsLeastRecentlyUsedWithinTheBudget() throws {
        // Each decode is 100x100 RGBA = 40 000 bytes; room for two.
        Thumbnailer.budgetBytes = 90_000
        let a = try png("a.png", w: 100, h: 100), b = try png("b.png", w: 100, h: 100), c = try png("c.png", w: 100, h: 100)
        XCTAssertNotNil(Thumbnailer.image(at: a, maxPixel: 100, space: nil))
        XCTAssertNotNil(Thumbnailer.image(at: b, maxPixel: 100, space: nil))
        XCTAssertNotNil(Thumbnailer.cached(at: a, maxPixel: 100, space: nil), "touching a makes b the oldest")
        XCTAssertNotNil(Thumbnailer.image(at: c, maxPixel: 100, space: nil))
        XCTAssertNil(Thumbnailer.cached(at: b, maxPixel: 100, space: nil), "b was least recently used")
        XCTAssertNotNil(Thumbnailer.cached(at: a, maxPixel: 100, space: nil))
        XCTAssertNotNil(Thumbnailer.cached(at: c, maxPixel: 100, space: nil))
        XCTAssertLessThanOrEqual(Thumbnailer.cacheBytes, 90_000)
    }

    func testAnEntryLargerThanTheBudgetStillServesOnce() throws {
        Thumbnailer.budgetBytes = 1_000
        let big = try png("big.png", w: 100, h: 100)
        XCTAssertNotNil(Thumbnailer.image(at: big, maxPixel: 100, space: nil))
        XCTAssertNotNil(Thumbnailer.cached(at: big, maxPixel: 100, space: nil), "the newest entry is kept even over budget")
        let next = try png("next.png", w: 10, h: 10)
        XCTAssertNotNil(Thumbnailer.image(at: next, maxPixel: 10, space: nil))
        XCTAssertNil(Thumbnailer.cached(at: big, maxPixel: 100, space: nil), "and goes as soon as something newer arrives")
    }

    /// Core Animation converts an image in any other colour space at the first commit that shows it,
    /// on the main thread, so a decode for a screen comes back in that screen's space and is cached
    /// under it.
    func testADecodeForAScreenIsInThatScreensColorSpace() throws {
        let file = try png("space.png", w: 40, h: 20)
        let p3 = try XCTUnwrap(CGColorSpace(name: CGColorSpace.displayP3))
        let image = try XCTUnwrap(Thumbnailer.image(at: file, maxPixel: 40, space: p3))
        XCTAssertEqual(image.cgImage(forProposedRect: nil, context: nil, hints: nil)?.colorSpace, p3)
        XCTAssertNotNil(Thumbnailer.cached(at: file, maxPixel: 40, space: p3))
        XCTAssertNil(Thumbnailer.cached(at: file, maxPixel: 40, space: nil), "a decode for another space is another decode")
    }
}
