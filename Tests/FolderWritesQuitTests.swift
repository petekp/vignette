import XCTest

@MainActor
final class FolderWritesQuitTests: XCTestCase {
    private let folder = URL(fileURLWithPath: "/shots")
    private let queue = DispatchQueue(label: "folder-writes-quit-tests")
    private var forgotten: [String] = []

    private func shot(_ name: String) -> Screenshot { Screenshot(key: ScreenshotKey(folder: folder, name: name)) }

    private func writes(trash: @escaping @Sendable (URL) throws -> URL) -> FolderWrites {
        let queue = queue
        let writes = FolderWrites(trash: trash, moves: FolderWrites.Moves(run: { queue.async(execute: $0) }), now: { 0 })
        writes.callbacks.removeDrawings = { [unowned self] keys, _ in forgotten += keys.map(\.name) }
        return writes
    }

    func testQuittingFinishesTheMovesAskedForAndTheOnesTheyLeadTo() {
        let writes = writes { Thread.sleep(forTimeInterval: 0.02); return $0 }
        writes.trash([shot("a.png")]) { [self] _, _ in writes.trash([shot("b.png")]) }
        XCTAssertEqual(forgotten, [])
        writes.finishMoves(by: .now() + 5)
        XCTAssertEqual(forgotten, ["a.png", "b.png"])
    }

    func testQuittingBeforeAMoveEndsStartsNoOtherAndKeepsTheirDrawings() {
        let entered = DispatchSemaphore(value: 0), release = DispatchSemaphore(value: 0)
        let moved = Moved()
        let writes = writes { entered.signal(); release.wait(); moved.names.append($0.lastPathComponent); return $0 }
        writes.trash([shot("a.png"), shot("b.png")])
        writes.trash([shot("c.png")])
        entered.wait()
        writes.stopMoves(at: .now())
        release.signal()
        queue.sync {}
        XCTAssertEqual(moved.names, ["a.png"])
        XCTAssertEqual(forgotten, [])
    }

    private final class Moved: @unchecked Sendable {
        var names: [String] = []
    }
}
