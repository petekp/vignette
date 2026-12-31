import AppKit
import XCTest

@MainActor
final class LiveHandOffTests: XCTestCase {
    private let ui = UITweaks()
    private let pin = UUID()

    private func layer() -> LiveMarksLayer { LiveMarksLayer(scale: 2) }

    private func mark(at origin: CGPoint) -> Mark {
        let area = CGRect(origin: origin, size: CGSize(width: 200, height: 120))
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 982)
        return Mark(id: pin, LivePin(number: 1, at: .area(area, tip: .bottomRight), on: screen, markStyle: ui.markStyle), markStyle: ui.markStyle)
    }

    private func show(_ marks: [Mark], on layer: LiveMarksLayer, heldBack: Set<Mark.ID> = []) {
        layer.show(marks, markStyle: ui.markStyle, textStyle: ui.textStyle, drawingOn: [], heldBack: heldBack, pulsing: [])
    }

    private func strength(of layer: LiveMarksLayer) throws -> Float {
        let drawn = try XCTUnwrap(layer.drawn[pin])
        return try drawn.holder.opacity * XCTUnwrap(drawn.pin).root.opacity
    }

    func testAPinHandedToItsWindowStaysOnTheSurfaceUntilTheHandOffEnds() {
        let surface = layer()
        show([mark(at: CGPoint(x: 100, y: 100))], on: surface)
        surface.startHandOff(pin)
        show([], on: surface)
        XCTAssertEqual(surface.handedOffLayer.sublayers?.map(\.opacity), [1])
        XCTAssertTrue(surface.isHandingOff)
        surface.moveHandedOff(pin, by: CGPoint(x: 30, y: -10))
        XCTAssertEqual(surface.handedOffLayer.sublayers?.map(\.position), [CGPoint(x: 30, y: -10)])
        surface.endHandOff(pin)
        XCTAssertEqual(surface.handedOffLayer.sublayers ?? [], [])
        XCTAssertFalse(surface.isHandingOff)
    }

    func testAPinHeldBackCannotBeSeenUntilItIsRevealedThoughItCountsAsShown() throws {
        let window = layer(), marks = [mark(at: CGPoint(x: 100, y: 100))]
        show(marks, on: window, heldBack: [pin])
        XCTAssertLessThan(try strength(of: window), 0.5 / 255)
        XCTAssertTrue(window.isShown(pin))
        window.reveal(pin)
        XCTAssertEqual(try strength(of: window), 1)
        show(marks, on: window)
        XCTAssertEqual(try strength(of: window), 1)
    }

    func testAPinPartWayInStaysThereWhenTheMarksAreShownAgain() throws {
        let window = layer(), marks = [mark(at: CGPoint(x: 100, y: 100))]
        show(marks, on: window, heldBack: [pin])
        for part in [Float(0.5), 1] {
            window.showHeldBack(pin, at: part)
            show(marks, on: window, heldBack: [pin])
            XCTAssertEqual(try strength(of: window), part)
        }
        show(marks, on: window)
        show(marks, on: window, heldBack: [pin])
        XCTAssertLessThan(try strength(of: window), 0.5 / 255)
    }

    private func crossing(after refreshes: Int, at tip: CGPoint = .zero) -> PinCrossing {
        var crossing = PinCrossing(at: tip)
        for _ in 0..<refreshes { crossing.refresh(at: tip, isDrawnOnWindow: true, hasGrown: true) }
        return crossing
    }

    func testAPinCrossesOnceItsWindowDrewItAndItHasGrown() {
        var crossing = PinCrossing(at: .zero)
        for _ in 0..<20 { crossing.refresh(at: .zero, isDrawnOnWindow: false, hasGrown: true) }
        for _ in 0..<20 { crossing.refresh(at: .zero, isDrawnOnWindow: true, hasGrown: false) }
        XCTAssertEqual(crossing.onWindow, 0)
        for _ in 0..<CopyCrossing.steps { crossing.refresh(at: .zero, isDrawnOnWindow: true, hasGrown: true) }
        XCTAssertEqual(crossing.onSurface, 0)
        XCTAssertFalse(crossing.isOver)
        crossing.refresh(at: .zero, isDrawnOnWindow: true, hasGrown: true)
        XCTAssertTrue(crossing.isOver)
    }

    func testAPinWhoseWindowKeepsMovingStaysOnTheSurfaceAlone() {
        var crossing = PinCrossing(at: .zero)
        for x in 1...60 {
            crossing.refresh(at: CGPoint(x: x, y: 0), isDrawnOnWindow: true, hasGrown: true)
            XCTAssertEqual(crossing.onWindow, 0)
            XCTAssertEqual(crossing.onSurface, 1, accuracy: 0.0001)
        }
    }

    func testAPinWhoseWindowMovesAsItsCopiesCrossShowsTheStrongerCopyAlone() {
        for refreshes in 7...17 {
            var crossing = crossing(after: refreshes)
            XCTAssertGreaterThan(crossing.onWindow, 0)
            XCTAssertGreaterThan(crossing.onSurface, 0)
            let windowIsStronger = crossing.onWindow > crossing.onSurface + 0.0001
            crossing.refresh(at: CGPoint(x: 5, y: 0), isDrawnOnWindow: true, hasGrown: true)
            XCTAssertEqual(crossing.onWindow, windowIsStronger ? 1 : 0, accuracy: 0.0001)
            XCTAssertEqual(crossing.onSurface, windowIsStronger ? 0 : 1, accuracy: 0.0001)
        }
    }

    func testAPinWhoseWindowClosesDuringTheHandOffIsDrawnOnceWhereItIsLaidOut() throws {
        let surface = layer()
        show([mark(at: CGPoint(x: 100, y: 100))], on: surface)
        surface.startHandOff(pin)
        surface.moveHandedOff(pin, by: CGPoint(x: 30, y: -10))
        surface.showHandedOff(pin, at: 0.5)
        show([mark(at: CGPoint(x: 130, y: 90))], on: surface)
        surface.cancelHandOff(pin)
        XCTAssertEqual(surface.handedOffLayer.sublayers ?? [], [])
        XCTAssertEqual(surface.sublayers?.count, 1)
        XCTAssertEqual(surface.sublayers?.map(\.position), [.zero])
        XCTAssertEqual(try strength(of: surface), 1)
        XCTAssertFalse(surface.isHandingOff)
    }
}
