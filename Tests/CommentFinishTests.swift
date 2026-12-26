import XCTest

final class CommentFinishTests: XCTestCase {
    private let start = CommentFinish.Start(light: CommentPinLook.Light(start: 0.3, length: 0.4, brightness: 0.8), bloom: 0.35)

    func testEveryFinishBeginsAsTheThinkingPinLooked() {
        for finish in CommentFinish.allCases {
            for still in [false, true] {
                let look = finish.look(at: 0, from: start, still: still)
                XCTAssertEqual(look.light, start.light, "\(finish) still=\(still)")
                XCTAssertEqual([look.size, look.outline, look.opacity, look.numberOpacity, look.resolved, look.checkOpacity], [1, 1, 1, 1, 0, 0],
                               "\(finish) still=\(still)")
            }
        }
    }

    func testNothingOfAFinishedCommentIsLeft() {
        for finish in CommentFinish.allCases {
            for still in [false, true] where still || finish != .greenCheck {
                let look = finish.look(at: finish.length(bloom: start.bloom, still: still), from: start, still: still)
                let pinIsGone = look.opacity == 0 || look.size == 0
                let outlineIsGone = look.opacity == 0 || look.outline == 0 || look.pulse?.travel == 1
                let pulseIsGone = look.opacity == 0 || (look.pulse?.brightness ?? 0) == 0
                XCTAssertTrue(pinIsGone && outlineIsGone && pulseIsGone, "\(finish) still=\(still): \(look)")
            }
        }
    }

    func testNoFinishJumpsFromOneFrameToTheNext() {
        for finish in CommentFinish.allCases {
            for still in [false, true] {
                var last = parts(of: finish.look(at: 0, from: start, still: still))
                for frame in 1...Int(finish.length(bloom: start.bloom, still: still) * 120) {
                    let next = parts(of: finish.look(at: Double(frame) / 120, from: start, still: still))
                    for (name, value) in next {
                        XCTAssertLessThan(abs(value - (last[name] ?? value)), 0.13, "\(finish) still=\(still) \(name) at frame \(frame)")
                    }
                    last = next
                }
            }
        }
    }

    private func parts(of look: CommentPinLook) -> [String: CGFloat] {
        ["size": look.size, "outline": look.outline, "opacity": look.opacity, "resolved": look.resolved, "number": look.numberOpacity,
         "check": look.checkOpacity, "drawn": look.checkOpacity * look.checkDrawn, "light": look.light?.brightness ?? 0,
         "length": look.light?.length ?? 0, "pulse": look.pulse?.brightness ?? 0]
    }
}
