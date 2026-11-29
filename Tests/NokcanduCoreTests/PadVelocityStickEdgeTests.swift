import XCTest
@testable import NokcanduCore

final class PadVelocityStickEdgeTests: XCTestCase {
    private func settings(_ hold: Bool) -> PadSteamTrackpadSettings {
        var s = PadSteamTrackpadSettings(); s.mode = .velocityStick; s.edge = 0.2; s.rotation = 0; s.velocityEdgeHold = hold ? true : nil
        return s
    }
    func testOnTheEdgeTheStickIsHeldAllTheWayTowardsTheFinger() {
        let s = settings(true)
        var v = PadVelocityStick()
        v.touch(down: true, x: 0.95, y: 0, at: 1.0, settings: s)
        v.touch(down: true, x: 0.95, y: 0, at: 1.01, settings: s)   // resting on the right edge: no speed
        let out = v.vector(s)
        XCTAssertEqual(out.x, 1, accuracy: 0.001); XCTAssertEqual(out.y, 0, accuracy: 0.001)
        // Back inside, slowly: the stick follows the finger's speed again (well short of full).
        var t = 1.01
        for x in stride(from: 0.9, through: 0.5, by: -0.05) { t += 0.1; v.touch(down: true, x: x, y: 0, at: t, settings: s) }
        XCTAssertLessThan(abs(v.vector(s).x), 0.5)
        v.touch(down: false, x: 0, y: 0, at: t + 0.01, settings: s)
        XCTAssertEqual(v.vector(s).x, 0, "lifting lets go")
    }
    func testOffItDoesNothingAtTheEdge() {
        let s = settings(false)
        var v = PadVelocityStick()
        v.touch(down: true, x: 0, y: 0.95, at: 1.0, settings: s)
        v.touch(down: true, x: 0, y: 0.95, at: 1.01, settings: s)
        XCTAssertEqual(v.vector(s).y, 0, accuracy: 0.001)
    }

    func testTiltAtTheEdgeSetsHowFar() {
        var s = settings(true); s.velocityEdgeTilt = 0.6
        var v = PadVelocityStick()
        v.touch(down: true, x: 0, y: -0.95, at: 1.0, settings: s)
        v.touch(down: true, x: 0, y: -0.95, at: 1.01, settings: s)
        XCTAssertEqual(v.vector(s).y, -0.6, accuracy: 0.001)
    }
}
