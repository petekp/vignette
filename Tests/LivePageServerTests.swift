import XCTest

final class LivePageServerTests: XCTestCase {
    func testOnlyAPageThisMacServesOnANamedPortHasAPort() {
        XCTAssertEqual(LivePageServer.localPort(of: "http://localhost:3000/a?b=1"), 3000)
        XCTAssertEqual(LivePageServer.localPort(of: "https://127.0.0.1:5173"), 5173)
        XCTAssertEqual(LivePageServer.localPort(of: "http://[::1]:8080/x"), 8080)
        XCTAssertEqual(LivePageServer.localPort(of: "http://LocalHost:4000/"), 4000)
        XCTAssertNil(LivePageServer.localPort(of: "http://localhost/"), "no port named")
        XCTAssertNil(LivePageServer.localPort(of: "https://example.com:3000/"), "another host")
        XCTAssertNil(LivePageServer.localPort(of: "http://192.168.1.4:3000/"), "another address")
        XCTAssertNil(LivePageServer.localPort(of: "file:///Users/p/index.html"))
        XCTAssertNil(LivePageServer.localPort(of: "http://localhost:99999/"))
    }
}
