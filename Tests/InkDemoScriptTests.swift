import XCTest

@MainActor
final class InkDemoScriptTests: XCTestCase {
    private let screen = InkDemoMasthead.screen
    private var scale: CGFloat { screen.width / InkDemoDesktop.size.width }

    func testEachCommentRunsInOrderAndTheNextStartsAfterTheLastEnds() {
        var end: TimeInterval = 0
        for (comment, start) in zip(InkDemoScript.comments, InkDemoScript.starts) {
            let t = comment.times
            XCTAssertGreaterThanOrEqual(start, end)
            XCTAssertLessThan(t.keys, t.click)
            XCTAssertLessThanOrEqual(t.click, t.open)
            XCTAssertLessThan(t.open, t.release)
            XCTAssertLessThan(t.release, t.typing)
            XCTAssertLessThan(t.typing, t.typed)
            XCTAssertLessThan(t.typed, t.send)
            XCTAssertLessThan(t.send, t.change)
            XCTAssertLessThan(t.change + t.changing, t.end)
            end = start + t.end
        }
        XCTAssertLessThan(end, InkDemoScript.length)
    }

    func testTheKeysAreHeldFromBeforeTheClickUntilAfterTheFieldOpens() {
        for (comment, start) in zip(InkDemoScript.comments, InkDemoScript.starts) {
            let t = comment.times
            XCTAssertFalse(InkDemoScript.chordDown(InkDemoScript.moment(at: start + t.keys - 0.01)))
            for u in [t.keys + 0.01, t.click, t.open, t.release - 0.01] {
                XCTAssertTrue(InkDemoScript.chordDown(InkDemoScript.moment(at: start + u)))
            }
            XCTAssertFalse(InkDemoScript.chordDown(InkDemoScript.moment(at: start + t.release + 0.01)))
            XCTAssertTrue(InkDemoScript.returnDown(InkDemoScript.moment(at: start + t.send - 0.05)))
        }
    }

    func testThePointerPressesWhereEachCommentIsAndRestsBetween() {
        for (comment, start) in zip(InkDemoScript.comments, InkDemoScript.starts) {
            let t = comment.times
            assertNear(InkDemoScript.pointer(InkDemoScript.moment(at: start + t.click)), comment.place.start)
            assertNear(InkDemoScript.pointer(InkDemoScript.moment(at: start + t.open)), comment.place.end)
            assertNear(InkDemoScript.pointer(InkDemoScript.moment(at: start + t.send)), comment.place.end)
            assertNear(InkDemoScript.pointer(InkDemoScript.moment(at: start + t.end - 0.01)), InkDemoScript.rest)
        }
        assertNear(InkDemoScript.pointer(InkDemoScript.moment(at: 0)), InkDemoScript.rest)
    }

    func testTheWordsAreTypedInFullBeforeReturn() {
        for (comment, start) in zip(InkDemoScript.comments, InkDemoScript.starts) {
            let t = comment.times
            XCTAssertEqual(InkDemoScript.typed(InkDemoScript.moment(at: start + t.typing - 0.01)), 0)
            XCTAssertEqual(InkDemoScript.typed(InkDemoScript.moment(at: start + t.send)), comment.words.count)
        }
    }

    func testEachFieldHangsInsideThePageBesideItsPin() {
        let style = InkDemoPlayer.markStyle()
        let page = CGRect(x: InkDemoSky.page.minX * scale, y: InkDemoSky.page.minY * scale,
                          width: InkDemoSky.page.width * scale, height: InkDemoSky.page.height * scale)
        let bounds = CGRect(origin: .zero, size: screen.size)
        for comment in InkDemoScript.comments {
            let start = comment.place.start, end = comment.place.end
            let place: Pin.Place = comment.place.isArea
                ? .area(CGRect(x: start.x * scale, y: start.y * scale, width: (end.x - start.x) * scale, height: (end.y - start.y) * scale),
                        tip: Pin.Corner(from: start, to: end))
                : .point(CGPoint(x: start.x * scale, y: start.y * scale))
            let pin = LivePin(number: 1, at: place, on: bounds, markStyle: style)
            let hung = InkDemoPlayer.fieldPlace(for: pin, markStyle: style, screenHeight: bounds.height)
            let field = CGRect(origin: hung.origin, size: CGSize(width: InkDemoField.width, height: InkDemoField.height))
            XCTAssertTrue(page.insetBy(dx: 4, dy: 4).contains(field), "\(comment.words) at \(field)")
            XCTAssertFalse(field.intersects(pin.frame(style.pin)), comment.words)
            XCTAssertEqual(field.minX, field.minX.rounded())
            XCTAssertEqual(field.minY, field.minY.rounded())
        }
    }

    func testTheVeilDimsTheScreenButItsMenuBarThePinAndItsFieldUntilItLifts() throws {
        let style = InkDemoPlayer.markStyle(), bounds = CGRect(origin: .zero, size: screen.size)
        let menuBar = InkDemoDesktop.menuBarHeight * scale
        let veil = InkDemoVeil()
        veil.place(size: bounds.size, corner: InkDemoMasthead.cornerRadius, menuBar: menuBar)
        let picture = try RenderedLayer(size: bounds.size)
        picture.root.isGeometryFlipped = true
        picture.root.addSublayer(veil.layer)
        let id = UUID()
        let pin = LivePin(number: 1, at: .point(CGPoint(x: 120, y: 140)), on: bounds, markStyle: style)
        let field = CGRect(origin: InkDemoPlayer.fieldPlace(for: pin, markStyle: style, screenHeight: bounds.height).origin,
                           size: CGSize(width: InkDemoField.width, height: InkDemoField.height))
        veil.show(pin, id: id, markStyle: style, body: field, placed: true)
        CATransaction.flush()
        let width = Int(bounds.width), height = Int(bounds.height)
        func green(_ greens: [UInt8], _ x: CGFloat, _ y: CGFloat) -> UInt8 { greens[(height - 1 - Int(y)) * width + Int(x)] }
        let dimmed = try picture.greens(at: CACurrentMediaTime() + 2)
        let strength = Settings.shared.data.ui.liveInkVeilDark
        XCTAssertEqual(Double(green(dimmed, bounds.maxX - 20, bounds.maxY - 20)), 255 - (255 - 6) * strength, accuracy: 2)
        XCTAssertEqual(green(dimmed, bounds.maxX - 20, menuBar / 2), 255, "the menu bar")
        for corner in [CGPoint(x: 0, y: height - 1), CGPoint(x: width - 1, y: height - 1)] {
            XCTAssertEqual(green(dimmed, corner.x, corner.y), 255, "past the screen's rounded corner at \(corner)")
        }
        let square = pin.square(style.pin)
        for point in [pin.tip, CGPoint(x: square.midX, y: square.midY), CGPoint(x: field.minX, y: field.minY),
                      CGPoint(x: field.maxX - 1, y: field.maxY - 1)] {
            XCTAssertEqual(green(dimmed, point.x, point.y), 255, "\(point)")
        }
        veil.lift(from: id)
        veil.show(pin, id: id, markStyle: style, body: field, placed: true)
        CATransaction.flush()
        XCTAssertEqual(try picture.greens(at: CACurrentMediaTime() + 2).min(), 255, "the veil stays away from the pin it lifted from")
    }

    func testThePictureStepsTwelveTimesASecond() {
        XCTAssertEqual(InkDemoScript.pictureTime(1.0 / 12 - 0.001), 0)
        XCTAssertEqual(InkDemoScript.pictureTime(1.0 / 12), 1.0 / 12, accuracy: 1e-9)
        XCTAssertEqual(InkDemoPicture.step(at: InkDemoScript.length - 0.001), InkDemoPicture.steps - 1)
    }

    func testTheLoopEndsOnTheSkyItStartsWith() {
        let sky = InkDemoSky.shared
        let last = InkDemoScript.length - 1 / InkDemoScript.pictureRate
        XCTAssertEqual(sky.cells(at: last, reduceMotion: false), sky.cells(at: 0, reduceMotion: false))
        XCTAssertEqual(sky.cells(at: last, reduceMotion: true), sky.cells(at: 0, reduceMotion: true))
    }

    func testEachChangeLeavesTheSkyDifferentFromBeforeIt() {
        let sky = InkDemoSky.shared
        for (comment, start) in zip(InkDemoScript.comments, InkDemoScript.starts) {
            let t = comment.times
            let before = sky.cells(at: start + t.change, reduceMotion: true)
            let after = sky.cells(at: start + t.change + t.changing, reduceMotion: true)
            XCTAssertNotEqual(before, after, comment.words)
        }
    }

    func testMiraShinesInItsAreaBeforeItBrightens() {
        let sky = InkDemoSky.shared
        let comment = InkDemoScript.comments[1]
        let cells = sky.cells(at: InkDemoScript.starts[1] + comment.times.click, reduceMotion: false)
        let a = sky.cellIndex(DeskPoint(comment.place.start.x, comment.place.start.y))
        let b = sky.cellIndex(DeskPoint(comment.place.end.x, comment.place.end.y))
        let column = (a.0 + b.0) / 2, row = (a.1 + b.1) / 2
        let lit = (row - 3...row + 3).flatMap { j in (column - 3...column + 3).map { cells[j * sky.width + $0] } }
        XCTAssertGreaterThanOrEqual(lit.filter { $0 != 0 }.count, 5)
    }

    private func assertNear(_ a: CGPoint, _ b: CGPoint, file: StaticString = #filePath, line: UInt = #line) {
        XCTAssertLessThan(hypot(a.x - b.x, a.y - b.y), 1, "\(a) is not \(b)", file: file, line: line)
    }
}
