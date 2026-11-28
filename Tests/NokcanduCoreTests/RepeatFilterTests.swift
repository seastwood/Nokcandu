import XCTest
@testable import NokcanduCore

final class RepeatFilterTests: XCTestCase {
    func testRepeatsAreCountedThenSummarised() {
        var f = RepeatFilter(window: 60)
        XCTAssertEqual(f.lines(for: "a", at: 0), ["a"])
        XCTAssertEqual(f.lines(for: "a", at: 1), [])
        XCTAssertEqual(f.lines(for: "a", at: 2), [])
        XCTAssertEqual(f.lines(for: "b", at: 3), ["(the line before repeated 2 more times)", "b"])
        XCTAssertEqual(f.lines(for: "b", at: 4), [])
        XCTAssertEqual(f.lines(for: "b", at: 70), ["(the line before repeated 1 more time)", "b"], "written again once a minute")
        XCTAssertEqual(f.lines(for: "c", at: 71), ["c"])
    }
}
