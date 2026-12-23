import AppKit
import Metal
import XCTest
import simd

final class PeelMotionTests: XCTestCase {
    private let sizes = [CGSize(width: 188, height: 122), CGSize(width: 188, height: 60), CGSize(width: 120, height: 188)]
    private let refresh = 1.0 / 120
    private let start = 1000.0

    private func path(_ size: CGSize, _ count: Int) -> PeelPath {
        PeelPath(size: size, corner: 10, roomRight: 114, chance: PeelPath.chance(count))
    }

    private func paths() -> [PeelPath] { sizes.flatMap { size in [1, 4].map { path(size, $0) } } }

    private func corners(_ size: CGSize) -> [SIMD2<Double>] {
        let inset = 10 * (1 - 0.5.squareRoot())
        let half = SIMD2(Double(size.width), Double(size.height)) / 2 - inset
        return [-half, SIMD2(half.x, -half.y), half, SIMD2(-half.x, half.y), .zero]
    }

    private func points(_ shape: SheetShape, _ size: CGSize) -> [SIMD3<Double>] {
        shape.place(corners(size)) + [shape.pose.curl * 1000]
    }

    private func furthest(_ a: [SIMD3<Double>], _ b: [SIMD3<Double>]) -> Double {
        zip(a, b).map { simd_length($0 - $1) }.max() ?? 0
    }

    private func assertNoJump(_ name: String, size: CGSize, from: Double, to: Double, _ shape: (Double) -> SheetShape,
                              file: StaticString = #filePath, line: UInt = #line) {
        let fine = 32.0, step = refresh / fine
        var before = points(shape(from), size), refreshBefore = before
        var largest = 0.0, fastest = 0.0
        for index in 1...max(1, Int((to - from) / step)) {
            let now = points(shape(from + Double(index) * step), size)
            largest = max(largest, furthest(now, before))
            before = now
            if index % Int(fine) == 0 {
                fastest = max(fastest, furthest(now, refreshBefore))
                refreshBefore = now
            }
        }
        XCTAssertLessThan(largest, max(4 * fastest / fine, 0.05), name, file: file, line: line)
    }

    func testASheetStartsFlatInItsSlotAndEndsPastTheScreensEdge() {
        for path in paths() {
            let flat = path.shape(at: 0).place(corners(path.size))
            for (point, corner) in zip(flat, corners(path.size)) {
                XCTAssertEqual(simd_length(point - SIMD3(corner.x, corner.y, 0)), 0, accuracy: 0.01)
            }
            XCTAssertEqual(path.loose(at: 0), 0)
            XCTAssertTrue(path.shape(at: path.total).place(corners(path.size)).allSatisfy { $0.x > 114 })
        }
    }

    func testASheetNeverCrossesTheDesktopLeftOfItsCard() {
        for path in paths() {
            for time in stride(from: 0, through: path.total, by: refresh) {
                let left = path.shape(at: time).place(corners(path.size)).map(\.x).min() ?? 0
                XCTAssertGreaterThan(left, -Double(path.size.width) / 2 - 1)
            }
        }
    }

    func testThePathHasNoJumpFromTheHoldToTheExit() {
        for path in paths() {
            assertNoJump("\(path.size)", size: path.size, from: 0, to: path.total) { path.shape(at: $0) }
        }
    }

    func testAWholeReturnHasNoJumpAndEndsFlat() {
        for path in paths() {
            let run = PeelRun(returning: path, at: start, pace: PeelPace())
            assertNoJump("\(path.size)", size: path.size, from: start, to: start + 0.6) { run.shape(at: $0) }
            XCTAssertTrue(run.hasEnded(at: start + 0.6))
            XCTAssertEqual(run.loose(at: start + 0.6), 0, accuracy: 1e-6)
        }
    }

    func testUndoAtAnyMomentKeepsTheSheetsPlace() {
        for path in paths() {
            for moment in stride(from: refresh, to: path.total, by: refresh * 5) {
                var run = PeelRun(peeling: path, at: start, pace: PeelPace())
                let leaving = run
                run.comeBack(at: start + moment)
                let turned = run, turn = start + moment
                let shape = { (time: Double) in time < turn ? leaving.shape(at: time) : turned.shape(at: time) }
                assertNoJump("undo at \(moment)", size: path.size, from: turn - refresh, to: turn + 0.6, shape)
                XCTAssertTrue(turned.hasEnded(at: turn + 0.6))
                XCTAssertFalse(turned.holdsSlot(at: turn))
            }
        }
    }

    func testDeletingAgainAtAnyMomentKeepsTheSheetsPlaceAndLeaves() {
        for path in paths() {
            for moment in stride(from: refresh, to: 0.36, by: refresh * 5) {
                var run = PeelRun(returning: path, at: start, pace: PeelPace())
                let returning = run, turn = start + moment
                run.leaveAgain(at: turn, x: 0)
                let turned = run
                let shape = { (time: Double) in time < turn ? returning.shape(at: time) : turned.shape(at: time) }
                assertNoJump("delete at \(moment)", size: path.size, from: turn - refresh, to: turn + 0.9, shape)
                XCTAssertTrue(turned.hasEnded(at: turn + 1.5))
            }
        }
    }

    func testTheOthersWaitUntilTheLastCornerIsUp() {
        let path = path(sizes[0], 1), run = PeelRun(peeling: path, at: start, pace: PeelPace())
        let lifted = start + path.time(loose: 1)
        XCTAssertTrue(run.holdsSlot(at: lifted - refresh))
        XCTAssertFalse(run.holdsSlot(at: lifted + refresh))
        XCTAssertFalse(run.hasEnded(at: lifted + refresh))
    }

    private func cover(_ sheets: inout PeelSheets, _ count: Int) -> [ScreenshotKey] {
        (1...count).map { index in
            let key = ScreenshotKey(asGiven: "/shots/\(index).png")
            sheets.cover(UUID(), key, path: path(sizes[0], index), pace: PeelPace(), place: PeelPlace(SIMD2(100, Double(index) * 130)), scale: 1, dim: 0)
            return key
        }
    }

    func testSheetsLeaveInTurnAndNoGapClosesUntilTheLastHasLifted() {
        var sheets = PeelSheets(), time = start, left: [Int] = [], letGo: [Double] = []
        _ = cover(&sheets, 3)
        XCTAssertTrue(sheets.leave(at: time).isEmpty)
        sheets.begin(Set(sheets.sheets.map(\.card)), at: time)
        while !sheets.isEmpty, time < start + 2 {
            left.append(sheets.leave(at: time).count)
            XCTAssertEqual(letGo.isEmpty, sheets.holdsSlot(at: time))
            if sheets.step(to: time + refresh, from: time).letGo { letGo.append(time) }
            time += refresh
        }
        XCTAssertTrue(sheets.isEmpty)
        XCTAssertEqual(left.filter { $0 > 0 }, [1, 1, 1])
        XCTAssertEqual(letGo.count, 1)
    }

    func testADeleteWhileAnotherSheetIsStuckHoldsBothPlaces() {
        var sheets = PeelSheets()
        _ = cover(&sheets, 1)
        sheets.begin(Set(sheets.sheets.map(\.card)), at: start)
        _ = sheets.leave(at: start)
        let first = path(sizes[0], 1).time(loose: 1), later = start + first - refresh
        sheets.cover(UUID(), ScreenshotKey(asGiven: "/shots/later.png"), path: path(sizes[0], 2), pace: PeelPace(), place: PeelPlace(SIMD2(100, 500)), scale: 1, dim: 0)
        XCTAssertFalse(sheets.step(to: start + first + refresh, from: later).letGo)
        XCTAssertTrue(sheets.holdsSlot(at: start + first + refresh))
    }

    func testASheetNarrowsWithItsSlot() {
        var sheets = PeelSheets()
        _ = cover(&sheets, 1)
        let card = sheets.sheets[0].card
        sheets.follow([card: .init(place: SIMD2(140, 130), width: sizes[0].width / 2)], over: 0.2, at: start)
        let before = sheets.look(of: sheets.sheets[0], at: start), after = sheets.look(of: sheets.sheets[0], at: start + 1)
        XCTAssertEqual(before.scale, 1, accuracy: 0.001)
        XCTAssertEqual(after.scale, 0.5, accuracy: 0.001)
        XCTAssertEqual(after.place.x, 140, accuracy: 0.01)
    }

    @MainActor
    func testASheetDeletedFirstLiesOverALaterOne() throws {
        try XCTSkipIf(PeelRenderer.shared == nil, "needs Metal")
        let renderer = try XCTUnwrap(PeelRenderer.shared)
        let size = sizes[0], area = CGRect(x: 0, y: 0, width: 300, height: 200), middle = SIMD2(150.0, 100.0)
        let mesh = try XCTUnwrap(PeelMesh(size: size, corner: 10, device: renderer.device))
        var sheets = PeelSheets(), pictures: [ScreenshotKey: MTLTexture] = [:]
        for (name, colour) in [("first", NSColor.red), ("second", .blue)] {
            let key = ScreenshotKey(asGiven: "/shots/\(name).png")
            let image = NSImage(size: size, flipped: false) { colour.setFill(); $0.fill(); return true }
            let card = Card(id: UUID(), shot: Screenshot(key: key), image: image, pointSize: size, size: size, agent: nil)
            pictures[key] = try XCTUnwrap(PeelPicture(card, size: size, scale: 1, ui: UITweaks()).draw().flatMap(renderer.texture(of:)))
            sheets.cover(card.id, key, path: path(size, 1), pace: PeelPace(), place: PeelPlace(middle), scale: 1, dim: 0)
        }
        let drawings = try sheets.fromLowest.map { sheet in
            let look = sheets.look(of: sheet, at: start)
            return PeelDrawing(shape: look.shape, place: look.place, scale: look.scale, dim: look.dim, mesh: mesh, picture: try XCTUnwrap(pictures[sheet.key]),
                               castsShadow: false, touching: false, loose: 0, fade: SIMD4(-2, -1, 1000, 1001))
        }
        let shown = MTLTextureDescriptor.texture2DDescriptor(pixelFormat: PeelRenderer.pixelFormat, width: 300, height: 200, mipmapped: false)
        shown.usage = .renderTarget
        shown.storageMode = .shared
        let texture = try XCTUnwrap(renderer.device.makeTexture(descriptor: shown)), commands = try XCTUnwrap(renderer.queue.makeCommandBuffer())
        renderer.draw(drawings, surround: PeelSurround(UITweaks()), area: area, into: texture, with: commands)
        commands.commit()
        commands.waitUntilCompleted()
        var pixel = [UInt8](repeating: 0, count: 4)
        texture.getBytes(&pixel, bytesPerRow: 4, from: MTLRegionMake2D(150, 100, 1, 1), mipmapLevel: 0)
        XCTAssertGreaterThan(pixel[2], 200)
        XCTAssertLessThan(pixel[0], 100)
    }

    func testUndoOfASheetThatHasNotMovedDropsIt() {
        var sheets = PeelSheets()
        let key = cover(&sheets, 1)[0]
        XCTAssertEqual(sheets.comeBack(key, as: UUID(), at: start), .uncovered)
        XCTAssertTrue(sheets.isEmpty)
    }
}
