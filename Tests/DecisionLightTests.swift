import XCTest

final class DecisionLightTests: XCTestCase {
    private static let frame = 1.0 / 120
    private static let rowHeight: CGFloat = 50

    private struct Sample {
        let time: CFTimeInterval
        let row: Int?
        let strength: CGFloat
        let opening: CGRect
    }

    private struct List {
        var areas: [CGRect?]
        var light = DecisionLight(moveSeconds: 0.3, fadeSeconds: 0.2)
        var row: Int?
        var time: CFTimeInterval = 100
        var samples: [Sample] = []

        init(_ areas: [CGRect?], moveSeconds: Double = 0.3) {
            self.areas = areas
            light = DecisionLight(moveSeconds: moveSeconds, fadeSeconds: 0.2)
        }

        var height: CGFloat { CGFloat(areas.count) * DecisionLightTests.rowHeight }

        mutating func point(at y: CGFloat?) {
            let now: Int? = y.flatMap { y in y >= 0 && y < height ? Int(y / DecisionLightTests.rowHeight) : nil }
            if now != row {
                if row != nil { light.leave(at: time) }
                if let now { light.show(areas[now], by: .pointer, at: time) }
                row = now
            }
            light.step(to: time)
            samples.append(Sample(time: time, row: row, strength: light.strength, opening: light.opening))
            time += DecisionLightTests.frame
        }

        mutating func move(from start: CGFloat?, to end: CGFloat?, seconds: Double) {
            let frames = max(1, Int((seconds / DecisionLightTests.frame).rounded()))
            for index in 1...frames {
                guard let start, let end else { point(at: end); continue }
                point(at: start + (end - start) * CGFloat(index) / CGFloat(frames))
            }
        }

        mutating func hold(_ y: CGFloat?, seconds: Double) {
            move(from: y, to: y, seconds: seconds)
        }

        func center(of row: Int) -> CGFloat { (CGFloat(row) + 0.5) * DecisionLightTests.rowHeight }
        func boundary(after row: Int) -> CGFloat { CGFloat(row + 1) * DecisionLightTests.rowHeight }
    }

    private static func area(_ index: Int) -> CGRect {
        CGRect(x: 0.1 + 0.15 * CGFloat(index), y: 0.05 + 0.18 * CGFloat(index), width: 0.2 + 0.05 * CGFloat(index % 2), height: 0.12)
    }

    private static func largestStep(_ samples: ArraySlice<Sample>) -> CGFloat {
        zip(samples, samples.dropFirst()).filter { max($0.strength, $1.strength) >= DecisionLight.unseen }.map { before, after in
            [after.opening.minX - before.opening.minX, after.opening.minY - before.opening.minY,
             after.opening.width - before.opening.width, after.opening.height - before.opening.height].map(abs).max() ?? 0
        }.max() ?? 0
    }

    func testTheDimmingHoldsFullStrengthFromOneOptionWithAPartToTheNext() {
        var list = List((0..<5).map { Optional(Self.area($0)) })
        list.move(from: nil, to: list.center(of: 0), seconds: Self.frame)
        list.hold(list.center(of: 0), seconds: 0.5)
        XCTAssertEqual(list.light.strength, 1)
        let lit = list.samples.count

        list.move(from: list.center(of: 0), to: list.center(of: 4), seconds: 1.5)
        list.move(from: list.center(of: 4), to: list.center(of: 0), seconds: 1.5)
        for row in 0..<4 {
            let edge = list.boundary(after: row)
            list.move(from: edge - 4, to: edge + 4, seconds: 0.8)
            list.move(from: edge + 4, to: edge - 4, seconds: 0.8)
        }
        list.move(from: list.center(of: 0), to: list.center(of: 4), seconds: 0.04)
        list.hold(list.center(of: 4), seconds: 0.8)

        let after = list.samples[lit...]
        XCTAssertGreaterThan(Set(after.compactMap(\.row)).count, 4, "the path crossed every option")
        XCTAssertEqual(after.map(\.strength).min(), 1, "the dimming never dips between two options that light a part")
        XCTAssertLessThan(Self.largestStep(after), 0.08, "the opening moves on a spring, never jumping")
        XCTAssertEqual(list.light.opening.minY, Self.area(4).minY, accuracy: 0.001)
    }

    func testAFastSweepGoesStraightToTheLastOption() {
        var list = List((0..<5).map { Optional(Self.area($0)) })
        list.move(from: nil, to: list.center(of: 0), seconds: Self.frame)
        list.hold(list.center(of: 0), seconds: 0.5)
        let start = list.samples.count
        list.move(from: list.center(of: 0), to: list.center(of: 4), seconds: 0.05)
        list.hold(list.center(of: 4), seconds: 0.8)

        let ys = list.samples[start...].map(\.opening.minY)
        let steps = zip(ys, ys.dropFirst()).map { $1 - $0 }.filter { abs($0) > 1e-6 }
        let turns = zip(steps, steps.dropFirst()).filter { ($0 > 0) != ($1 > 0) }.count
        XCTAssertLessThanOrEqual(turns, 1, "the opening heads for the last option without stopping on the ones passed")
        XCTAssertLessThan(abs(ys.max()! - Self.area(4).minY), 0.02, "it overshoots the last option by little or nothing")
        XCTAssertEqual(ys.last!, Self.area(4).minY, accuracy: 0.0005)
    }

    func testAnOptionWithNoPartEasesTheDimmingOutAndBack() {
        var list = List([Self.area(0), nil, Self.area(2)])
        list.move(from: nil, to: list.center(of: 0), seconds: Self.frame)
        list.hold(list.center(of: 0), seconds: 0.5)
        let start = list.samples.count
        list.move(from: list.center(of: 0), to: list.center(of: 2), seconds: 0.6)
        list.hold(list.center(of: 2), seconds: 0.6)

        let run = list.samples[start...]
        let strengths = run.map(\.strength)
        XCTAssertLessThan(strengths.min()!, 0.6, "over the option with no part the dimming eases out")
        XCTAssertEqual(strengths.last, 1, "and back once an option lights a part again")
        let largestFade = zip(strengths, strengths.dropFirst()).map { abs($1 - $0) }.max()!
        XCTAssertLessThan(largestFade, 0.12, "it never snaps")
        XCTAssertLessThan(Self.largestStep(run), 0.08, "the opening moves only while it can't be seen")
        XCTAssertTrue(run.filter { $0.row == 1 }.allSatisfy { $0.opening.minY <= Self.area(2).minY },
                      "the opening waits where it was while nothing is lit")
    }

    func testLeavingTheListClearsTheDimmingOnlyAfterTheGrace() {
        var list = List([Self.area(0), Self.area(1)])
        list.move(from: nil, to: list.center(of: 1), seconds: Self.frame)
        list.hold(list.center(of: 1), seconds: 0.5)
        let start = list.samples.count
        list.hold(-20, seconds: 0.08)
        list.hold(list.center(of: 1), seconds: 0.3)
        XCTAssertEqual(list.samples[start...].map(\.strength).min(), 1, "back within the grace, nothing changes")

        list.hold(-20, seconds: list.light.graceSeconds - Self.frame)
        XCTAssertEqual(list.light.strength, 1)
        list.hold(-20, seconds: 0.6)
        XCTAssertEqual(list.light.strength, 0)
        XCTAssertNil(list.light.source)
        XCTAssertFalse(list.light.isMoving(at: list.time))
    }

    func testWithReduceMotionTheOpeningMovesAtOnceAndOnlyTheDimmingFades() {
        var list = List([Self.area(0), Self.area(3)], moveSeconds: 0)
        list.move(from: nil, to: list.center(of: 0), seconds: Self.frame)
        Self.assertNear(list.light.opening, Self.area(0))
        XCTAssertLessThan(list.light.strength, 0.5, "the dimming fades in")
        list.hold(list.center(of: 0), seconds: 0.5)
        list.move(from: list.center(of: 0), to: list.center(of: 1), seconds: Self.frame)
        Self.assertNear(list.light.opening, Self.area(3))
        XCTAssertEqual(list.light.strength, 1)
    }

    func testAKeysLightOutlastsThePointerLeavingAndGoesWhenCleared() {
        var light = DecisionLight(moveSeconds: 0.3, fadeSeconds: 0.2)
        light.show(Self.area(0), by: .key, at: 0)
        light.step(to: 0.5)
        light.leave(at: 0.5)
        light.step(to: 1.5)
        XCTAssertEqual(light.strength, 1, "the pointer leaving the list does not take a key's light")
        XCTAssertEqual(light.source, .key)
        light.clear(at: 1.5)
        light.step(to: 1.5 + Self.frame)
        XCTAssertGreaterThan(light.strength, 0.5, "it fades")
        light.step(to: 3)
        XCTAssertEqual(light.strength, 0)
    }

    func testTheEdgeTurnsRedGraduallyForAnOptionThatCantBeUndone() {
        var light = DecisionLight(moveSeconds: 0.3, fadeSeconds: 0.2)
        light.show(Self.area(0), by: .pointer, at: 0)
        light.step(to: 0.5)
        XCTAssertEqual(light.danger, 0)
        light.show(Self.area(1), destructive: true, by: .pointer, at: 0.5)
        light.step(to: 0.5 + Self.frame)
        XCTAssertGreaterThan(light.danger, 0)
        XCTAssertLessThan(light.danger, 0.2, "the edge does not change colour in one frame")
        light.step(to: 1.5)
        XCTAssertEqual(light.danger, 1)

        var fresh = DecisionLight(moveSeconds: 0.3, fadeSeconds: 0.2)
        fresh.show(Self.area(1), destructive: true, by: .key, at: 0)
        XCTAssertEqual(fresh.danger, 1, "a light that comes up on such an option is red from its first frame")
    }

    func testAPartIsKeptInsideThePicture() {
        var light = DecisionLight(moveSeconds: 0.3, fadeSeconds: 0.2)
        light.show(CGRect(x: 0.8, y: -0.1, width: 0.5, height: 0.3), by: .pointer, at: 0)
        Self.assertNear(light.opening, CGRect(x: 0.8, y: 0, width: 0.2, height: 0.2))
        light.show(CGRect(x: 0.5, y: 0.5, width: -0.25, height: 0.25), by: .pointer, at: 0)
        light.step(to: 1)
        XCTAssertEqual(light.opening.minX, 0.25, accuracy: 0.001, "a rect with a negative width is read the right way round")
        light.show(CGRect(x: 1.5, y: 0.2, width: 0.25, height: 0.25), by: .pointer, at: 1)
        light.step(to: 2)
        XCTAssertEqual(light.strength, 0, "a part wholly outside the picture lights nothing")
    }

    private static func assertNear(_ rect: CGRect, _ expected: CGRect, file: StaticString = #filePath, line: UInt = #line) {
        for (value, want) in zip([rect.minX, rect.minY, rect.width, rect.height], [expected.minX, expected.minY, expected.width, expected.height]) {
            XCTAssertEqual(value, want, accuracy: 1e-9, "\(rect) is not \(expected)", file: file, line: line)
        }
    }
}
