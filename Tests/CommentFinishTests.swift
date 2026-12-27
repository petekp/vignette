import XCTest

final class CommentFinishTests: XCTestCase {
    private let start = CommentFinish.Start(light: CommentPinLook.Light(start: 0.3, length: 0.4, brightness: 0.8), bloom: 0.35)

    func testEveryFinishBeginsAsTheThinkingPinLooked() {
        for finish in CommentFinish.allCases {
            for still in [false, true] {
                let look = finish.look(at: 0, from: start, still: still)
                XCTAssertEqual(look.light, start.light, "\(finish) still=\(still)")
                XCTAssertEqual([look.size, look.opacity], [1, 1], "\(finish) still=\(still)")
            }
        }
    }

    func testNothingOfAFinishedCommentIsLeft() {
        for finish in CommentFinish.allCases {
            for still in [false, true] where still || finish != .greenCheck {
                let look = finish.look(at: finish.length(bloom: start.bloom, still: still), from: start, still: still)
                XCTAssertTrue(look.opacity == 0 || look.size == 0, "\(finish) still=\(still): \(look)")
                let last = finish.look(at: finish.length(bloom: start.bloom, still: still) - 1.0 / 120, from: start, still: still)
                XCTAssertLessThan(last.opacity, 0.13, "\(finish) still=\(still): \(last)")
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
        ["size": look.size, "opacity": look.opacity, "light": look.light?.brightness ?? 0, "length": look.light?.length ?? 0]
    }
}
