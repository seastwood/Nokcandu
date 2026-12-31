import XCTest
@testable import NokcanduCore
@testable import NokcanduStreams

final class StreamVariableRefreshTests: XCTestCase {
    func testRangeOnlyForDisplaysWhoseRefreshVaries() {
        XCTAssertNil(StreamVariableRefresh(minimumInterval: 1.0 / 60, maximumInterval: 1.0 / 60), "fixed 60 Hz")
        XCTAssertNil(StreamVariableRefresh(minimumInterval: 0, maximumInterval: 0))
        let pro = try! XCTUnwrap(StreamVariableRefresh(minimumInterval: 1.0 / 120, maximumInterval: 1.0 / 24))
        XCTAssertEqual(pro.highestHz, 120, accuracy: 0.01); XCTAssertEqual(pro.lowestHz, 24, accuracy: 0.01)
        XCTAssertEqual(pro.title, "24–120 Hz")
    }

    func testOffByDefaultAndForOlderProfilesAndAppliesLive() throws {
        XCTAssertNil(StreamProfile.Video().vrr)
        let old = try JSONDecoder().decode(StreamProfile.Video.self, from: Data(#"{"renderer":"metal","vsync":false}"#.utf8))
        XCTAssertNil(old.vrr); XCTAssertFalse(old.vsync)
        let a = StreamProfile(id: "p", hostID: "h", name: "A"); var b = a
        b.video.vrr = true
        XCTAssertTrue(b.settingChanges(from: a).live.contains("variable refresh (vrr)"))
        let round = try JSONDecoder().decode(StreamProfile.Video.self, from: JSONEncoder().encode(b.video))
        XCTAssertEqual(round.vrr, true)
    }

    func testRendererVariableRefreshAndBackToVSyncOffExactly() throws {
        let (made, why) = StreamMetalRenderer.make(vsync: false)
        guard let r = made else { throw XCTSkip("no Metal: \(why ?? "")") }
        XCTAssertFalse(r.layer.displaySyncEnabled, "V-sync off: frames show at once")
        r.setSync(vsync: false, variableRefresh: true)
        XCTAssertTrue(r.variableRefresh); XCTAssertTrue(r.layer.displaySyncEnabled, "VRR: the display refreshes for each frame")
        r.setSync(vsync: false, variableRefresh: false)
        XCTAssertFalse(r.variableRefresh); XCTAssertFalse(r.layer.displaySyncEnabled, "back to V-sync off, as before")
    }

    func testVariableRefreshPresentsForAtLeastTheShortestRefresh() {
        XCTAssertEqual(StreamMetalRenderer.minimumPresentDuration(variableRefresh: true, shortestRefresh: 1.0 / 120)!, 1.0 / 120, accuracy: 1e-9)
        XCTAssertNil(StreamMetalRenderer.minimumPresentDuration(variableRefresh: false, shortestRefresh: 1.0 / 120), "V-sync on or off: plain present, as before")
        XCTAssertNil(StreamMetalRenderer.minimumPresentDuration(variableRefresh: true, shortestRefresh: 0), "interval unknown")
        XCTAssertNil(StreamMetalRenderer.minimumPresentDuration(variableRefresh: true, shortestRefresh: .infinity))
        XCTAssertNil(StreamMetalRenderer.minimumPresentDuration(variableRefresh: true, shortestRefresh: 0.5), "implausible")
    }

    func testFresherVsyncFrameRateIsTwiceTheDisplay() {
        XCTAssertEqual(StreamProfile.fresherVsyncFrameRate(streamFPS: 60, displayHz: 60), 120, "60 Hz MacBook Air")
        XCTAssertEqual(StreamProfile.fresherVsyncFrameRate(streamFPS: 30, displayHz: nil), 120, "unknown display: 60 Hz")
        XCTAssertNil(StreamProfile.fresherVsyncFrameRate(streamFPS: 120, displayHz: 60), "already faster than the display")
        XCTAssertEqual(StreamProfile.fresherVsyncFrameRate(streamFPS: 120, displayHz: 120), 240)
        XCTAssertNil(StreamProfile.fresherVsyncFrameRate(streamFPS: 144, displayHz: 144), "288 fps is past the list")
    }
}

final class StreamEstimatedTotalTests: XCTestCase {
    func testEstimatedTotalIsHostPlusHalfTheRoundTripPlusThisMac() {
        XCTAssertEqual(StreamTelemetry.estimatedTotal(hostMs: 3.3, networkRoundTripMs: 1.3, thisMacMs: 7.8)!, 11.75, accuracy: 0.001)
        XCTAssertNil(StreamTelemetry.estimatedTotal(hostMs: nil, networkRoundTripMs: 1.3, thisMacMs: 7.8), "the host didn't report")
        XCTAssertNil(StreamTelemetry.estimatedTotal(hostMs: 3, networkRoundTripMs: 1, thisMacMs: nil))
        var s = StreamTelemetry.Sample(); s.hostMs = 3; s.networkMs = 2; s.clientMs = 8
        XCTAssertEqual(s.estimatedTotalMs, 12)
    }
}
