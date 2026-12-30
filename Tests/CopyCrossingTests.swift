import XCTest

final class CopyCrossingTests: XCTestCase {
    func testTwoCopiesLookLikeOneAllTheWayEvenWhenEitherIsARefreshLate() {
        for glass in [Float(0.1), 0.5, 0.8, 1] {
            for late in -1...1 {
                for step in 0...(CopyCrossing.steps + 1) {
                    let over = glass * CopyCrossing(step: step).over, under = glass * CopyCrossing(step: step - late).under
                    XCTAssertEqual(1 - (1 - over) * (1 - under), glass, accuracy: 0.13)
                }
            }
        }
    }

    func testOneCopyAloneShowsAtEachEnd() {
        XCTAssertEqual(CopyCrossing(step: 0), CopyCrossing(step: -1))
        XCTAssertEqual(CopyCrossing(step: 0).over, 1, accuracy: 0.0001)
        XCTAssertEqual(CopyCrossing(step: 0).under, 0)
        XCTAssertEqual(CopyCrossing(step: CopyCrossing.steps).over, 0)
        XCTAssertEqual(CopyCrossing(step: CopyCrossing.steps).under, 1, accuracy: 0.0001)
    }
}
