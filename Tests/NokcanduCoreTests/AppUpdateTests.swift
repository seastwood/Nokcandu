import XCTest
@testable import NokcanduCore

final class AppUpdateTests: XCTestCase {
    func testVersionOrdering() {
        XCTAssertTrue(AppUpdate.isNewer("0.10.0", than: "0.9.3"))
        XCTAssertTrue(AppUpdate.isNewer("1.0.0", than: "1.0.0-beta.2"))
        XCTAssertFalse(AppUpdate.isNewer("1.0.0-beta", than: "1.0.0"))
        XCTAssertFalse(AppUpdate.isNewer("0.9.0", than: "0.9.0"))
        XCTAssertTrue(AppUpdate.isNewer("0.9.1", than: "0.9"))
    }
}
