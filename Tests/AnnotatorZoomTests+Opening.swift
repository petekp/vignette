import XCTest

extension AnnotatorZoomTests {
    func testTheCardLeavesFromTheFittedFrameAndNothingZoomsOnTheWay() {
        var zoom = landed()
        settle(&zoom, zoom.reduce(.smart(at: CGPoint(x: 0.1, y: 0.1))))
        settle(&zoom, zoom.reduce(.pinch(by: 1, at: CGPoint(x: 0.95, y: 0.05))))
        XCTAssertNotEqual(zoom.frame, fitted)
        let fit = zoom.reduce(.close)
        XCTAssertEqual(fit, .spring(to: 1, seconds: AnnotatorZoom.fitToCloseSeconds))
        XCTAssertEqual(zoom.phase, .closing)
        _ = zoom.reduce(.tick(1.5))
        for input: AnnotatorZoom.Input in [.zoomIn, .pinch(by: 1, at: nil), .smart(at: nil), .lift, .arrived,
                                           .pan(by: CGVector(dx: 0, dy: 20))] {
            XCTAssertNil(zoom.reduce(input), "\(input)")
        }
        _ = zoom.reduce(.tick(1))
        assertEqual(zoom.frame, fitted)
    }

    func testACloseAtTheFitAsksForNoSpring() {
        var zoom = landed()
        XCTAssertNil(zoom.reduce(.close))
        XCTAssertEqual(zoom.phase, .closing)
    }

    func testTheNextImageOpensAtItsFitWithTheSameEdgePull() {
        var zoom = landed()
        settle(&zoom, zoom.reduce(.smart(at: CGPoint(x: 0.1, y: 0.1))))
        _ = zoom.reduce(.close)
        let next = CGRect(x: 100, y: 200, width: 300, height: 200)
        XCTAssertNil(zoom.reduce(.prepare(fitted: next, room: room, bar: bar)))
        XCTAssertEqual(zoom.phase, .flying)
        XCTAssertEqual(zoom.level, 1)
        XCTAssertEqual(zoom.frame, next)
        XCTAssertEqual(zoom.center, Zoom.center)
        XCTAssertEqual(zoom.edge, edge)
    }
}
