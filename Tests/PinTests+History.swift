import AppKit
import XCTest

extension PinTests {
    func testAPinStepUndoesAndRedoesAndSurvivesTheFile() throws {
        let kept = pin(1), moved = pin(2)
        var after = moved
        after.place = .point(CGPoint(x: 400, y: 300))
        let step = EditStep(name: .move, changes: [], selectionBefore: [], selectionAfter: [],
                            pins: [EditStep.PinChange(id: kept.id, before: kept, after: nil), EditStep.PinChange(id: moved.id, before: moved, after: after)])
        let now = Drawing(key: key, pixels: pixels, pointScale: 2, marks: [], pins: [after], nextPin: 3)
        let undone = step.applied(to: now, forward: false)
        XCTAssertEqual(undone.pins, [kept, moved], "the deleted pin comes back with its number, in number order")
        XCTAssertEqual(undone.nextPin, 3)
        XCTAssertEqual(step.applied(to: undone, forward: true).pins, [after])

        try store.write(now, history: EditorHistory(undo: [.drawing(step)]))
        let read = try XCTUnwrap(store.read(key: key, pixels: pixels, style: .standard))
        let history = store.readHistory(key: key, pixels: pixels, marks: read.marks, pins: read.pins)
        guard case .drawing(let back)? = history.undo.first else { return XCTFail("the pin step was dropped: \(lines.all)") }
        XCTAssertEqual(back.applied(to: read, forward: false).pins, [kept, moved])

        var further = after
        further.place = .point(CGPoint(x: 500, y: 300))
        let next = EditStep(name: .move, changes: [], selectionBefore: [], selectionAfter: [],
                            pins: [EditStep.PinChange(id: moved.id, before: after, after: further)])
        let merged = try XCTUnwrap(step.merged(with: next))
        XCTAssertEqual(merged.pins.first { $0.id == moved.id }?.after, further)
        XCTAssertEqual(merged.applied(to: now, forward: false).pins, [kept, moved])
        let back2 = EditStep(name: .move, changes: [], selectionBefore: [], selectionAfter: [],
                             pins: [EditStep.PinChange(id: moved.id, before: further, after: after)])
        XCTAssertNil(next.merged(with: back2), "a move and its reverse leave nothing to undo")
    }

    func testAStoredStepThatNamesAPinTwiceDropsTheHistory() throws {
        let one = pin(1)
        let change = EditStep.PinChange(id: one.id, before: nil, after: one)
        let twice = EditorHistory(undo: [.drawing(EditStep(name: .rectangle, changes: [], selectionBefore: [], selectionAfter: [], pins: [change, change]))])
        let drawing = Drawing(key: key, pixels: pixels, pointScale: 2, marks: [], pins: [one], nextPin: 2)
        try store.write(drawing, history: twice)
        XCTAssertTrue(store.readHistory(key: key, pixels: pixels, marks: [], pins: [one]).isEmpty)
        XCTAssertTrue(lines.all.contains { $0.contains("names a pin twice") }, "\(lines.all)")
    }

    func testAHistoryIsDroppedOnceItsPinsChangedOutsideTheEditor() throws {
        let one = pin(1)
        let added = EditorHistory(undo: [.drawing(EditStep(name: .rectangle, changes: [], selectionBefore: [], selectionAfter: [],
                                                           pins: [EditStep.PinChange(id: one.id, before: nil, after: one)]))])
        try store.write(Drawing(key: key, pixels: pixels, pointScale: 2, marks: [], pins: [one], nextPin: 2), history: added)
        var object = try file()
        var pins = try XCTUnwrap(object["pins"] as? [[String: Any]])
        pins[0]["x"] = 101
        object["pins"] = pins
        try put(object)
        let read = try XCTUnwrap(store.read(key: key, pixels: pixels, style: .standard))
        XCTAssertTrue(store.readHistory(key: key, pixels: pixels, marks: read.marks, pins: read.pins).isEmpty)
        XCTAssertEqual(lines.all.filter { $0.contains("history dropped") && $0.contains("the drawing or the message changed") }.count, 1, "\(lines.all)")
    }

}
