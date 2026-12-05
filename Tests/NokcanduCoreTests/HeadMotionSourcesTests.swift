import XCTest
@testable import NokcanduCore

final class HeadMotionSourcesTests: XCTestCase {
    func testOpenTrackPacketsReadInRadiansAndRoundTrip() throws {
        let pose = OpenTrackPacket.Pose(x: 1.5, y: -2, z: 3, yaw: 30 * .pi / 180, pitch: -10 * .pi / 180, roll: 5 * .pi / 180)
        var data = OpenTrackPacket.encode(pose)
        XCTAssertEqual(data.count, 48)
        let back = try XCTUnwrap(OpenTrackPacket.parse(data))
        XCTAssertEqual(back.yaw, pose.yaw, accuracy: 1e-12)
        XCTAssertEqual(back.pitch, pose.pitch, accuracy: 1e-12)
        XCTAssertEqual(back.x, 1.5)
        // A trailing frame number (as some senders add) is fine; short or nonsense packets aren't.
        data.append(contentsOf: [1, 0, 0, 0])
        XCTAssertNotNil(OpenTrackPacket.parse(data))
        XCTAssertNil(OpenTrackPacket.parse(Data(count: 40)))
        var nan = OpenTrackPacket.encode(pose)
        withUnsafeBytes(of: Double.nan.bitPattern.littleEndian) { nan.replaceSubrange(24..<32, with: $0) }
        XCTAssertNil(OpenTrackPacket.parse(nan))
        // A slice that doesn't start at index 0 reads the same.
        let padded = Data([9, 9]) + OpenTrackPacket.encode(pose)
        XCTAssertEqual(OpenTrackPacket.parse(padded[2...]), back)
    }

    func testOneEuroIsSteadyWhenStillAndFollowsFastMoves() {
        var f = OneEuroFilter(minCutoff: 1, beta: 8)
        var t = 0.0, still: [Double] = []
        for i in 0..<100 { t += 0.01; still.append(f.filter(i % 2 == 0 ? 0.002 : -0.002, at: t)) }
        XCTAssertLessThan(still.suffix(50).map(abs).max() ?? 1, 0.002 * 0.2)   // jitter mostly gone
        var g = OneEuroFilter(minCutoff: 1, beta: 8)
        var out = 0.0
        for i in 0..<20 { out = g.filter(Double(i) * 0.05, at: Double(i) * 0.01) }      // 5 rad/s turn
        XCTAssertGreaterThan(out, 0.95 * 0.85)        // close behind, not lagging far
    }

    func testThePoseFilterDoesNotSwingTheLongWayRoundAt180Degrees() {
        var f = PadHeadPoseFilter(response: 0.5)
        _ = f.filter(yaw: 3.13, pitch: 0, at: 0, response: 0.5)
        let (yaw, _) = f.filter(yaw: -3.13, pitch: 0, at: 0.01, response: 0.5)
        XCTAssertGreaterThan(abs(yaw), 3.0)           // near ±π, not near 0
    }

    func testCurvesAreLinearAtOneAndFinerForSmallMotions() {
        XCTAssertEqual(PadHeadCurve.stick(0.3, curve: 1), 0.3)
        XCTAssertEqual(PadHeadCurve.stick(-0.5, curve: 2), -0.25, accuracy: 1e-12)
        XCTAssertEqual(PadHeadCurve.stick(1, curve: 3), 1)
        XCTAssertEqual(PadHeadCurve.mouseGain(speed: 0.2, curve: 1), 1)
        XCTAssertLessThan(PadHeadCurve.mouseGain(speed: 0.2, curve: 2), 1)
        XCTAssertGreaterThan(PadHeadCurve.mouseGain(speed: 3, curve: 2), 1)
        XCTAssertEqual(PadHeadCurve.mouseGain(speed: 100, curve: 3), 4)
        // The mouse transform with a curve moves less for a slow turn than without.
        var linear = PadHeadMotion(), curved = PadHeadMotion()
        var a = 0, b = 0
        for i in 0..<50 {
            let yaw = Double(i) * 0.002, t = Double(i) * 0.01        // 0.2 rad/s
            a += linear.sample(yaw: yaw, pitch: 0, sensitivity: 1200, deadZone: 0, smoothing: 1, curve: 1, now: t).0
            b += curved.sample(yaw: yaw, pitch: 0, sensitivity: 1200, deadZone: 0, smoothing: 1, curve: 2, now: t).0
        }
        XCTAssertLessThan(abs(b), abs(a))
    }

    func testNewSettingsDefaultForOlderProfilesAndAreBounded() throws {
        let old = try JSONDecoder().decode(PadHeadMotionSettings.self, from: Data(#"{"enabled":true,"sensitivity":900}"#.utf8))
        XCTAssertEqual(old.source, .headphones)
        XCTAssertEqual(old.udpPort, 4242)
        XCTAssertEqual(old.curve, 1)
        XCTAssertFalse(old.adaptive)
        var s = PadHeadMotionSettings()
        s.source = .openTrack; s.udpPort = 80; s.curve = 9; s.adaptive = true
        let n = s.normalized
        XCTAssertEqual(n.udpPort, 4242)
        XCTAssertEqual(n.curve, 3)
        XCTAssertTrue(n.adaptive)
        XCTAssertEqual(n.source, .openTrack)
        let back = try JSONDecoder().decode(PadHeadMotionSettings.self, from: JSONEncoder().encode(n))
        XCTAssertEqual(back, n)
    }

    func testPreciseHeadMotionIsAMappableOutput() {
        XCTAssertEqual(PadProfiles.Output(token: "headprecise"), .headPrecision)
        XCTAssertEqual(PadProfiles.Output.headPrecision.token, "headprecise")
    }
}
