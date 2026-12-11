import XCTest
import NokcanduPadEngine
@testable import NokcanduCore

/// One-stick driving, stick flicks and the trigger's mid pull (December 2026).
final class PadDrivingFlickMidTests: XCTestCase {
    private func axis(_ r: PadRecorder, _ a: Int32, _ v: Double, _ t: Double) { pe_axis(r.engine, a, Int32(v * 32767), t) }

    func testOneStickDrivingSteersThrottlesAndBrakes() {
        let r = PadRecorder("stick 0 mode=drive to=0 dz=0.1 outer=0.95\nstick 1 mode=pad to=1")
        let LX = Int32(PE_AXIS_LX), LY = Int32(PE_AXIS_LY), LT = Int(PE_AXIS_LT), RT = Int(PE_AXIS_RT)
        axis(r, LY, -1, 1)                               // SDL y down: pushed up
        XCTAssertEqual(r.axes[RT], 32767); XCTAssertEqual(r.axes[LT], 0); XCTAssertEqual(r.axes[Int(LY)], 0)
        axis(r, LY, 0.5, 1)                              // pulled about half down
        XCTAssertEqual(r.axes[RT], 0); XCTAssertGreaterThan(r.axes[LT], 12000); XCTAssertLessThan(r.axes[LT], 18000)
        axis(r, LX, 1, 1)
        XCTAssertEqual(r.axes[Int(LX)], 32767)
        axis(r, LY, 0.05, 1)                             // inside the dead zone
        XCTAssertEqual(r.axes[LT], 0)
        axis(r, Int32(PE_AXIS_RT), 0.6, 1)      // the real trigger still works
        XCTAssertEqual(r.axes[RT], Int(0.6 * 32767))
    }

    func testTriggerMidPullHoldsBetweenSoftAndFull() {
        let r = PadRecorder("stick 0 mode=pad to=0\nstick 1 mode=pad to=1\ntrigger 1 soft=0.3 full=0.95 mid=0.6\nbind 0 rtmid press=key:3")
        let RT = Int32(PE_AXIS_RT)
        axis(r, RT, 0.5, 1); XCTAssertEqual(r.take(), [])
        axis(r, RT, 0.7, 1); XCTAssertEqual(r.take(), ["key 3 down"])
        axis(r, RT, 0.59, 1); XCTAssertEqual(r.take(), [])            // lets go a little below
        axis(r, RT, 0.4, 1); XCTAssertEqual(r.take(), ["key 3 up"])
    }

    func testAQuickFlickTapsItsDirectionAndAHeldPushDoesNot() {
        let r = PadRecorder("stick 0 mode=pad to=0\nstick 1 mode=pad to=1\nbind 0 rsflickright press=key:4\nbind 0 rsflickup press=key:5")
        let RX = Int32(PE_AXIS_RX), RY = Int32(PE_AXIS_RY)
        axis(r, RX, 0, 2); axis(r, RX, 1, 2.05); axis(r, RX, 0, 2.15)
        XCTAssertEqual(r.take(), ["key 4 down"])
        r.tick(2.3)
        XCTAssertEqual(r.take(), ["key 4 up"])
        axis(r, RY, -1, 3); axis(r, RY, 0, 3.6)
        XCTAssertEqual(r.take(), [])
        axis(r, RX, 1, 4)
        XCTAssertEqual(r.axes[Int(RX)], 32767)                         // the stick still moves for the game
    }

    func testProfilesWriteTheNewSettings() throws {
        XCTAssertEqual(PadProfiles.Output(token: "pad:ltmid"), nil)    // not a controller button
        XCTAssertTrue(PadProfiles.Input.rsflickup.isVirtual)
        XCTAssertFalse(PadProfiles.Input.padButtons.contains(.ltmid))
        for i in [PadProfiles.Input.ltmid, .rtmid] + PadProfiles.Input.stickFlicks(0) + PadProfiles.Input.stickFlicks(1) {
            XCTAssertGreaterThanOrEqual(pe_input_named(i.rawValue), 0, i.rawValue)
        }
        var t = PadProfiles.Triggers(); t.mid = 0.6
        let back = try JSONDecoder().decode(PadProfiles.Triggers.self, from: JSONEncoder().encode(t))
        XCTAssertEqual(back.mid, 0.6)
        XCTAssertNil(try JSONDecoder().decode(PadProfiles.Triggers.self, from: Data(#"{"soft":0.3,"full":0.95}"#.utf8)).mid)
    }
}
