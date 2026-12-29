import XCTest

@MainActor
final class AccessibilityGuideTests: XCTestCase {
    func testAPermissionForSomeAppsIsTakenOffBeforeItIsGivenAgain() {
        XCTAssertEqual(AccessibilityGuideStep(grant: .someApps, sheet: .listsApps), .leaveList)
        XCTAssertEqual(AccessibilityGuideStep(grant: .none, sheet: .listsApps), .leaveList)
        XCTAssertEqual(AccessibilityGuideStep(grant: .someApps, sheet: .none), .remove)
        XCTAssertEqual(AccessibilityGuideStep(grant: .none, sheet: .none), .add)
    }

    func testTheWholePermissionEndsTheStepsWhateverSheetIsStillOpen() {
        XCTAssertEqual(AccessibilityGuideStep(grant: .whole, sheet: .warns), .done)
    }

    func testSystemSettingsSheetsAreToldApartBySize() {
        func sheet(_ sizes: [CGSize]) -> AccessibilityGuideStep.Sheet? {
            let frames = [CGRect(x: 142, y: 57, width: 740, height: 625)] + sizes.map { CGRect(origin: CGPoint(x: 242, y: 100), size: $0) }
            let infos: [[String: Any]] = frames.enumerated().map { place, frame in
                [kCGWindowOwnerPID as String: pid_t(7), kCGWindowLayer as String: 0, kCGWindowNumber as String: CGWindowID(place + 1),
                 kCGWindowBounds as String: frame.dictionaryRepresentation]
            }
            return SystemSettingsWindows(of: 7, in: infos)?.sheet
        }
        let question = CGSize(width: 540, height: 338), warnings = CGSize(width: 540, height: 590)
        let list = CGSize(width: 460, height: 343), password = CGSize(width: 260, height: 337)
        XCTAssertEqual(sheet([]), AccessibilityGuideStep.Sheet.none)
        XCTAssertEqual(sheet([question]), .asks)
        XCTAssertEqual(sheet([warnings]), .warns)
        XCTAssertEqual(sheet([password, warnings]), .warns)
        XCTAssertEqual(sheet([password, list]), .listsApps)
        XCTAssertEqual(sheet([password]), AccessibilityGuideStep.Sheet.none)
    }

    func testTheCardStandsOnTheSideOfSystemSettingsWithRoom() {
        let screen = CGRect(x: 0, y: 0, width: 1512, height: 900), size = CGSize(width: 300, height: 260)
        let window = CGRect(x: 100, y: 100, width: 720, height: 700)
        XCTAssertGreaterThanOrEqual(AccessibilityGuide.frame(of: size, beside: window, on: screen).minX, window.maxX)
        let atTheRight = window.offsetBy(dx: 692, dy: 0)
        XCTAssertLessThanOrEqual(AccessibilityGuide.frame(of: size, beside: atTheRight, on: screen).maxX, atTheRight.minX)
        let wide = CGRect(x: 40, y: 100, width: 1400, height: 700)
        XCTAssertTrue(screen.contains(AccessibilityGuide.frame(of: size, beside: wide, on: screen)))
    }
}
