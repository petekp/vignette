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

}
