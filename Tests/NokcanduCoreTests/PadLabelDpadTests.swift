import XCTest
@testable import NokcanduCore

final class PadLabelDpadTests: XCTestCase {
    func testDpadOutputsAreTriangles() {
        XCTAssertEqual(PadLabel.output(.pad(.up)), "▲")
        XCTAssertEqual(PadLabel.output(.pad(.down)), "▼")
        XCTAssertEqual(PadLabel.output(.pad(.left)), "◀")
        XCTAssertEqual(PadLabel.output(.pad(.right)), "▶")
        XCTAssertEqual(PadLabel.output(.key(126)), "↑", "arrow keys stay arrows")
    }
}
