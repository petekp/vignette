import XCTest

final class ZoomTests: XCTestCase {
    private let fitted = CGRect(x: 300, y: 250, width: 400, height: 300)
    private let screen = CGRect(x: 0, y: 0, width: 1000, height: 800)
    private let room = CGRect(x: 0, y: 140, width: 1000, height: 440)

    private func point(_ cursor: CGPoint, of frame: CGRect) -> CGPoint {
        CGPoint(x: frame.minX + cursor.x * frame.width, y: frame.maxY - cursor.y * frame.height)
    }

    private func frame(at level: CGFloat, aimedAt cursor: CGPoint = Zoom.center, within limit: CGRect?) -> CGRect {
        let reach = Zoom.reach(fitted: fitted, within: limit)
        let split = Zoom.split(level: level, reach: reach, pull: 0.3)
        let aim = Zoom.aim(at: cursor, of: fitted, fitted: fitted, window: split.window,
                           from: 1, to: level, within: limit)
        return Zoom.frame(fitted: fitted, scale: split.window, anchor: aim.anchor(at: level), within: limit)
    }

    func testTheWindowComesHomeAtTheFittedSize() {
        for anchor in [Zoom.center, CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: -0.4, y: 2.5)] {
            XCTAssertEqual(Zoom.frame(fitted: fitted, scale: Zoom.none, anchor: anchor, within: screen), fitted)
        }
    }

    func testTheAnchorIsTheCornerOrTheMiddleItNames() {
        let twice = CGSize(width: 2, height: 2)
        let middle = Zoom.frame(fitted: fitted, scale: twice, anchor: Zoom.center, within: nil)
        XCTAssertEqual(middle, CGRect(x: 100, y: 100, width: 800, height: 600))
        let topLeft = Zoom.frame(fitted: fitted, scale: twice, anchor: CGPoint(x: 0, y: 0), within: nil)
        XCTAssertEqual(topLeft.minX, fitted.minX, "the left edge stays where it is")
        XCTAssertEqual(topLeft.maxY, fitted.maxY, "and so does the top")
        let bottomRight = Zoom.frame(fitted: fitted, scale: twice, anchor: CGPoint(x: 1, y: 1), within: nil)
        XCTAssertEqual(bottomRight.maxX, fitted.maxX)
        XCTAssertEqual(bottomRight.minY, fitted.minY)
    }

    // MARK: Each side of the frame grows until it fills the room

    func testEachSideOfTheFrameReachesTheRoomOnItsOwn() {
        let reach = Zoom.reach(fitted: fitted, within: room)
        XCTAssertEqual(reach.height, 440.0 / 300, accuracy: 1e-9, "the height fills the room first")
        XCTAssertEqual(reach.width, 1000.0 / 400, accuracy: 1e-9)
        let filled = frame(at: reach.height, within: room)
        XCTAssertEqual(filled.height, room.height, accuracy: 1e-9)
        XCTAssertEqual(filled.width, fitted.width * reach.height, accuracy: 1e-9)
        let wider = frame(at: 1.8, within: room)
        XCTAssertEqual(wider.height, room.height, accuracy: 1e-9, "the height cannot grow further")
        XCTAssertEqual(wider.width, fitted.width * 1.8, accuracy: 1e-9, "and the width still does")
        let whole = frame(at: reach.width, within: room)
        XCTAssertEqual(whole.width, room.width, accuracy: 1e-9)
        XCTAssertEqual(whole.height, room.height, accuracy: 1e-9)
        XCTAssertEqual(whole.minX, room.minX, accuracy: 1e-9)
        XCTAssertEqual(whole.minY, room.minY, accuracy: 1e-9)
    }

    func testThePictureIsMagnifiedEvenlyWhateverShapeTheFrameIs() {
        let reach = Zoom.reach(fitted: fitted, within: room)
        for level in stride(from: 1.0, through: 6.0, by: 0.05) {
            let level = CGFloat(level)
            let split = Zoom.split(level: level, reach: reach, pull: 0.3)
            let f = frame(at: level, within: room)
            let picture = Zoom.picture(in: CGRect(origin: .zero, size: f.size), camera: split.camera,
                                       center: Zoom.center)
            XCTAssertEqual(picture.width, fitted.width * level, accuracy: 1e-6, "level \(level)")
            XCTAssertEqual(picture.height, fitted.height * level, accuracy: 1e-6, "level \(level)")
        }
    }

    func testTheRoomTakesTheAnchorInBothDirections() {
        let allowed = Zoom.anchor(fitted: fitted, within: room)
        XCTAssertEqual(allowed.y, 30.0 / 140, accuracy: 1e-9, "the room says where the growth goes")
        XCTAssertEqual(allowed.x, 0.5, accuracy: 1e-9, "the frame is centred, so its growth is even")
        let offset = CGRect(x: 60, y: 250, width: 400, height: 300)
        XCTAssertEqual(Zoom.anchor(fitted: offset, within: room).x, 60.0 / 600, accuracy: 1e-9)
        XCTAssertEqual(Zoom.anchor(fitted: fitted, within: fitted), Zoom.center)
        XCTAssertEqual(Zoom.anchor(fitted: fitted, within: nil), Zoom.center)
        XCTAssertEqual(Zoom.reach(fitted: fitted, within: fitted), Zoom.none)
    }

    func testAimingSomewhereElseMidStepDoesNotMoveTheWindow() {
        let reach = Zoom.reach(fitted: fitted, within: room)
        let end = max(reach.width, reach.height)
        let inFlight = 1 + (end - 1) * 0.3
        let first = Zoom.aim(at: CGPoint(x: 0.08, y: 0.08), of: fitted, fitted: fitted,
                             window: Zoom.split(level: 1 + (end - 1) * 0.6, reach: reach, pull: 0.3).window,
                             from: 1, to: 1 + (end - 1) * 0.6, within: room)
        let midWindow = Zoom.split(level: inFlight, reach: reach, pull: 0.3).window
        let shown = Zoom.frame(fitted: fitted, scale: midWindow, anchor: first.anchor(at: inFlight), within: room)
        let second = Zoom.aim(at: CGPoint(x: 0.9, y: 0.9), of: shown, fitted: fitted,
                              window: Zoom.split(level: end, reach: reach, pull: 0.3).window,
                              from: inFlight, to: end, within: room)
        let redrawn = Zoom.frame(fitted: fitted, scale: midWindow, anchor: second.anchor(at: inFlight), within: room)
        XCTAssertEqual(redrawn.minX, shown.minX, accuracy: 0.001, "the frame must not step sideways")
        XCTAssertEqual(redrawn.minY, shown.minY, accuracy: 0.001)
        let landed = Zoom.frame(fitted: fitted, scale: Zoom.split(level: end, reach: reach, pull: 0.3).window,
                                anchor: second.anchor(at: end), within: room)
        XCTAssertEqual(landed.minX, room.minX, accuracy: 1e-6)
        XCTAssertEqual(landed.minY, room.minY, accuracy: 1e-6)
        XCTAssertEqual(landed.maxX, room.maxX, accuracy: 1e-6)
        XCTAssertEqual(landed.maxY, room.maxY, accuracy: 1e-6)
    }

    func testAnAimHoldsItsEndsPastThem() {
        let aim = ZoomAim(was: CGPoint(x: 0, y: 0), now: CGPoint(x: 1, y: 1), from: 1.2, to: 1.8)
        XCTAssertEqual(aim.anchor(at: 1.2), CGPoint(x: 0, y: 0))
        XCTAssertEqual(aim.anchor(at: 1.5), Zoom.center, "half way through the step, half way between")
        XCTAssertEqual(aim.anchor(at: 1.8), CGPoint(x: 1, y: 1))
        XCTAssertEqual(aim.anchor(at: 0.5), CGPoint(x: 0, y: 0), "turned back past the start")
        XCTAssertEqual(aim.anchor(at: 4), CGPoint(x: 1, y: 1), "carried past the target")
        XCTAssertEqual(ZoomAim.fitted.anchor(at: 3), Zoom.center)
    }

    func testReadingTheAnchorOffTheFrameOnScreenLeavesItAlone() {
        let scale = CGSize(width: 2.4, height: 2.4)
        let nudged = Zoom.frame(fitted: fitted, scale: scale, anchor: CGPoint(x: 0, y: 0), within: screen)
        XCTAssertLessThan(nudged.maxX, fitted.minX + 400 * 2.4, "the screen edge moved it")
        let anchor = Zoom.anchor(reproducing: nudged, fitting: fitted, or: Zoom.center)
        XCTAssertEqual(Zoom.frame(fitted: fitted, scale: scale, anchor: anchor, within: screen), nudged)
        let onlyWider = Zoom.frame(fitted: fitted, scale: CGSize(width: 1.5, height: 1), anchor: CGPoint(x: 0.2, y: 0.7), within: nil)
        let read = Zoom.anchor(reproducing: onlyWider, fitting: fitted, or: CGPoint(x: 0.9, y: 0.4))
        XCTAssertEqual(read.x, 0.2, accuracy: 1e-9)
        XCTAssertEqual(read.y, 0.4, accuracy: 1e-9)
    }

    func testTheRoomGivesWayWhenTheZoomIsAimedAndNotPartWayThroughIt() {
        let reach = Zoom.reach(fitted: fitted, within: room)
        let end = max(reach.width, reach.height)
        let aim = Zoom.aim(at: Zoom.center, of: fitted, fitted: fitted,
                           window: Zoom.split(level: end, reach: reach, pull: 0.3).window,
                           from: 1, to: end, within: room)
        var walked: [CGRect] = []
        for i in 0...200 {
            let level = 1 + (end - 1) * CGFloat(i) / 200
            let scale = Zoom.split(level: level, reach: reach, pull: 0.3).window
            let anchor = aim.anchor(at: level)
            let free = Zoom.frame(fitted: fitted, scale: scale, anchor: anchor, within: nil)
            let kept = Zoom.frame(fitted: fitted, scale: scale, anchor: anchor, within: room)
            XCTAssertEqual(kept.minX, free.minX, accuracy: 1e-6, "the room moved the frame at level \(level)")
            XCTAssertEqual(kept.minY, free.minY, accuracy: 1e-6, "the room moved the frame at level \(level)")
            walked.append(kept)
        }
        XCTAssertEqual(walked.last!.maxY, room.maxY, accuracy: 1e-6, "and it still grows into the whole room")
        XCTAssertEqual(walked.last!.minY, room.minY, accuracy: 1e-6)
        XCTAssertEqual(walked.last!.maxX, room.maxX, accuracy: 1e-6)
        XCTAssertEqual(walked.last!.minX, room.minX, accuracy: 1e-6)
        for edge in [\CGRect.minX, \CGRect.maxX, \CGRect.minY, \CGRect.maxY] {
            let line = walked.map { $0[keyPath: edge] }
            let falling = line.last! < line.first!
            for (a, b) in zip(line, line.dropFirst()) {
                XCTAssertTrue(falling ? b <= a + 1e-9 : b >= a - 1e-9, "an edge turned around")
            }
        }
    }

    func testAPullBelowTheFittedSizeShrinksAboutTheCursorsOwnAnchor() {
        let reach = Zoom.reach(fitted: fitted, within: room)
        for target in [0.95, 0.85, 0.5] as [CGFloat] {
            let window = Zoom.split(level: target, reach: reach, pull: 0.3).window
            let aim = Zoom.aim(at: Zoom.center, of: fitted, fitted: fitted, window: window,
                               from: 1, to: target, within: room)
            XCTAssertEqual(aim.now.x, 0.5, accuracy: 1e-9, "a key names the middle and the room takes nothing")
            XCTAssertEqual(aim.now.y, 0.5, accuracy: 1e-9, "a key names the middle and the room takes nothing")
            let pulled = Zoom.frame(fitted: fitted, scale: window, anchor: aim.anchor(at: target), within: room)
            XCTAssertEqual(fitted.maxY - pulled.maxY, pulled.minY - fitted.minY, accuracy: 1e-9,
                           "the top and the bottom come in by the same amount")
            XCTAssertEqual(fitted.midX, pulled.midX, accuracy: 1e-9)
            XCTAssertEqual(fitted.midY, pulled.midY, accuracy: 1e-9)
        }
        let window = Zoom.split(level: 0.8, reach: reach, pull: 0.3).window
        let corner = Zoom.aim(at: CGPoint(x: 0.9, y: 0.9), of: fitted, fitted: fitted, window: window,
                              from: 1, to: 0.8, within: room)
        XCTAssertEqual(corner.now.x, 0.9, accuracy: 1e-9)
        XCTAssertEqual(corner.now.y, 0.9, accuracy: 1e-9)
    }

    func testAZoomOutCrossesTheFitWithoutAJump() {
        let reach = Zoom.reach(fitted: fitted, within: room)
        let cursor = CGPoint(x: 0.3, y: 0.7)
        let grown = frame(at: 1.06, within: room)
        let target: CGFloat = 0.99
        let window = Zoom.split(level: target, reach: reach, pull: 0.3).window
        let aim = Zoom.aim(at: cursor, of: grown, fitted: fitted, window: window, from: 1.06, to: target, within: room)
        var edges: [[CGFloat]] = [[], [], [], []]
        for step in 0...70 {
            let level = 1.06 - CGFloat(step) * 0.001
            let split = Zoom.split(level: level, reach: reach, pull: 0.3)
            let f = Zoom.frame(fitted: fitted, scale: split.window, anchor: aim.anchor(at: level), within: room)
            if abs(level - 1) < 1e-9 {
                XCTAssertEqual(f.minX, fitted.minX, accuracy: 1e-6); XCTAssertEqual(f.maxY, fitted.maxY, accuracy: 1e-6)
            }
            for (i, e) in [f.minX, f.maxX, f.minY, f.maxY].enumerated() { edges[i].append(e) }
        }
        for line in edges {
            let falling = line.last! < line.first!
            for (a, b) in zip(line, line.dropFirst()) {
                XCTAssertTrue(falling ? b <= a + 1e-9 : b >= a - 1e-9, "an edge turned around crossing the fit: \(line.map { String(format: "%.2f", $0) }.joined(separator: " "))")
            }
        }
        XCTAssertEqual(aim.now, aim.was)
        let pulled = Zoom.frame(fitted: fitted, scale: window, anchor: aim.anchor(at: target), within: room)
        let home = Zoom.aim(at: Zoom.center, of: pulled, fitted: fitted, window: Zoom.none, from: target, to: 1, within: room)
        XCTAssertEqual(home.now, home.was)
        XCTAssertEqual(home.now.x, aim.now.x, accuracy: 1e-6)
        XCTAssertEqual(home.now.y, aim.now.y, accuracy: 1e-6)
    }

    func testTheFrameStaysOnTheScreenItIsGiven() {
        for anchor in [Zoom.center, CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 1)] {
            for scale in [1.5, 2, 2.5] as [CGFloat] {
                let f = Zoom.frame(fitted: fitted, scale: CGSize(width: scale, height: scale), anchor: anchor, within: screen)
                XCTAssertTrue(screen.contains(f), "anchor \(anchor) at \(scale) left the screen: \(f)")
            }
        }
        let huge = Zoom.frame(fitted: fitted, scale: CGSize(width: 4, height: 4), anchor: Zoom.center, within: screen)
        XCTAssertEqual(huge.minX, screen.minX)
        XCTAssertEqual(huge.minY, screen.minY)
    }

    func testTheWindowAndTheCameraMultiplyToTheLevelInEachDirection() {
        let reach = CGSize(width: 2.5, height: 1.2656)
        for level in stride(from: 1.0, through: 8.0, by: 0.05) {
            let s = Zoom.split(level: CGFloat(level), reach: reach, pull: 0.3)
            XCTAssertEqual(s.window.width * s.camera.width, CGFloat(level), accuracy: 1e-9, "level \(level)")
            XCTAssertEqual(s.window.height * s.camera.height, CGFloat(level), accuracy: 1e-9, "level \(level)")
            XCTAssertLessThanOrEqual(s.window.width, reach.width)
            XCTAssertLessThanOrEqual(s.window.height, reach.height)
            XCTAssertGreaterThanOrEqual(s.camera.width, 1)
            XCTAssertGreaterThanOrEqual(s.camera.height, 1)
        }
    }

    func testEachSideGrowsFirstAndIsMagnifiedOnlyAfterIt() {
        let reach = CGSize(width: 4, height: 2)
        let low = Zoom.split(level: 1.9, reach: reach, pull: 0.3)
        XCTAssertEqual(low.window, CGSize(width: 1.9, height: 1.9))
        XCTAssertEqual(low.camera, Zoom.none)
        let middle = Zoom.split(level: 3, reach: reach, pull: 0.3)
        XCTAssertEqual(middle.window, CGSize(width: 3, height: 2))
        XCTAssertEqual(middle.camera.width, 1, accuracy: 1e-9)
        XCTAssertEqual(middle.camera.height, 1.5, accuracy: 1e-9)
        let high = Zoom.split(level: 8, reach: reach, pull: 0.3)
        XCTAssertEqual(high.window, CGSize(width: 4, height: 2))
        XCTAssertEqual(high.camera.width, 2, accuracy: 1e-9)
        XCTAssertEqual(high.camera.height, 4, accuracy: 1e-9)
        let stuck = Zoom.split(level: 3, reach: Zoom.none, pull: 0.3)
        XCTAssertEqual(stuck.window, Zoom.none)
        XCTAssertEqual(stuck.camera, CGSize(width: 3, height: 3))
    }

    func testAPullBelowTheFittedSizeShowsAFractionOfItself() {
        let pulled = Zoom.split(level: 0.5, reach: CGSize(width: 2, height: 2), pull: 0.3)
        XCTAssertEqual(pulled.window.width, 0.85, accuracy: 1e-9)
        XCTAssertEqual(pulled.window.height, 0.85, accuracy: 1e-9, "and evenly, so nothing is cropped")
        XCTAssertEqual(pulled.camera, Zoom.none)
        XCTAssertEqual(Zoom.split(level: 0, reach: CGSize(width: 2, height: 2), pull: 0.3).window, Zoom.none,
                       "a level of zero is not a size")
        XCTAssertEqual(Zoom.split(level: .nan, reach: CGSize(width: 2, height: 2), pull: 0.3).window, Zoom.none)
    }

    // MARK: The magnification's side: which part of the image is visible

    func testTheWholeImageIsVisibleUntilTheMagnificationStarts() {
        XCTAssertEqual(Zoom.visible(center: Zoom.center, camera: Zoom.none), CGRect(x: 0, y: 0, width: 1, height: 1))
        XCTAssertEqual(Zoom.clamped(center: CGPoint(x: 0.1, y: 0.9), camera: Zoom.none), Zoom.center)
        XCTAssertEqual(Zoom.visible(center: CGPoint(x: 0.1, y: 0.9), camera: Zoom.none), CGRect(x: 0, y: 0, width: 1, height: 1))
    }

    func testTheVisiblePartNeverLeavesTheImage() {
        for camera in [CGSize(width: 1.5, height: 1.5), CGSize(width: 1, height: 3), CGSize(width: 4, height: 1.2), CGSize(width: 8, height: 8)] {
            for center in [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0.5, y: 0.5), CGPoint(x: -2, y: 3)] {
                let v = Zoom.visible(center: center, camera: camera)
                XCTAssertEqual(v.width, 1 / camera.width, accuracy: 1e-9)
                XCTAssertEqual(v.height, 1 / camera.height, accuracy: 1e-9)
                XCTAssertGreaterThanOrEqual(v.minX, -1e-9, "camera \(camera) center \(center)")
                XCTAssertGreaterThanOrEqual(v.minY, -1e-9)
                XCTAssertLessThanOrEqual(v.maxX, 1 + 1e-9)
                XCTAssertLessThanOrEqual(v.maxY, 1 + 1e-9)
            }
        }
    }

    func testThePointUnderTheCursorStaysUnderItWhileMagnifying() {
        for cursor in [CGPoint(x: 0.1, y: 0.2), Zoom.center, CGPoint(x: 0.8, y: 0.85)] {
            var pan = ZoomPan.centered
            var camera = Zoom.none
            for step in [1.4, 1.4, 1.2, 0.9] as [CGFloat] {
                let next = CGSize(width: max(1, camera.width * step), height: max(1, camera.height * step * 1.3))
                pan = ZoomPan(center: pan.center(at: camera), camera: camera, cursor: cursor)
                let before = Zoom.visible(center: pan.center(at: camera), camera: camera)
                let after = Zoom.visible(center: pan.center(at: next), camera: next)
                let was = CGPoint(x: before.minX + cursor.x * before.width, y: before.minY + cursor.y * before.height)
                let now = CGPoint(x: after.minX + cursor.x * after.width, y: after.minY + cursor.y * after.height)
                if after.minX > 1e-9 && after.maxX < 1 - 1e-9 {
                    XCTAssertEqual(now.x, was.x, accuracy: 0.001, "cursor \(cursor) at camera \(next)")
                }
                if after.minY > 1e-9 && after.maxY < 1 - 1e-9 {
                    XCTAssertEqual(now.y, was.y, accuracy: 0.001, "cursor \(cursor) at camera \(next)")
                }
                camera = next
            }
        }
    }

    func testACursorNearAnEdgeKeepsThatEdgeInView() {
        let square = CGSize(width: 1000, height: 1000), band: CGFloat = 150, pull: CGFloat = 0.5
        let plain = ZoomPan(center: Zoom.center, camera: Zoom.none, cursor: CGPoint(x: 0.95, y: 0.95))
        let twice = CGSize(width: 2, height: 2)
        XCTAssertLessThan(Zoom.visible(center: plain.center(at: twice), camera: twice).maxX, 1 - 1e-6)
        XCTAssertLessThan(Zoom.visible(center: plain.center(at: twice), camera: twice).maxY, 1 - 1e-6)
        let aimed = Zoom.pulledToEdges(CGPoint(x: 0.95, y: 0.95), in: square, band: band, pull: pull)
        let pan = ZoomPan(center: Zoom.center, camera: Zoom.none, cursor: aimed)
        for camera in [1.5, 2, 4, 8] as [CGFloat] {
            let both = CGSize(width: camera, height: camera)
            let v = Zoom.visible(center: pan.center(at: both), camera: both)
            XCTAssertEqual(v.maxX, 1, accuracy: 1e-9, "camera \(camera)")
            XCTAssertEqual(v.maxY, 1, accuracy: 1e-9, "camera \(camera)")
        }
        let oneWay = CGSize(width: 1, height: 3)
        let band3 = Zoom.visible(center: pan.center(at: oneWay), camera: oneWay)
        XCTAssertEqual(band3.maxY, 1, accuracy: 1e-9, "the bottom edge stays")
        XCTAssertEqual(band3.width, 1, accuracy: 1e-9, "and the whole width is still there")
        let corner = ZoomPan(center: Zoom.center, camera: Zoom.none,
                             cursor: Zoom.pulledToEdges(CGPoint(x: 0.04, y: 0.06), in: square, band: band, pull: pull))
        let v = Zoom.visible(center: corner.center(at: CGSize(width: 4, height: 4)), camera: CGSize(width: 4, height: 4))
        XCTAssertEqual(v.minX, 0, accuracy: 1e-9)
        XCTAssertEqual(v.minY, 0, accuracy: 1e-9)
    }

    func testTheEdgeBandReachesAsFarFromEveryEdgeOfAWideFrame() {
        let wide = CGSize(width: 1500, height: 500), band: CGFloat = 120, pull: CGFloat = 0.5
        let held = Zoom.pulledToEdges(CGPoint(x: 30 / wide.width, y: 30 / wide.height),
                                      in: wide, band: band, pull: pull)
        XCTAssertEqual(held.x, 0)
        XCTAssertEqual(held.y, 0)
        let four = CGSize(width: 4, height: 4)
        let v = Zoom.visible(center: ZoomPan(center: Zoom.center, camera: Zoom.none, cursor: held).center(at: four), camera: four)
        XCTAssertEqual(v.minX, 0, accuracy: 1e-9, "the left edge stays in view")
        XCTAssertEqual(v.minY, 0, accuracy: 1e-9, "and the top edge with it")
        let eased = Zoom.pulledToEdges(CGPoint(x: 1 - 90 / wide.width, y: 1 - 90 / wide.height),
                                       in: wide, band: band, pull: pull)
        XCTAssertEqual((1 - eased.x) * wide.width, 45, accuracy: 1e-9)
        XCTAssertEqual((1 - eased.y) * wide.height, 45, accuracy: 1e-9)
        let inside = Zoom.pulledToEdges(CGPoint(x: 200 / wide.width, y: 200 / wide.height),
                                        in: wide, band: band, pull: pull)
        XCTAssertEqual(inside.x, 200 / wide.width)
        XCTAssertEqual(inside.y, 200 / wide.height)
    }

    func testTheMiddleOfThePictureStillZoomsAboutItself() {
        let square = CGSize(width: 1000, height: 1000)
        XCTAssertEqual(Zoom.pulledToEdges(Zoom.center, in: square, band: 150, pull: 0.5), Zoom.center)
        XCTAssertEqual(Zoom.pulledToEdges(CGPoint(x: 0.7, y: 0.3), in: square, band: 150, pull: 0.5), CGPoint(x: 0.7, y: 0.3))
        XCTAssertEqual(Zoom.pulledToEdges(CGPoint(x: 0.85, y: 0.15), in: square, band: 150, pull: 0.5), CGPoint(x: 0.85, y: 0.15))
        let eased = Zoom.pulledToEdges(CGPoint(x: 0.88, y: 0.12), in: square, band: 150, pull: 0.5)
        XCTAssertGreaterThan(eased.x, 0.88)
        XCTAssertLessThan(eased.x, 1)
        XCTAssertLessThan(eased.y, 0.12)
        XCTAssertGreaterThan(eased.y, 0)
        XCTAssertEqual(Zoom.pulledToEdges(CGPoint(x: 0.99, y: 0.01), in: square, band: 0, pull: 0.5), CGPoint(x: 0.99, y: 0.01))
        XCTAssertEqual(Zoom.pulledToEdges(Zoom.center, in: square, band: 5000, pull: 0.5), Zoom.center)
    }

    func testThePictureFillsTheFrameAndCropsToTheVisiblePart() {
        let bounds = CGRect(x: 0, y: 0, width: 400, height: 300)
        XCTAssertEqual(Zoom.picture(in: bounds, camera: Zoom.none, center: Zoom.center), bounds)
        let twice = Zoom.picture(in: bounds, camera: CGSize(width: 2, height: 2), center: Zoom.center)
        XCTAssertEqual(twice, CGRect(x: -200, y: -150, width: 800, height: 600))
        let corner = Zoom.picture(in: bounds, camera: CGSize(width: 2, height: 2), center: CGPoint(x: 0, y: 0))
        XCTAssertEqual(corner.minX, 0, accuracy: 1e-9, "the image's left edge is the frame's")
        XCTAssertEqual(corner.maxY, bounds.maxY, accuracy: 1e-9, "and its top edge is the frame's top")
        let oneWay = Zoom.picture(in: bounds, camera: CGSize(width: 2, height: 1), center: Zoom.center)
        XCTAssertEqual(oneWay.height, bounds.height, accuracy: 1e-9)
        XCTAssertEqual(oneWay.width, bounds.width * 2, accuracy: 1e-9)
        XCTAssertEqual(oneWay.midX, bounds.midX, accuracy: 1e-9)
        for camera in [Zoom.none, CGSize(width: 1.5, height: 3), CGSize(width: 3, height: 1), CGSize(width: 8, height: 8)] {
            for center in [CGPoint(x: 0, y: 0), CGPoint(x: 1, y: 1), CGPoint(x: 0.3, y: 0.7)] {
                let p = Zoom.picture(in: bounds, camera: camera, center: center)
                XCTAssertLessThanOrEqual(p.minX, bounds.minX + 1e-9, "camera \(camera) center \(center)")
                XCTAssertGreaterThanOrEqual(p.maxX, bounds.maxX - 1e-9)
                XCTAssertLessThanOrEqual(p.minY, bounds.minY + 1e-9)
                XCTAssertGreaterThanOrEqual(p.maxY, bounds.maxY - 1e-9)
            }
        }
    }

    func testABadNumberLeavesTheVisiblePartAlone() {
        let bad = CGSize(width: CGFloat.nan, height: CGFloat.nan)
        XCTAssertEqual(Zoom.visible(center: Zoom.center, camera: bad), CGRect(x: 0, y: 0, width: 1, height: 1))
        XCTAssertEqual(Zoom.picture(in: CGRect(x: 0, y: 0, width: 4, height: 3), camera: bad, center: Zoom.center),
                       CGRect(x: 0, y: 0, width: 4, height: 3))
        XCTAssertEqual(ZoomPan(center: Zoom.center, camera: bad, cursor: Zoom.center).center(at: CGSize(width: 2, height: 2)), Zoom.center)
    }

    func testABadPointIsClampedIntoTheWindow() {
        XCTAssertEqual(Zoom.clamped(CGPoint(x: -3, y: 9)), CGPoint(x: 0, y: 1))
    }
}
