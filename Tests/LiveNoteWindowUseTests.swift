import XCTest

final class LiveNoteWindowUseTests: XCTestCase {
    private let commented: CGWindowID = 1, other: CGWindowID = 2, menuBarPanel: CGWindowID = 50, launcher: CGWindowID = 60

    func testOnlyInputInANotesOwnWindowSinceTheNoteWentCounts() {
        typealias Looks = [(window: CGWindowID?, panels: Set<CGWindowID>, presses: UInt32)]
        func typing(_ looks: Looks, every seconds: TimeInterval = 0.5) -> LiveNoteWindowUse.Kind? {
            var use = LiveNoteWindowUse()
            use.follow(["note": commented])
            for (index, look) in looks.enumerated() {
                use.look(at: look.window.map { .init(window: $0, panels: look.panels) }, presses: look.presses, now: Double(index) * seconds)
            }
            return use.kinds["note"]
        }
        func stay(_ window: CGWindowID?, _ presses: [UInt32], panels: Set<CGWindowID> = [50]) -> Looks {
            presses.map { (window, panels, $0) }
        }

        XCTAssertEqual(typing(stay(commented, [5, 5, 5, 5, 6, 7, 7, 7])), .typing)
        XCTAssertNil(typing(stay(commented, [5, 5, 5, 5, 5, 5, 5, 5])), "in front with no key pressed")
        XCTAssertNil(typing(stay(commented, [5, 6, 6, 6, 6, 6, 6, 6])), "the Return that sent the note, counted late")
        XCTAssertNil(typing(stay(other, [5, 6, 7, 8, 9]) + stay(commented, [9, 10, 10, 10, 10, 10])), "typed in the window before")
        XCTAssertNil(typing(stay(commented, [5, 5, 5, 5, 6]) + stay(other, [6, 7, 8, 9, 10])), "left with the keyboard")
        XCTAssertNil(typing(stay(commented, [5, 5, 5, 5]) + stay(nil, [6, 7, 8, 9, 10, 11])), "typed in Vignette")
        XCTAssertNil(typing(stay(commented, [5, 5, 5, 5]) + stay(commented, [6, 7, 8, 9, 10, 11], panels: [menuBarPanel, launcher])),
                     "typed in a launcher over the window")
        XCTAssertNil(typing(stay(commented, [5, 6, 7, 8, 9]), every: 2), "looks too far apart to know")

        var use = LiveNoteWindowUse()
        use.follow(["first": commented, "elsewhere": other])
        use.used(commented, by: .scroll)
        use.follow(["first": commented, "elsewhere": other, "second": commented])
        XCTAssertEqual(use.kinds, ["first": .scroll], "a note sent after the scroll is not counted")
        use.used(commented, by: .press)
        XCTAssertEqual(use.kinds, ["first": .scroll, "second": .press])
        XCTAssertTrue(use.isListening, "the note on the other window still waits")
        use.follow(["first": commented, "second": commented])
        XCTAssertFalse(use.isListening)
        use.follow([:])
        XCTAssertEqual(use.kinds, [:])
    }
}
