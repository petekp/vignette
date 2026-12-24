import AppKit
import XCTest

@MainActor
final class PinPopoverPlaceTests: XCTestCase {
    private typealias Place = PinPopoverPlace
    private let metrics = Place.Metrics(width: 340, arrow: 11, arrowHalf: 16, corner: 18, gap: 9, fieldOnly: 58, roomy: 190)
    private let screen = CGRect(x: 0, y: 0, width: 1512, height: 875)

    private func around(_ pin: CGPoint, area: CGRect? = nil, blocks: [CGRect] = [], otherPins: [CGRect] = []) -> Place.Surroundings {
        Place.Surroundings(screen: screen, frame: CGRect(x: 100, y: 60, width: 1200, height: 700),
                           teardrop: CGRect(x: pin.x, y: pin.y - 34, width: 34, height: 34), orientation: .upRight, pin: pin, area: area, blocks: blocks, otherPins: otherPins)
    }

    private func body(_ place: Place) -> CGRect { place.body(metrics) }

    func testTheArrowPointsAtTheTeardropAndTheCommentStaysOnTheScreenClearOfTheStackAndTheBar() throws {
        let stack = CGRect(x: 1290, y: 0, width: 222, height: 875), bar = CGRect(x: 400, y: 770, width: 620, height: 44)
        for x in stride(from: 130, through: 1240, by: 37) as StrideThrough<CGFloat> {
            for y in stride(from: 100, through: 750, by: 41) as StrideThrough<CGFloat> {
                for height in [58, 130, 300] as [CGFloat] {
                    let around = around(CGPoint(x: x, y: y), blocks: [stack, bar]), named = "\(x) \(y) \(height)"
                    let place = try XCTUnwrap(PinPopoverRule(metrics, around: around).open(.init(height: height, grown: height + 80)), named)
                    let body = body(place)
                    XCTAssertTrue(around.teardrop.insetBy(dx: -0.01, dy: -0.01).contains(place.tip), named)
                    XCTAssertTrue(screen.contains(body), named)
                    XCTAssertFalse(body.intersects(stack), named)
                    XCTAssertFalse(body.intersects(bar), named)
                }
            }
        }
    }

    func testALongThreadGetsShorterRatherThanCoverItsArea() throws {
        let area = CGRect(x: 200, y: 330, width: 1000, height: 420)
        let around = around(CGPoint(x: 700, y: 330), area: area)
        let place = try XCTUnwrap(PinPopoverRule(metrics, around: around).open(.init(height: 700, grown: 780)))
        XCTAssertFalse(body(place).intersects(area))
        XCTAssertLessThan(place.height, 700)
        XCTAssertGreaterThanOrEqual(place.height, metrics.roomy)
    }

    func testTheCommentKeepsClearOfEachLoneThumbnailAndOfTheMessageBoxAsItGrows() throws {
        let thumbnails = [180, 400, 620].map { CGRect(x: 1290, y: $0, width: 206, height: 130) as CGRect }, bar = CGRect(x: 400, y: 770, width: 620, height: 44)
        for y in stride(from: 100, through: 625, by: 25) as StrideThrough<CGFloat> {
            let pin = CGPoint(x: 930, y: y), wanted = Place.Wanted(height: 150, grown: 230)
            let place = try XCTUnwrap(PinPopoverRule(metrics, around: around(pin, blocks: thumbnails + [bar])).open(wanted))
            for block in thumbnails + [bar] { XCTAssertFalse(body(place).intersects(block), "\(y)") }
            let box = CGRect(x: 400, y: 640, width: 620, height: 174), beside = around(pin, blocks: thumbnails + [box])
            let moved = try XCTUnwrap(PinPopoverRule(metrics, around: beside).follow(wanted, from: place))
            for block in thumbnails + [box] { XCTAssertFalse(body(moved).intersects(block), "\(y) with the box") }
            XCTAssertTrue(beside.teardrop.insetBy(dx: -0.01, dy: -0.01).contains(moved.tip), "\(y)")
        }
    }

    func testTheCommentOpensAwayFromACapsuleOfGatheredPins() throws {
        let pin = CGPoint(x: 700, y: 400), capsule = CGRect(x: 800, y: 370, width: 90, height: 34)
        let wanted = Place.Wanted(height: 150, grown: 230)
        XCTAssertEqual(PinPopoverRule(metrics, around: around(pin)).open(wanted)?.side, .right)
        let place = try XCTUnwrap(PinPopoverRule(metrics, around: around(pin, otherPins: [capsule])).open(wanted))
        XCTAssertFalse(body(place).intersects(capsule))
    }

    func testAnOpenCommentStaysOnItsSideAsItGrowsAndGoesWithItsPinOutOfView() throws {
        let opened = around(CGPoint(x: 600, y: 700))
        let place = try XCTUnwrap(PinPopoverRule(metrics, around: opened).open(.init(height: 58, grown: 138)))
        let grown = try XCTUnwrap(PinPopoverRule(metrics, around: opened).follow(.init(height: 500, grown: 500), from: place))
        XCTAssertEqual(grown.side, place.side)
        XCTAssertEqual(grown.tip, place.tip)
        XCTAssertTrue(screen.contains(body(grown)))
        XCTAssertNil(PinPopoverRule(metrics, around: around(CGPoint(x: 90, y: 400))).follow(.init(height: 58, grown: 138), from: place))
        XCTAssertNil(PinPopoverRule(metrics, around: around(CGPoint(x: 90, y: 400))).open(.init(height: 58, grown: 138)))
    }

    func testTheOutlineEndsAtTheArrowsTipOnEverySideAndNearACorner() {
        for side in Place.Side.allCases {
            let body = CGSize(width: 340, height: 160), length = side.isBeside ? body.height : body.width
            for along in [18, 24, length / 2, length - 18] as [CGFloat] {
                let outline = PinPopoverOutline(side: side, body: body, along: along, arrow: 11, corner: 18), named = "\(side) \(along)"
                let box = outline.path.boundingBoxOfPath, size = outline.panelSize
                XCTAssertEqual(box.minX, 0, accuracy: 0.01, named)
                XCTAssertEqual(box.minY, 0, accuracy: 0.01, named)
                XCTAssertEqual(box.maxX, size.width, accuracy: 0.01, named)
                XCTAssertEqual(box.maxY, size.height, accuracy: 0.01, named)
                let tip = CGPoint(x: 700, y: 500), frame = outline.frame(tip: tip)
                let inPanel = CGPoint(x: tip.x - frame.minX, y: frame.maxY - tip.y)
                let inward: CGVector = switch side {
                case .right: CGVector(dx: 1, dy: 0)
                case .left: CGVector(dx: -1, dy: 0)
                case .under: CGVector(dx: 0, dy: 1)
                case .over: CGVector(dx: 0, dy: -1)
                }
                XCTAssertTrue(outline.path.contains(CGPoint(x: inPanel.x + inward.dx, y: inPanel.y + inward.dy)), named)
                XCTAssertFalse(outline.path.contains(CGPoint(x: inPanel.x - inward.dx, y: inPanel.y - inward.dy)), named)
            }
        }
    }
}
