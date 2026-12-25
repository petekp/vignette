import XCTest

extension AnnotatorZoomTests {
    /// Random inputs, through a spring that ticks part of the way, is aimed somewhere else
    /// mid-way, and arrives, from images of random sizes and places in the room.
    func testRandomSequencesKeepTheRules() {
        let room = CGRect(x: 0, y: 100, width: 1400, height: 800)
        let image = CGSize(width: 1600, height: 1000)
        var pulls = 0, pans = 0, reveals = 0, zoomedCloses = 0, refused = 0, landings = 0
        for seed in 0..<1000 {
            var rng = SeededGenerator(seed: UInt64(seed))
            var zoom = AnnotatorZoom()
            zoom.edge = AnnotatorZoom.EdgePull(band: .random(in: 0...400, using: &rng), pull: .random(in: 0...1, using: &rng))
            zoom.pixelScale = [nil, 1, 2, 3].randomElement(using: &rng)!
            var fitted = CGRect.zero
            var bar = ZoomBar.none
            var shape: CGSize?
            /// The level the spring is carrying the level to, if it is moving.
            var spring: CGFloat?
            var trace: [String] = []
            func fail(_ message: String) {
                XCTFail("seed \(seed): \(message)\n" + trace.joined(separator: "\n"))
            }
            func cap() -> CGFloat {
                min(max(1, room.width / fitted.width), max(1, room.height / (shape ?? fitted.size).height)) * AnnotatorZoom.maxCanvasZoom
            }
            func checkBar(_ barTop: CGFloat, under frame: CGRect) {
                let placed = fitted.minY - bar.margin
                if barTop > frame.minY - bar.margin + 1e-6 { fail("the bar at \(barTop) is within a margin of \(frame)") }
                if barTop > placed + 1e-6 { fail("the bar at \(barTop) rose above its place at \(placed)") }
                if barTop - bar.height < room.minY - 1e-6 { fail("the bar at \(barTop) left the room") }
                if barTop < placed - 1e-6, barTop - bar.height < room.minY + bar.margin - 1e-6 {
                    fail("the bar was carried to \(barTop), within a margin of the room's bottom")
                }
                if zoom.level == 1, abs(barTop - placed) > 1e-6 { fail("the bar at \(barTop) at the fit is not at \(placed)") }
            }
            func cursor() -> CGPoint? {
                Bool.random(using: &rng) ? nil : CGPoint(x: .random(in: -0.2...1.2, using: &rng), y: .random(in: -0.2...1.2, using: &rng))
            }
            func check(_ effect: Effect?, after input: AnnotatorZoom.Input, phase: AnnotatorZoom.Phase) {
                trace.append("\(input) -> \(effect.map { "\($0)" } ?? "nil")")
                switch effect {
                case .spring(let to, let seconds)?:
                    if case .close = input {
                        if to != 1 || seconds != AnnotatorZoom.fitToCloseSeconds { fail("the close springs to \(to)") }
                    } else if phase != .landed {
                        fail("\(input) moved the zoom in \(phase)")
                    }
                    if to > cap() + 1e-9 { fail("aimed past the cap at \(to)") }
                    if to < AnnotatorZoom.minLevel { fail("aimed below half the fit at \(to)") }
                    let hand: Bool
                    switch input {
                    case .pinch: hand = true
                    case .wheel(_, _, let fingers): hand = fingers
                    default: hand = false
                    }
                    if !hand && to < 1 { fail("\(input) aimed below the fit at \(to)") }
                    if seconds != (hand ? AnnotatorZoom.trackingSeconds : (input == .close ? AnnotatorZoom.fitToCloseSeconds : AnnotatorZoom.stepSeconds)) {
                        fail("\(input) springs for \(seconds) s")
                    }
                    if [.lift, .arrived].contains(input), to != 1 { fail("\(input) springs to \(to), not the fit") }
                    if to < 1 { pulls += 1 }
                    spring = to
                case .place(let frame, let picture, let barTop)?:
                    if !room.insetBy(dx: -1e-6, dy: -1e-6).contains(frame) { fail("\(frame) left the room") }
                    checkBar(barTop, under: frame)
                    if let scale = zoom.pixelScale {
                        let edges = [frame.minX, frame.maxX, frame.minY, frame.maxY].map { $0 * scale }
                        if edges.contains(where: { abs($0 - $0.rounded()) > 1e-6 }) { fail("\(frame) is off the \(scale)x pixel grid") }
                    }
                    let short = zoom.pixelScale.map { 1 / $0 } ?? 1e-6
                    if [picture.minX, picture.minY, frame.width - picture.maxX, frame.height - picture.maxY].contains(where: { $0 >= short }) {
                        fail("\(picture) does not cover \(frame.size)")
                    }
                    if zoom.level >= 1 {
                        let w = zoom.window.width * zoom.camera.width, h = zoom.window.height * zoom.camera.height
                        if abs(w - zoom.level) > 1e-9 || abs(h - zoom.level) > 1e-9 { fail("\(w) by \(h) at level \(zoom.level)") }
                    }
                    if zoom.level == 1, frame != fitted {
                        let off = [frame.minX - fitted.minX, frame.minY - fitted.minY, frame.width - fitted.width, frame.height - fitted.height]
                        if off.contains(where: { abs($0) > 1e-6 }) { fail("\(frame) at the fit is not \(fitted)") }
                    }
                case .movePicture?:
                    if zoom.camera.width <= 1, zoom.camera.height <= 1 { fail("\(input) moved a picture with nothing hidden") }
                    if case .pan = input { pans += 1 } else { reveals += 1 }
                case .refit?:
                    fail("\(input) re-fitted a room that never changed")
                case nil:
                    switch input {
                    case .prepare, .landed, .tick, .arrived, .close: break
                    default: if phase != .landed { refused += 1 }
                    }
                }
            }
            func send(_ input: AnnotatorZoom.Input) {
                let phase = zoom.phase
                check(zoom.reduce(input), after: input, phase: phase)
            }
            func prepare() {
                let w = CGFloat.random(in: 200...1000, using: &rng), h = CGFloat.random(in: 150...600, using: &rng)
                bar = Bool.random(using: &rng) ? .none : ZoomBar(height: .random(in: 20...60, using: &rng),
                                                                 margin: .random(in: 0...20, using: &rng))
                let lowestFittedBottom = room.minY + bar.height + bar.margin + 1
                fitted = CGRect(x: .random(in: room.minX...(room.maxX - w), using: &rng),
                                y: .random(in: lowestFittedBottom...(room.maxY - h), using: &rng), width: w, height: h)
                // `StackLayout.annotationFrame` fits the frame to whole points.
                if zoom.pixelScale != nil { fitted = fitted.integral }
                // The image is up to a pixel shorter than the frame, or no size is known for it.
                let short = zoom.pixelScale.map { .random(in: 0..<1, using: &rng) / $0 } ?? 0
                shape = Bool.random(using: &rng) ? CGSize(width: fitted.width, height: fitted.height - short) : nil
                send(.prepare(fitted: fitted, room: room, bar: bar, image: shape))
                spring = nil
                send(.tick(1))
                // Most flights land before anything else happens; the rest meet inputs on the way.
                if Int.random(in: 0..<5, using: &rng) > 0 {
                    landings += 1
                    send(.landed)
                }
            }
            prepare()
            for _ in 0..<80 {
                switch Int.random(in: 0..<25, using: &rng) {
                case 0: prepare()
                case 1:
                    if zoom.phase == .flying { landings += 1 }
                    send(.landed)
                case 2, 3: send(.zoomIn)
                case 4: send(.zoomOut)
                case 5: send(.fit)
                case 6: send(.smart(at: cursor()))
                case 7, 8, 9: send(.pinch(by: .random(in: -0.6...1.5, using: &rng), at: cursor()))
                case 10: send(.wheel(points: .random(in: -120...120, using: &rng), at: cursor(), fingers: .random(using: &rng)))
                case 11: send(.lift)
                case 12, 13, 14: send(.pan(by: CGVector(dx: .random(in: -80...80, using: &rng), dy: .random(in: -80...80, using: &rng))))
                case 15, 16:
                    let caret = CGRect(x: .random(in: 0...image.width, using: &rng), y: .random(in: 0...image.height, using: &rng),
                                       width: 2, height: .random(in: 10...40, using: &rng))
                    send(.reveal(caret, image: image))
                case 17, 18, 19:
                    // Part of the way.
                    guard let to = spring else { continue }
                    send(.tick(zoom.level + (to - zoom.level) * .random(in: 0.1...0.9, using: &rng)))
                case 20, 21, 22, 23:
                    guard let to = spring else { continue }
                    spring = nil
                    send(.tick(to))
                    send(.arrived)
                default:
                    // The card leaves: the fit, carried all the way, and the frame is where it opened.
                    guard zoom.phase == .landed else { continue }
                    if zoom.level != 1 { zoomedCloses += 1 }
                    let phase = zoom.phase
                    let fit = zoom.reduce(.close)
                    check(fit, after: .close, phase: phase)
                    if fit != nil {
                        send(.tick(zoom.level + (1 - zoom.level) * 0.5))
                        send(.tick(1))
                    }
                    spring = nil
                    // A level within a thousandth of the fit asks for no fit: under half a point.
                    if fit == nil, abs(zoom.level - 1) > 0.001 { fail("the card leaves at level \(zoom.level)") }
                    let f = zoom.frame
                    if fit != nil, [f.minX - fitted.minX, f.minY - fitted.minY, f.width - fitted.width, f.height - fitted.height].contains(where: { abs($0) > 1e-6 }) {
                        fail("the card leaves from \(f), not \(fitted)")
                    }
                }
            }
        }
        // The sequences reached what they are meant to.
        XCTAssertGreaterThan(pulls, 600)
        XCTAssertGreaterThan(pans, 400)
        XCTAssertGreaterThan(reveals, 150)
        XCTAssertGreaterThan(zoomedCloses, 350)
        XCTAssertGreaterThan(refused, 10000)
        XCTAssertGreaterThan(landings, 2000)
    }
}
