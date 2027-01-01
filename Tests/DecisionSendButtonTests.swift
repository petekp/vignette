import SwiftUI
import XCTest

@MainActor
private struct DrawnButton {
    private(set) var fill: ClosedRange<CGFloat> = 0...0
    private(set) var letters: [ClosedRange<CGFloat>] = []

    init(_ button: SendButtonView, frame: Int) {
        guard let root = button.layer else { return }
        walk(root, at: 0, within: -.infinity ... .infinity, frame, fillLayer: button.subviews.first { $0 is RailFace }?.layer)
    }

    private mutating func walk(_ layer: CALayer, at x: CGFloat, within clip: ClosedRange<CGFloat>, _ frame: Int, fillLayer: CALayer?) {
        for child in Self.children(of: layer) {
            let place = Self.span(child, frame), left = x + place.lowerBound, right = x + place.upperBound
            var shows = clip
            if let mask = child.mask as? CAGradientLayer { shows = Self.common(shows, Self.opaque(mask, frame, at: left)) }
            if child.masksToBounds { shows = Self.common(shows, left...right) }
            if child === fillLayer { fill = left...right }
            let isSpinner = (child.delegate as? RailBox)?.subviews.first is NSHostingView<SendSpinner>
            if child.contents != nil || isSpinner {
                let from = max(left, shows.lowerBound), to = min(right, shows.upperBound)
                if Self.value(child, "opacity", Double(child.opacity), frame) > 0.004, from < to { letters.append(from...to) }
            } else {
                walk(child, at: left, within: shows, frame, fillLayer: fillLayer)
            }
        }
    }

    private static func children(of layer: CALayer) -> [CALayer] {
        let views = (layer.delegate as? NSView)?.subviews.compactMap(\.layer) ?? []
        return views + (layer.sublayers ?? []).filter { !($0.delegate is NSView) }
    }

    private static func common(_ a: ClosedRange<CGFloat>, _ b: ClosedRange<CGFloat>) -> ClosedRange<CGFloat> {
        let from = max(a.lowerBound, b.lowerBound)
        return from...max(from, min(a.upperBound, b.upperBound))
    }

    private static func value(_ layer: CALayer, _ property: String, _ rest: Double, _ frame: Int) -> CGFloat {
        guard let way = layer.animation(forKey: "rail \(property)") as? CAKeyframeAnimation, let offsets = way.values as? [CGFloat] else { return rest }
        return rest + (offsets.indices.contains(frame) ? offsets[frame] : 0)
    }

    private static func span(_ layer: CALayer, _ frame: Int) -> ClosedRange<CGFloat> {
        let width = value(layer, "bounds.size.width", layer.bounds.width, frame)
        let left = value(layer, "position.x", layer.position.x, frame) - layer.anchorPoint.x * width
        return left...(left + width)
    }

    private static func opaque(_ mask: CAGradientLayer, _ frame: Int, at x: CGFloat) -> ClosedRange<CGFloat> {
        let place = span(mask, frame), clear = CGFloat(mask.locations?[1].doubleValue ?? 0) * (place.upperBound - place.lowerBound)
        return mask.startPoint.x == 0 ? (x + place.lowerBound + clear)...(x + place.upperBound) : (x + place.lowerBound)...(x + place.upperBound - clear)
    }
}

final class DecisionSendButtonTests: XCTestCase {
    func testTheFirstWordsStayInPlaceAndATitleTurnedBackGoesOnFromWhereItIs() {
        let faces: [SendTitleMotion.Face] = [.title("Send"), .title("Send Start now"), .title("Change to Folded corner"), .title("Not sent"), .sending]
        for (first, second) in faces.flatMap({ first in faces.filter { $0 != first }.map { (first, $0) } }) {
            for passed in [0.004, 0.03, 0.075, 0.15, 0.6] {
                var title = SendTitleMotion(first)
                title.show(second)
                let before = SendTitleRun(title, from: 0, motion: 1, fades: 1)
                var turned = before.title(at: passed)
                turned.show(first)
                let after = SendTitleRun(turned, from: passed, motion: 1, fades: 1)
                let step = SendTitleRun.step
                XCTAssertEqual(after.title(at: passed).width, before.title(at: passed).width, accuracy: 0.001)
                let speed = before.title(at: passed + step / 10).width - before.title(at: passed).width
                XCTAssertEqual(after.title(at: passed + step / 10).width - after.title(at: passed).width, speed, accuracy: 0.15, "\(first) to \(second) at \(passed)")
                XCTAssertEqual(after.rest.items.map(\.text), SendTitleMotion(first).items.map(\.text))
                XCTAssertEqual(after.title(at: passed + 5).width, SendTitleMotion(first).width)
                for title in before.steps + after.steps {
                    for item in title.items where item.role == .lead { XCTAssertEqual(title.x(of: item), SendTitleMotion.padding) }
                }
            }
        }
    }

    @MainActor
    func testNoLetterLeavesTheButtonHoweverFastTheTitleChanges() {
        let faces: [SendTitleMotion.Face] = [.title("Send"), .title("Send Start now"), .title("Send again"), .title("Change to Folded corner"), .title("Change to Dot"),
                                             .title("Not sent"), .sending, .title("Delete all 14"), .title("Send 3 choices")]
        var seen = 0
        for framesPerTitle in [1, 4, 9, 17, 60] {
            for (first, second) in faces.flatMap({ first in faces.filter { $0 != first }.map { (first, $0) } }) {
                let button = SendButtonView(first, .ready)
                var now: CFTimeInterval = 100
                for face in [second, first, second] {
                    button.show(face, .ready, isEnabled: true, at: now)
                    button.frame.size = button.restSize
                    button.layoutSubtreeIfNeeded()
                    for frame in 0..<framesPerTitle {
                        let drawn = DrawnButton(button, frame: frame)
                        for letters in drawn.letters {
                            seen += 1
                            XCTAssertGreaterThanOrEqual(letters.lowerBound, drawn.fill.lowerBound, "\(first) to \(second), frame \(frame) of \(framesPerTitle)")
                            XCTAssertLessThanOrEqual(letters.upperBound, drawn.fill.upperBound, "\(first) to \(second), frame \(frame) of \(framesPerTitle)")
                        }
                    }
                    now += Double(framesPerTitle) * SendTitleRun.step
                }
            }
        }
        XCTAssertGreaterThan(seen, 10_000)
    }

    func testANewTitleWaitsForTheWordsItWouldStandOn() {
        var title = SendTitleMotion(.title("Send"))
        title.show(.title("Change to Pill"))
        var together = 0
        for _ in 0..<60 {
            title.step(1.0 / 120, motion: 1, fades: 1)
            let words = title.items.filter { $0.opacity > 0.1 }.map(\.text)
            if words.contains("Send"), words.count > 1 { together += 1 }
        }
        XCTAssertEqual(together, 0)
        XCTAssertEqual(title.items.map(\.text), ["Change to", " Pill"])
    }

    func testAPickTakenBackAtOnceNeverDropsItsWords() {
        var title = SendTitleMotion(.title("Change to Pill"))
        title.show(.title("Change to Dot"))
        title.step(1.0 / 120, motion: 1, fades: 1)
        title.show(.title("Change to Pill"))
        var least: CGFloat = 1
        for _ in 0..<60 {
            title.step(1.0 / 120, motion: 1, fades: 1)
            least = min(least, title.items.filter { $0.text != " Dot" }.map(\.opacity).min() ?? 0)
        }
        XCTAssertGreaterThan(least, 0.5)
    }

    func testWithReduceMotionTheWidthIsThereAtOnceAndTheWordsFade() throws {
        var title = SendTitleMotion(.title("Send"))
        title.show(.title("Send Start now"))
        title.step(1.0 / 120, motion: 0, fades: 1)
        XCTAssertEqual(title.width, SendTitleMotion(.title("Send Start now")).width)
        XCTAssertLessThan(try XCTUnwrap(title.items.last).opacity, 0.5)
        for _ in 0..<120 { title.step(1.0 / 120, motion: 0, fades: 1) }
        XCTAssertTrue(title.isAtRest)
    }

    func testWithReduceMotionTheButtonIsNeverEmptyAndNeverHoldsTwoTitles() {
        var title = SendTitleMotion(.title("Change to Dot"))
        let before = title.width
        title.show(.title("Send"))
        for _ in 0..<120 {
            title.step(1.0 / 120, motion: 0, fades: 1)
            let shown = title.items.filter { $0.opacity > 0 }
            let words = shown.map(\.text).joined()
            XCTAssertTrue(["Change to Dot", "Send"].contains(words), words)
            XCTAssertEqual(title.width, words == "Send" ? SendTitleMotion(.title("Send")).width : before)
            XCTAssertGreaterThan(shown.map(\.opacity).min() ?? 0, 0.2)
        }
        XCTAssertTrue(title.isAtRest)
    }
}
