import AppKit
import Metal
import XCTest

@MainActor
final class PeelStackTests: XCTestCase {
    private var folder: URL!
    private var controller: ThumbnailController!
    private var onDisk: [ScreenshotKey] = []
    private var trashFailsAfter: Double?

    override func setUp() async throws {
        try XCTSkipIf(PeelRenderer.shared == nil, "needs Metal")
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("peel-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
        onDisk = []
        trashFailsAfter = nil
        controller = ThumbnailController()
        controller.timeline.files = UndoTimeline.Files(
            trash: { [unowned self] shots, peels, done in
                onDisk.removeAll { key in shots.contains { $0.key == key } }
                controller.remove(shots, peels: peels)
                if let delay = trashFailsAfter {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) {
                        self.onDisk += shots.map(\.key)
                        done([], shots)
                    }
                    return
                }
                let gone = shots.map { FolderWrites.Trashed(shot: $0, inTrash: URL(fileURLWithPath: "/trash/\($0.key.name)")) }
                DispatchQueue.main.async { done(gone, []) }
            },
            putBack: { [unowned self] trashed, done in
                onDisk += trashed.map(\.shot.key)
                DispatchQueue.main.async { done(trashed.map(\.shot), []) }
            },
            exists: { [unowned self] in onDisk.contains($0.key) }, identity: { _ in FileIdentity(size: 1, modified: .distantPast) })
        controller.recentListing = { [unowned self] in (onDisk.sorted { $0.name > $1.name }.map(Screenshot.init(key:)), "") }
    }

    override func tearDown() async throws {
        controller?.dismiss(by: .esc)
        if controller != nil { run(0.8) }
        if let folder { try? FileManager.default.removeItem(at: folder) }
    }

    private func png() throws -> Data {
        let context = try XCTUnwrap(CGContext(data: nil, width: 440, height: 280, bitsPerComponent: 8, bytesPerRow: 0,
                                              space: CGColorSpaceCreateDeviceRGB(), bitmapInfo: CGImageAlphaInfo.premultipliedLast.rawValue))
        context.setFillColor(CGColor(gray: 0.6, alpha: 1))
        context.fill(CGRect(x: 0, y: 0, width: 440, height: 280))
        return try XCTUnwrap(NSBitmapImageRep(cgImage: XCTUnwrap(context.makeImage())).representation(using: .png, properties: [:]))
    }

    private func open(_ count: Int) throws {
        let picture = try png()
        for index in 0..<count {
            let name = String(format: "Screenshot %03d.png", index)
            try picture.write(to: folder.appendingPathComponent(name))
            onDisk.append(ScreenshotKey(folder: folder, name: name))
        }
        _ = controller.toggleRecent(by: .url)
        run(0.8)
        XCTAssertEqual(controller.model.cards.count, count)
    }

    private func skipWithoutSheets() throws {
        try XCTSkipIf(Settings.shared.motionScale == 0, "Reduce Motion is on, so a deleted card fades and no sheet runs")
    }

    private func run(_ seconds: Double, until done: () -> Bool = { false }) {
        let end = CACurrentMediaTime() + seconds
        while CACurrentMediaTime() < end, !done() {
            autoreleasepool {
                RunLoop.main.run(until: Date().addingTimeInterval(0.006))
                if controller.peels.isRunning { controller.peels.step(to: CACurrentMediaTime() + 0.008) }
            }
        }
    }

    private func delete(_ indices: Int...) { controller.timeline.trash(indices.map { controller.model.cards[$0].shot }) }

    private func assertAtRest(_ cards: Int, file: StaticString = #filePath, line: UInt = #line) {
        run(3) { !controller.peels.isRunning }
        let model = controller.model
        XCTAssertEqual(model.cards.count, cards, file: file, line: line)
        XCTAssertEqual(Set(model.cards.map(\.shot.key)), Set(onDisk), file: file, line: line)
        XCTAssertTrue(model.gaps.isEmpty && model.forming.isEmpty && model.unbuilt.isEmpty && model.selectionEntrance == nil, file: file, line: line)
        XCTAssertEqual(model.liftLeft, .zero, file: file, line: line)
        XCTAssertFalse(controller.peels.isRunning, file: file, line: line)
    }

    func testADeletedCardPeelsAndItsPlaceStaysOpenUntilItHasLifted() throws {
        try skipWithoutSheets()
        try open(4)
        delete(1)
        XCTAssertEqual(controller.model.cards.count, 3)
        XCTAssertEqual(controller.model.gaps.count, 1)
        XCTAssertTrue(controller.peels.holdsSlots)
        run(1) { controller.model.gaps.isEmpty }
        XCTAssertFalse(controller.peels.holdsSlots)
        XCTAssertTrue(controller.peels.isBusy)
        run(1)
        assertAtRest(3)
    }

    func testTheCardsThatCloseThreeGapsDoNotJumpTheLastOfTheWay() throws {
        try skipWithoutSheets()
        try open(6)
        delete(1, 2, 3)
        run(1) { controller.model.gaps.isEmpty }
        let card = try XCTUnwrap(controller.model.cards.dropFirst().first)
        var heights = [controller.drawnFrame(of: card).minY]
        run(1) {
            let height = controller.drawnFrame(of: card).minY
            if height != heights.last { heights.append(height) }
            return false
        }
        XCTAssertGreaterThan(heights.count, 3)
        let landing = try XCTUnwrap(zip(heights, heights.dropFirst()).map { abs($1 - $0) }.last)
        XCTAssertLessThan(landing, 1)
        assertAtRest(3)
    }

    func testAFileThatLeavesTheFolderAndAStitchAndItsUndoDoNotPeel() throws {
        try open(4)
        let gone = controller.model.cards[1].shot
        onDisk.removeAll { $0 == gone.key }
        controller.remove([gone])
        XCTAssertTrue(controller.model.gaps.isEmpty)
        XCTAssertFalse(controller.peels.isBusy)
        run(0.5)
        let column = controller.model.cards.map(\.shot.key), stitch = controller.model.cards[0].shot
        controller.timeline.stitched(stitch, takenOut: [], column: column)
        controller.timeline.undo()
        run(0.05)
        XCTAssertEqual(controller.model.cards.count, 2)
        XCTAssertTrue(controller.model.gaps.isEmpty)
        XCTAssertFalse(controller.peels.isBusy)
    }

    func testUndoBringsTheCardBackWhereverItsSheetIs() throws {
        try open(4)
        for moment in [0.0, 0.05, 0.2, 0.42, 1.0] {
            delete(1)
            run(moment)
            controller.timeline.undo()
            run(1.2)
            assertAtRest(4)
        }
    }

    func testADeleteTheTrashRefusesBringsTheCardBackWhereverItsSheetIs() throws {
        try open(4)
        for moment in [0.0, 0.05, 0.2, 0.42, 1.0] {
            trashFailsAfter = moment
            delete(1)
            run(moment + 1.2)
            assertAtRest(4)
        }
    }

    func testUndoingTheSecondOfTwoQuickDeletesStillClosesTheFirstOnesPlace() throws {
        try open(4)
        for (between, moment) in [(0.02, 0.0), (0.1, 0.05), (0.2, 0.2), (0.3, 0.3)] {
            delete(1)
            run(between)
            delete(1)
            run(moment)
            controller.timeline.undo()
            run(1.4)
            assertAtRest(3)
            controller.timeline.undo()
            run(1.4)
            assertAtRest(4)
        }
    }

    func testAnUndoAndARedoInTheSameTurnLeaveTheCardDeleted() throws {
        try open(4)
        for moment in [0.05, 0.3, 1.0] {
            delete(1)
            run(moment)
            controller.timeline.undo()
            controller.timeline.redo()
            run(1.4)
            assertAtRest(3)
            XCTAssertNil(controller.handInCorner)
            controller.timeline.undo()
            run(1.2)
            assertAtRest(4)
        }
    }

    func testDeletesInARowDoNotHoldBackTheFirstOnesSheets() throws {
        try skipWithoutSheets()
        try open(20)
        for _ in 0..<12 {
            delete(0)
            run(0.01)
        }
        XCTAssertTrue(controller.peels.sheets.sheets.contains { $0.phase == .moving })
        run(2)
        assertAtRest(8)
    }

    func testACardWhoseSheetHasNoScreenLeavesAndComesBackWithoutOne() throws {
        try open(2)
        let stage = PeelStage(), card = controller.model.cards[0]
        let peeling = PeelCard(card: card, size: card.size, slot: SIMD2(100, 100), centre: SIMD2(100, 100))
        var said: [String] = []
        stage.covered = { said.append("covered \($0.count)") }
        stage.letGo = { said.append("let go") }
        stage.landed = { _ in said.append("landed") }
        stage.peel([peeling], ui: UITweaks())
        run(0.05)
        _ = stage.bringBack([peeling], ui: UITweaks())
        run(0.05)
        XCTAssertEqual(said, ["covered 1", "let go", "landed"])
    }

    func testAStackReopenedAsItsGapsCloseStandsWhereItBelongs() throws {
        try open(4)
        delete(1)
        run(1) { controller.model.gaps.isEmpty }
        controller.dismiss(by: .esc)
        run(0.02)
        _ = controller.toggleRecent(by: .url)
        run(1.5)
        assertAtRest(3)
    }

    func testDeletingAgainWhileTheSheetComesBackTakesTheCardAway() throws {
        try open(4)
        delete(1)
        run(1)
        controller.timeline.undo()
        run(0.15)
        controller.timeline.redo()
        run(1.3)
        assertAtRest(3)
    }

    func testDeletingAgainAsTheSheetLandsPeelsTheCardOffAgain() throws {
        try skipWithoutSheets()
        try open(4)
        delete(1)
        run(1)
        controller.timeline.undo()
        run(1) { controller.peels.sheets.sheets.contains(where: \.isReturning) }
        let returned = try XCTUnwrap(controller.peels.sheets.sheets.first(where: \.isReturning))
        var landing = CACurrentMediaTime()
        while !returned.run.hasEnded(at: landing) { landing += 0.001 }
        controller.peels.step(to: landing)
        XCTAssertEqual(controller.peels.sheets.sheet(of: returned.key)?.phase, .landing)
        controller.timeline.redo()
        XCTAssertEqual(controller.peels.sheets.sheet(of: returned.key)?.run.isLeaving, true)
        XCTAssertEqual(controller.model.gaps.count, 1)
        run(1.4)
        assertAtRest(3)
    }

    func testTheStackClosesOnceItsLastSheetsHaveLifted() throws {
        try open(3)
        delete(0, 1, 2)
        run(0.1)
        XCTAssertTrue(controller.visible)
        run(1) { !controller.visible }
        XCTAssertFalse(controller.visible)
        run(1.2)
        XCTAssertFalse(controller.peels.isRunning)
        XCTAssertFalse(controller.panel.isVisible)
    }

    func testACardFadesAwayAndBackWithNoSheetWhenMotionIsOff() throws {
        Settings.shared.update { $0.ui.motion = 0 }
        defer { Settings.shared.update { $0.ui.motion = 1 } }
        try open(4)
        delete(1)
        XCTAssertFalse(controller.peels.isBusy)
        run(0.3)
        assertAtRest(3)
        controller.timeline.undo()
        XCTAssertFalse(controller.peels.isBusy)
        run(0.5)
        assertAtRest(4)
        XCTAssertTrue(controller.model.faded.isEmpty)
    }

    func testClosingTheStackPartwayLeavesNoSheet() throws {
        try open(4)
        delete(1)
        run(0.1)
        controller.dismiss(by: .esc)
        run(1.4)
        XCTAssertFalse(controller.peels.isRunning)
        XCTAssertFalse(controller.panel.isVisible)
        XCTAssertTrue(controller.model.gaps.isEmpty)
    }

    func testDrawingMemoryIsBackWhereItStartedAfterManyDeletes() throws {
        let device = try XCTUnwrap(PeelRenderer.shared).device
        try open(6)
        func round() {
            delete(0, 1, 2)
            run(1.1)
            controller.timeline.undo()
            run(1.8)
        }
        round()
        let before = device.currentAllocatedSize
        for _ in 0..<5 { round() }
        assertAtRest(6)
        XCTAssertLessThan(device.currentAllocatedSize, before + 4 << 20)
    }
}
