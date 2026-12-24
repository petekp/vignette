import AppKit
import XCTest

@MainActor
extension FolderWritesTests {
    // MARK: Removals

    /// Catches a stale listing removing a file the app just wrote, a held-back removal never
    /// confirmed, confirmed twice or leaving only its card, a listing of one folder dropping the
    /// removals held back for another, or a later write not holding back removals from a listing
    /// that was current until then.
    func testARemovalFromAnOlderListingWaitsForANewerOne() throws {
        let other = base.appendingPathComponent("other")
        try FileManager.default.createDirectory(at: other, withIntermediateDirectories: true)
        _ = try source("same.png", in: folder)
        writes.published(Screenshot(key: folder.appendingPathComponent("r.png").screenshotKey))
        events = []
        let gone = folder.appendingPathComponent("gone.png")
        // Held back for the folder watched before; the current folder holds a file of the same name.
        let elsewhere = other.appendingPathComponent("same.png")
        writes.removed([gone].map(\.screenshotKey), in: try inventory(observedAt: 5))
        writes.removed([elsewhere].map(\.screenshotKey), in: ScreenshotWatcher.Inventory(folder: other, names: [], dates: [:], observedAt: 5))
        XCTAssertEqual(events, [])
        writes.listed(try inventory(observedAt: 5))
        XCTAssertEqual(events, [.rescan("after an app write")])
        events = []
        writes.listed(try inventory(observedAt: 10))
        XCTAssertEqual(events, settled(10) + leaves(gone, 10))
        events = []
        writes.listed(try inventory(observedAt: 12))
        XCTAssertEqual(events, settled(12))
        events = []
        writes.listed(ScreenshotWatcher.Inventory(folder: other, names: [], dates: [:], observedAt: 13))
        XCTAssertEqual(events, settled(13) + leaves(elsewhere, 13))

        clock = 20
        writes.published(Screenshot(key: folder.appendingPathComponent("r2.png").screenshotKey))
        events = []
        writes.removed([gone].map(\.screenshotKey), in: try inventory(observedAt: 15))
        XCTAssertEqual(events, [])
    }

    /// Catches a file replaced in place being removed as gone, a held-back entry that never clears,
    /// or a confirmed removal waiting on an unconfirmed one reported with it.
    func testAnUnconfirmedRemovalWaitsForALaterListing() throws {
        let file = try source("x.png", in: folder)
        let gone = folder.appendingPathComponent("gone.png")
        writes.removed([gone, file].map(\.screenshotKey), in: try inventory(observedAt: 5))
        XCTAssertEqual(events, [.rescan("after an unconfirmed removal")] + leaves(gone, 5))
        events = []
        writes.listed(try inventory(observedAt: 6))
        XCTAssertEqual(events, settled(6))
        events = []
        try FileManager.default.removeItem(at: file)
        writes.listed(try inventory(observedAt: 7))
        XCTAssertEqual(events, settled(7))
    }

    /// Catches a party to the fan-out dropped or doubled, or the listing's time not reaching the drawings.
    func testAWatcherRemovalTellsEachOnceInOrder() throws {
        let gone = folder.appendingPathComponent("a.png")
        writes.removed([gone].map(\.screenshotKey), in: try inventory(observedAt: 20))
        XCTAssertEqual(events, leaves(gone, 20))
    }

    /// Catches a renamed file being told to the drawings before its card, or as a removal.
    func testAWatcherRenameTellsTheCardsThenTheDrawingsAndNoRemoval() throws {
        let from = folder.appendingPathComponent("a.png"), to = folder.appendingPathComponent("b.png")
        writes.renamed([(from: from.screenshotKey, to: to.screenshotKey)], in: try inventory(observedAt: 20))
        XCTAssertEqual(events, [.renameCards([from.screenshotKey], [to.screenshotKey]),
                                .renameDrawings([from.screenshotKey], [to.screenshotKey])])
    }

    /// Catches a rename from a listing older than an app write landing early, or after the sweep
    /// that would take the old name's drawing as the drawing of a file that is gone.
    func testARenameFromAnOlderListingWaitsForANewerOneAndComesBeforeTheSweep() throws {
        let from = folder.appendingPathComponent("a.png"), to = folder.appendingPathComponent("b.png")
        writes.add(request(file: try source()))
        XCTAssertTrue(writes.arrived(folder.appendingPathComponent("src.png").screenshotKey))
        events = []
        writes.renamed([(from: from.screenshotKey, to: to.screenshotKey)], in: try inventory(observedAt: 5))
        XCTAssertEqual(events, [])
        writes.listed(try inventory(observedAt: 12))
        XCTAssertEqual(events, [.renameCards([from.screenshotKey], [to.screenshotKey]),
                                .renameDrawings([from.screenshotKey], [to.screenshotKey])] + settled(12))
    }

    /// Catches a file whose trash failed losing its card, drawing or reply record, or the trash and
    /// the watcher fanning out through copies that differ.
    func testTrashTellsTheStackTheDrawingsAndTheRequestsOnce() throws {
        let a = try source("a.png", in: folder)
        let b = try source("b.png", in: folder)
        trashFailsFor = "b.png"
        var failed: [Screenshot] = []
        writes.trash([Screenshot(key: a.screenshotKey), Screenshot(key: b.screenshotKey)], peels: true) { failed = $1 }
        XCTAssertEqual(events, [.removeCards([a, b], peels: true), .removeDrawings([a.screenshotKey], .infinity), .fileRemoved(a)])
        XCTAssertEqual(failed.map(\.url), [b])
        XCTAssertTrue(FileManager.default.fileExists(atPath: b.path))
        XCTAssertFalse(FileManager.default.fileExists(atPath: a.path))
    }

    /// Catches a drawing or a reply record going before its file is in the Trash, a listing that shows
    /// the file meanwhile, or the watcher's report of its leaving being handled as well.
    func testAFileOnItsWayToTheTrashKeepsItsDrawingAndIsNeitherListedNorReported() throws {
        let a = try source("a.png", in: folder)
        holdsMoves = true
        writes.trash([Screenshot(key: a.screenshotKey)])
        XCTAssertEqual(events, [.removeCards([a])])
        XCTAssertTrue(writes.isLeaving(a.screenshotKey))
        events = []

        let without = ScreenshotWatcher.Inventory(folder: folder, names: [], dates: [:], observedAt: 20)
        writes.removed([a.screenshotKey], in: without)
        XCTAssertEqual(events, [])
        held.removeFirst()()
        XCTAssertEqual(events, [.removeDrawings([a.screenshotKey], .infinity), .fileRemoved(a)])
        XCTAssertFalse(writes.isLeaving(a.screenshotKey))
        events = []
        writes.listed(try inventory(observedAt: 21))
        XCTAssertEqual(events, settled(21))
    }

    func testADeleteThatWaitedLeavesANewFileThatTookTheNameAlone() throws {
        let a = try source("a.png", in: folder), b = folder.appendingPathComponent("b.png")
        holdsMoves = true
        var trashed: [Screenshot] = [], failed: [Screenshot] = []
        writes.trash([Screenshot(key: a.screenshotKey)]) { (trashed, failed) = ($0.map(\.shot), $1) }
        try FileManager.default.moveItem(at: a, to: b)
        try png(8).write(to: a)
        held.removeFirst()()
        XCTAssertEqual(try listing(), ["a.png", "b.png"])
        XCTAssertEqual(trashed.map(\.url), [])
        XCTAssertEqual(failed.map(\.url), [a])
        XCTAssertEqual(events, [.removeCards([a])])
    }

    /// Catches a report held back for a move that then failed never being settled.
    func testARemovalReportedDuringAMoveThatFailsIsSettledByTheNextListing() throws {
        let a = try source("a.png", in: folder)
        holdsMoves = true
        writes.trash([Screenshot(key: a.screenshotKey)])
        try FileManager.default.removeItem(at: a)
        writes.removed([a.screenshotKey], in: try inventory(observedAt: 20))
        events = []
        trashFailsFor = "a.png"
        held.removeFirst()()
        XCTAssertEqual(events, [.rescan("after a failed move to the Trash")])
        events = []
        writes.listed(try inventory(observedAt: 21))
        XCTAssertEqual(events, settled(21) + leaves(a, 21))
    }

    func testAFileDeletedAgainAndPutBackByFinderIsANewArrival() throws {
        let a = folder.appendingPathComponent("a.png")
        writes.putBack([FolderWrites.Trashed(shot: Screenshot(key: a.screenshotKey), inTrash: try source("a.png"))]) { _, _ in }
        writes.trash([Screenshot(key: a.screenshotKey)])
        _ = try source("a.png", in: folder)
        XCTAssertFalse(writes.arrived(a.screenshotKey))
    }

    func testDeletingAScreenshotCancelsWhatItHoldsBeforeItsFileMoves() throws {
        let a = try source("a.png", in: folder)
        var cancelled: [URL] = []
        writes.callbacks.cancelHeld = { cancelled.append($0.url) }
        holdsMoves = true
        writes.trash([Screenshot(key: a.screenshotKey)])
        XCTAssertEqual(cancelled, [a])
    }

    func testANewFileNeverTakesTheNameOfOneThatIsMoving() throws {
        let a = try source("a.png", in: folder)
        holdsMoves = true
        writes.trash([Screenshot(key: a.screenshotKey)])
        try FileManager.default.removeItem(at: a)
        XCTAssertEqual(try writes.writeStitch(png(), in: folder, as: "a.png").name, "a 2.png")
        writes.add(request(file: try source("a.png")))
        XCTAssertEqual(try listing(), ["a 2.png", "a 3.png"])
    }

    func testAnotherFileThatTookTheNameOfOneComingBackGetsItsCard() throws {
        let a = folder.appendingPathComponent("a.png")
        holdsMoves = true
        writes.putBack([FolderWrites.Trashed(shot: Screenshot(key: a.screenshotKey), inTrash: try source("a.png"))]) { _, _ in }
        _ = try source("a.png", in: folder)
        XCTAssertTrue(writes.arrived(a.screenshotKey))
        held.removeFirst()()
        XCTAssertEqual(events, [.present(a, false)])
        XCTAssertFalse(writes.arrived(a.screenshotKey))
    }
}
