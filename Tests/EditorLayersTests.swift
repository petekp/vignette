import AppKit
import XCTest

@MainActor
final class EditorLayersTests: XCTestCase {
    func testTheScreenshotReachesTheEdgesItIsUnderADevicePixelShortOf() throws {
        let picture = EditorPicture(), pixels = PixelSize(width: 1000, height: 600)
        picture.open(nil, pixels: pixels)
        let screenshot = try XCTUnwrap(picture.layer.sublayers?.first)
        func shown(at place: CGRect, in view: CGRect) -> CGRect {
            let zoom = place.width / 1000
            let transform = CGAffineTransform(a: zoom, b: 0, c: 0, d: zoom, tx: place.minX, ty: place.minY)
            picture.place(transform, in: view, scale: 2)
            return screenshot.frame.applying(transform)
        }
        let view = CGRect(x: 0, y: 0, width: 501, height: 301)
        func assertShown(_ place: CGRect, _ expected: CGRect, line: UInt = #line) {
            let rect = shown(at: place, in: view)
            for (a, b) in [(rect.minX, expected.minX), (rect.minY, expected.minY), (rect.maxX, expected.maxX), (rect.maxY, expected.maxY)] {
                XCTAssertEqual(a, b, accuracy: 1e-6, "\(rect) is not \(expected)", line: line)
            }
        }
        assertShown(CGRect(x: 0.3, y: 0.4, width: 500.5, height: 300.3), view)
        assertShown(CGRect(x: -200, y: 0.4, width: 1000, height: 600), CGRect(x: -200, y: 0, width: 1000, height: 600.4))
        assertShown(CGRect(x: 0, y: 0, width: 480, height: 288), CGRect(x: 0, y: 0, width: 480, height: 288))
    }

    func testTheEditorsMarksKeepItsPinsForAFlightWithoutDrawingThem() throws {
        let pixels = PixelSize(width: 1000, height: 600)
        let pin = Pin(id: UUID(), number: 1, place: .point(CGPoint(x: 500, y: 300)), comments: [Pin.Comment(text: "Here")])
        let drawing = Drawing(key: "/tmp/Screenshot test.png", pixels: pixels, pointScale: 1, marks: [], pins: [pin])
        let picture = EditorPicture()
        picture.open(nil, pixels: pixels)
        let geometry = EditorGeometry(pixels: pixels, pointScale: 1, style: .standard, metrics: .standard, zoom: 1, layouts: TextLayoutCache(),
                                      markStyle: .standard)
        picture.show(drawing, typing: nil, covered: nil, geometry: geometry,
                     resolution: EditorPicture.Resolution(scale: 2, visible: pixels.bounds, pixels: 2_400_000, fit: 2, moving: false), gesture: false)

        let shown = try XCTUnwrap(picture.marks.drawing)
        XCTAssertEqual(shown.pins.map(\.id), [pin.id])
        XCTAssertEqual(picture.marks.layer.sublayers ?? [], [], "the editor draws its pins itself")
        let flight = MarkLayers(pixels: pixels, queue: MarkLayers.textQueue)
        flight.show(shown, scale: 2, bound: pixels.bounds, style: .standard, markStyle: .standard, adopting: [picture.marks])
        XCTAssertEqual(flight.layer.sublayers?.count, 1, "a flight made from the editor's marks draws the pin")
    }
}
