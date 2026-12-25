import XCTest

extension AnnotatorZoomTests {
    func testAPanMovesOnlyAMagnifiedPictureAndLeavesTheFrame() {
        var zoom = landed()
        XCTAssertNil(zoom.reduce(.pan(by: CGVector(dx: 0, dy: 30))))
        // At 2 the width is still growing and the height is magnified past the room.
        settle(&zoom, zoom.reduce(.smart(at: nil)))
        XCTAssertEqual(zoom.camera.width, 1)
        XCTAssertGreaterThan(zoom.camera.height, 1)
        let frame = zoom.frame
        XCTAssertNil(zoom.reduce(.pan(by: CGVector(dx: 30, dy: 0))), "the whole width is in view")
        let before = zoom.center
        guard case .movePicture(let picture)? = zoom.reduce(.pan(by: CGVector(dx: 0, dy: 30))) else {
            return XCTFail("a pan down did not move the picture")
        }
        // The content follows the fingers, so the middle of what is in view moves up the image.
        XCTAssertEqual(zoom.center.y, before.y - 30 / picture.height, accuracy: 1e-9)
        XCTAssertEqual(picture, zoom.picture)
        XCTAssertEqual(zoom.frame, frame)
        for _ in 0..<100 { _ = zoom.reduce(.pan(by: CGVector(dx: 0, dy: 30))) }
        XCTAssertNil(zoom.reduce(.pan(by: CGVector(dx: 0, dy: 30))), "the top of the image is in view")
        XCTAssertEqual(Zoom.visible(center: zoom.center, camera: zoom.camera).minY, 0, accuracy: 1e-9)
    }

    func testTheCaretIsBroughtJustIntoView() {
        var zoom = landed()
        let image = CGSize(width: 1600, height: 1200)
        let caret = CGRect(x: 800, y: 1100, width: 2, height: 20)
        XCTAssertNil(zoom.reduce(.reveal(caret, image: image)), "the whole image is in view")
        settle(&zoom, zoom.reduce(.pinch(by: 3, at: nil)))
        XCTAssertEqual(zoom.level, 4)
        guard case .movePicture? = zoom.reduce(.reveal(caret, image: image)) else { return XCTFail("the caret was not revealed") }
        // A line's height of room below it, and no more.
        let visible = Zoom.visible(center: zoom.center, camera: zoom.camera)
        XCTAssertEqual(visible.maxY, (caret.maxY + caret.height) / image.height, accuracy: 1e-9)
        XCTAssertNil(zoom.reduce(.reveal(caret.offsetBy(dx: 0, dy: -100), image: image)), "already in view")
    }

    @MainActor
    func testAPinOnAnyEdgeIsInViewAtTheFitAndOnceItIsRevealedAtAnyZoom() {
        let layout = StackLayout(ui: UITweaks()), screen = NSRect(x: 0, y: 77, width: 1512, height: 872)
        let sizes: [(CGFloat, CGFloat)] = [(480, 300), (961, 601), (1283, 977), (2879, 1417), (3024, 1964), (700, 2333), (3001, 401), (1000, 1001), (517, 389)]
        for (width, height) in sizes {
            for pixelScale in [1, 2] as [CGFloat] {
                let image = CGSize(width: width, height: height), points = NSSize(width: width / pixelScale, height: height / pixelScale)
                let fitted = layout.annotationFrame(for: points, visibleFrame: screen, pixelScale: pixelScale, below: 62)
                let editor = EditorView()
                editor.open(Drawing(key: "/tmp/edges.png", pixels: PixelSize(width: Int(width), height: Int(height)), pointScale: pixelScale, marks: []), image: nil,
                            picture: CGRect(origin: .zero, size: fitted.size), style: .standard, metrics: .standard, markStyle: .standard)
                defer { _ = editor.park() }
                var zoom = AnnotatorZoom()
                zoom.pixelScale = pixelScale
                _ = zoom.reduce(.prepare(fitted: fitted, room: screen, bar: bar, image: image))
                _ = zoom.reduce(.tick(1))
                _ = zoom.reduce(.landed)
                _ = zoom.reduce(.lifted)
                func shows(_ pin: CGPoint) -> Bool {
                    editor.setSize(zoom.placed.frame.size, picture: zoom.placed.picture)
                    let at = editor.viewPoint(forImagePoint: pin)
                    return PinPopoverPlace.Surroundings(screen: screen, frame: editor.bounds, teardrop: CGRect(origin: at, size: .zero),
                                                        orientation: .upRight, pin: at).showsPin
                }
                let pins = [0, 0.37, 1].flatMap { x in [0, 0.63, 1].map { CGPoint(x: x * width, y: $0 * height) } }
                XCTAssertEqual(zoom.placed.frame, fitted, "\(image) at \(pixelScale)x: the flight lands in another frame")
                for pin in pins { XCTAssertTrue(shows(pin), "\(image) at \(pixelScale)x: \(pin) at the fit in \(zoom.placed)") }
                for level in [1.1, 1.37, 2, 3.3, 5.7, 8] as [CGFloat] where level <= zoom.maxLevel {
                    let isAimed = zoom.reduce(.pinch(by: level / zoom.level - 1, at: CGPoint(x: 0.4, y: 0.3))) != nil
                    XCTAssertTrue(isAimed)
                    _ = zoom.reduce(.tick(level))
                    for pin in pins + pins.reversed() {
                        _ = zoom.reduce(.reveal(CGRect(origin: pin, size: .zero), image: image, lineRoom: false))
                        XCTAssertTrue(shows(pin), "\(image) at \(pixelScale)x: \(pin) at \(level) in \(zoom.placed)")
                    }
                }
            }
        }
    }

}
