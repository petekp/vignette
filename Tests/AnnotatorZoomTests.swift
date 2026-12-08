import XCTest

final class AnnotatorZoomTests: XCTestCase {
    typealias Effect = AnnotatorZoom.Effect

    /// A 400x300 frame in a room with 30 points above it and 110 below, 48 of them left once the bar
    /// and its margins are kept, so the height fills first: each side reaches the room at its own
    /// level, 2.5 across and 1.26 down.
    let fitted = CGRect(x: 300, y: 250, width: 400, height: 300)
    let room = CGRect(x: 0, y: 140, width: 1000, height: 440)
    let bar = ZoomBar(height: 44, margin: 9)
    var frameRoom: CGRect { CGRect(x: 0, y: 202, width: 1000, height: 378) }
    let edge = AnnotatorZoom.EdgePull(band: 120, pull: 0.5)

    /// An image opened in `fitted` whose flight has landed.
    func landed() -> AnnotatorZoom {
        var zoom = AnnotatorZoom()
        zoom.edge = edge
        XCTAssertNil(zoom.reduce(.prepare(fitted: fitted, room: room, bar: bar)))
        _ = zoom.reduce(.tick(1))
        XCTAssertNil(zoom.reduce(.landed))
        XCTAssertNil(zoom.reduce(.lifted))
        return zoom
    }

    /// Carries the level to the spring's target, as the tween does, and answers every spring the
    /// arrival asks for in turn.
    func settle(_ zoom: inout AnnotatorZoom, _ effect: Effect?) {
        var next = effect
        while case .spring(let level, _)? = next {
            _ = zoom.reduce(.tick(level))
            next = zoom.reduce(.arrived)
        }
    }

    func target(_ effect: Effect?) -> CGFloat? {
        if case .spring(let level, _)? = effect { return level }
        return nil
    }

    func seconds(_ effect: Effect?) -> Double? {
        if case .spring(_, let seconds)? = effect { return seconds }
        return nil
    }

    func assertEqual(_ a: CGRect, _ b: CGRect, _ message: String = "", line: UInt = #line) {
        for (x, y) in [(a.minX, b.minX), (a.minY, b.minY), (a.width, b.width), (a.height, b.height)] {
            XCTAssertEqual(x, y, accuracy: 1e-6, "\(a) is not \(b) \(message)", line: line)
        }
    }

    func testNothingZoomsBeforeTheFlightLands() {
        var zoom = AnnotatorZoom()
        _ = zoom.reduce(.prepare(fitted: fitted, room: room, bar: bar))
        let inputs: [AnnotatorZoom.Input] = [
            .zoomIn, .fit, .smart(at: nil), .smart(at: CGPoint(x: 0.2, y: 0.2)), .pinch(by: 0.5, at: nil),
            .wheel(points: 50, at: nil, fingers: true), .wheel(points: 50, at: nil, fingers: false),
            .pan(by: CGVector(dx: 10, dy: 10)),
        ]
        for input in inputs { XCTAssertNil(zoom.reduce(input), "\(input)") }
        XCTAssertEqual(zoom.phase, .flying)
        _ = zoom.reduce(.landed)
        XCTAssertEqual(zoom.reduce(.zoomIn), .spring(to: 1.25, seconds: AnnotatorZoom.stepSeconds))
    }

    func testAKeyOrAMouseWheelsNotchStopsAtTheFit() {
        var zoom = landed()
        XCTAssertNil(zoom.reduce(.zoomOut))
        XCTAssertNil(zoom.reduce(.wheel(points: -50, at: nil, fingers: false)))
        XCTAssertNil(zoom.reduce(.fit))
        settle(&zoom, zoom.reduce(.zoomIn))
        let out = zoom.reduce(.wheel(points: -200, at: nil, fingers: false))
        XCTAssertEqual(target(out), 1)
        XCTAssertEqual(seconds(out), AnnotatorZoom.stepSeconds)
        settle(&zoom, out)
        XCTAssertNil(zoom.reduce(.zoomOut))
        assertEqual(zoom.frame, fitted)
    }

    func testOnlyAHandPullsBelowTheFitAndNoFurtherThanHalfOfIt() {
        var zoom = landed()
        let pull = zoom.reduce(.pinch(by: -0.3, at: nil))
        XCTAssertEqual(target(pull)!, 0.7, accuracy: 1e-9)
        XCTAssertEqual(seconds(pull), AnnotatorZoom.trackingSeconds)
        XCTAssertEqual(target(zoom.reduce(.wheel(points: -20, at: nil, fingers: true)))!, 0.7 * exp(-0.2), accuracy: 1e-9)
        XCTAssertEqual(target(zoom.reduce(.pinch(by: -0.9, at: nil))), AnnotatorZoom.minLevel)
        // The frame shrinks by a part of the pull, which is the give a hand pulls against.
        _ = zoom.reduce(.tick(0.5))
        XCTAssertEqual(zoom.frame.width, fitted.width * (1 - 0.5 * AnnotatorZoom.overpull), accuracy: 1e-9)
    }

    func testAPullSpringsBackWhenTheFingersLift() {
        var zoom = landed()
        _ = zoom.reduce(.pinch(by: -0.3, at: CGPoint(x: 0.1, y: 0.9)))
        _ = zoom.reduce(.tick(0.85))
        XCTAssertEqual(zoom.reduce(.lift), .spring(to: 1, seconds: AnnotatorZoom.stepSeconds))
        settle(&zoom, .spring(to: 1, seconds: 0))
        assertEqual(zoom.frame, fitted)
        XCTAssertNil(zoom.reduce(.lift))
    }

    func testAPullSpringsBackWhenTheSpringCatchesUpWithAHandThatStopped() {
        var zoom = landed()
        _ = zoom.reduce(.pinch(by: -0.3, at: nil))
        _ = zoom.reduce(.tick(0.7))
        XCTAssertEqual(zoom.reduce(.arrived), .spring(to: 1, seconds: AnnotatorZoom.stepSeconds))
    }

    func testTheLevelStopsEightTimesPastTheSideThatFillsTheRoomFirst() {
        var zoom = landed()
        for _ in 0..<40 { settle(&zoom, zoom.reduce(.zoomIn)) }
        XCTAssertNil(zoom.reduce(.zoomIn))
        XCTAssertEqual(zoom.room, frameRoom)
        XCTAssertEqual(zoom.level, frameRoom.height / fitted.height * AnnotatorZoom.maxCanvasZoom, accuracy: 1e-9)
        assertEqual(zoom.frame, frameRoom)
    }

    func testADoubleTapZoomsInTwiceAndThenBackToTheFit() {
        var zoom = landed()
        let tap = zoom.reduce(.smart(at: CGPoint(x: 0.2, y: 0.3)))
        XCTAssertEqual(tap, .spring(to: 2, seconds: AnnotatorZoom.stepSeconds))
        settle(&zoom, tap)
        XCTAssertEqual(zoom.reduce(.smart(at: CGPoint(x: 0.9, y: 0.9))), .spring(to: 1, seconds: AnnotatorZoom.stepSeconds))
        settle(&zoom, .spring(to: 1, seconds: 0))
        assertEqual(zoom.frame, fitted)
        XCTAssertEqual(zoom.center, Zoom.center)
    }
}
