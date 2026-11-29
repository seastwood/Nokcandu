import XCTest
@testable import NokcanduCore

final class PadEventSourceHardwareTests: XCTestCase {
    func testOnlyRealMovementFromTheHIDSystemCountsAsTheRealMouse() {
        XCTAssertTrue(PadEventSource.isHardwareMovement(userData: 0, sourcePID: 0, dx: 3, dy: 0, processID: 500))
        XCTAssertFalse(PadEventSource.isHardwareMovement(userData: 0, sourcePID: 0, dx: 0, dy: 0, processID: 500), "a warp doesn't move")
        XCTAssertFalse(PadEventSource.isHardwareMovement(userData: 0, sourcePID: 812, dx: 3, dy: 1, processID: 500), "another app posted it")
        XCTAssertFalse(PadEventSource.isHardwareMovement(userData: PadEventSource.marker, sourcePID: 0, dx: 3, dy: 1, processID: 500), "ours")
        XCTAssertFalse(PadEventSource.isHardwareMovement(userData: 0, sourcePID: 500, dx: 3, dy: 1, processID: 500), "ours by process")
    }
}
