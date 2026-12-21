import XCTest

@MainActor
final class InkDemoScriptTests: XCTestCase {
    private let width = InkDemoMasthead.screen.width
    private var scenes: [InkDemoScript.Scene] { (0..<48).map { InkDemoScript.scene($0) } }

    func testEachSceneChangesItsPartAndTheNextStartsFromThatChange() {
        for (scene, following) in zip(scenes, scenes.dropFirst()) {
            XCTAssertNotEqual(scene.picked, scene.before[scene.part])
            XCTAssertEqual(following.before, scene.after)
        }
    }

    func testTheScenesAlternateBetweenTheTwoApps() {
        for (scene, following) in zip(scenes, scenes.dropFirst()) {
            XCTAssertNotEqual(scene.app, following.app)
        }
    }

    func testTheNoteOpensAfterTheHoldWithTheChordHeldFromThePenLandingUntilThen() throws {
        for scene in scenes.prefix(8) {
            let steps = InkDemoScript.steps(scene)
            XCTAssertEqual(steps, steps.sorted { $0.at < $1.at })
            XCTAssertLessThan(try XCTUnwrap(steps.last).at, InkDemoScript.sceneLength)
            var chordDown = false
            var lifted: TimeInterval?
            var typed = ""
            for step in steps {
                switch step.beat {
                case .chord(let down): chordDown = down
                case .circle: XCTAssertTrue(chordDown)
                case .lift:
                    XCTAssertTrue(chordDown)
                    lifted = step.at
                case .openNote:
                    XCTAssertTrue(chordDown)
                    XCTAssertEqual(step.at - (try XCTUnwrap(lifted)), InkDemoScript.holding, accuracy: 0.001)
                case .type(let words): typed = words
                case .send:
                    XCTAssertFalse(chordDown)
                    XCTAssertEqual(typed, scene.note)
                default: break
                }
            }
        }
    }

    func testTheCameraHasSettledInCloseBeforeThePenLandsAndStaysUntilTheInkHasGone() throws {
        XCTAssertLessThanOrEqual(InkDemoScript.closeFrom + InkDemoScript.cameraSettling, InkDemoScript.circleAt)
        for scene in scenes.prefix(4) {
            let leave = try XCTUnwrap(InkDemoScript.steps(scene).first { $0.beat == .leave }).at
            XCTAssertEqual(InkDemoScript.shot(at: 0, in: scene), .wide)
            for time in stride(from: InkDemoScript.closeFrom, through: leave + InkDemoScript.moveOnAfterLeave - 0.01, by: 0.05) {
                XCTAssertEqual(InkDemoScript.shot(at: time, in: scene), .close)
            }
            XCTAssertEqual(InkDemoScript.shot(at: InkDemoScript.sceneLength - 0.01, in: scene), .wide)
        }
    }

    func testThePointerNeverJumpsBetweenScenesOrIntoAndOutOfTheLoop() {
        for (scene, following) in zip(scenes.prefix(8), scenes.dropFirst()) {
            let (landing, lifted) = ends(scene)
            let (nextLanding, nextLifted) = ends(following)
            let leaving = InkDemoScript.pointer(at: InkDemoScript.sceneLength, in: scene, landing: landing, lifted: lifted)
            let arriving = InkDemoScript.pointer(at: 0, in: following, landing: nextLanding, lifted: nextLifted)
            XCTAssertEqual(leaving.x, arriving.x, accuracy: 0.5)
            XCTAssertEqual(leaving.y, arriving.y, accuracy: 0.5)
            let atLanding = InkDemoScript.pointer(at: InkDemoScript.chordAt, in: scene, landing: landing, lifted: lifted)
            XCTAssertEqual(atLanding.x, landing.x, accuracy: 0.5)
            XCTAssertEqual(atLanding.y, landing.y, accuracy: 0.5)
        }
    }

    func testTheLoopIsOnTheScreenAndLiesRoundItsPart() {
        let screen = CGRect(x: 0, y: 0, width: width, height: InkDemoMasthead.screen.height)
        for scene in scenes.prefix(4) {
            let loop = InkDemoScript.loop(scene, width: width)
            let bounds = loop.reduce(CGRect.null) { $0.union(CGRect(origin: $1, size: .zero)) }
            let part = InkDemoScript.close(scene, width: width).map(InkDemoDesktop.frame(of: scene.part), width: width)
            XCTAssertTrue(screen.contains(bounds), "\(scene.part)")
            XCTAssertTrue(bounds.insetBy(dx: -1, dy: -1).contains(part), "\(scene.part)")
        }
    }

    func testTheCameraMovesInOnEveryPart() {
        for scene in scenes.prefix(4) {
            XCTAssertGreaterThanOrEqual(InkDemoScript.close(scene, width: width).zoom, InkDemoScript.zooms.lowerBound, "\(scene.part)")
        }
    }

    func testLiveInkReadsEveryLoopAsACircle() {
        for scene in scenes.prefix(4) {
            guard case .ellipse = InkStroke(InkDemoScript.loop(scene, width: width), shortestArrow: UITweaks().shortestArrow) else {
                return XCTFail("\(scene.part)")
            }
        }
    }

    func testAFramingFindsTheDesktopPointItShows() {
        let framing = InkDemoScript.Framing(center: CGPoint(x: 410, y: 300), zoom: 1.7)
        let point = CGPoint(x: 377, y: 512)
        let back = framing.unmap(framing.map(point, width: width), width: width)
        XCTAssertEqual(back.x, point.x, accuracy: 0.001)
        XCTAssertEqual(back.y, point.y, accuracy: 0.001)
    }

    private func ends(_ scene: InkDemoScript.Scene) -> (CGPoint, CGPoint) {
        let close = InkDemoScript.close(scene, width: width)
        let loop = InkDemoScript.loop(scene, width: width)
        return (close.unmap(loop.first ?? .zero, width: width), close.unmap(loop.last ?? .zero, width: width))
    }
}
