import XCTest
import NokcanduRemotePlay
@testable import NokcanduCore

private enum PlayStationPSNCheck { static func isClientDUID(_ s: String) -> Bool { PlayStationPSN.isClientDUID(s) } }

/// PlayStation Remote Play's library (chiaki-ng's, built with Nokcandu's Mbed TLS and Opus).
final class RemotePlayLibraryTests: XCTestCase {
    func testTheLibraryStartsAndItsKeyExchangeAgreesWithAnIndependentImplementation() {
        XCTAssertEqual(nk_ps_init(), 0)
        XCTAssertEqual(nk_ps_selftest_ecdh(), 0)
    }

    func testConsoleTargets() {
        XCTAssertEqual(nk_ps_target(true, "09060010"), 1_000_100)      // PS5
        XCTAssertGreaterThanOrEqual(nk_ps_target(false, "09008011"), 800)
        XCTAssertLessThan(nk_ps_target(false, ""), 1_000_000)          // a PS4 is never taken for a PS5
    }

    func testASessionWithNoConsoleThereEndsCleanly() {
        var connect = nk_ps_connect()
        let address = strdup("127.0.0.1")
        defer { free(address) }
        connect.address = UnsafePointer(address)
        connect.ps5 = true
        connect.width = 1280; connect.height = 720; connect.fps = 60; connect.bitrate = 10_000
        connect.codec = Int32(NK_PS_CODEC_HEVC)
        var callbacks = nk_ps_callbacks()
        var error = [CChar](repeating: 0, count: 256)
        let session = nk_ps_session_start(&connect, &callbacks, &error, error.count)
        XCTAssertNotNil(session, String(cString: error))
        usleep(300_000)
        nk_ps_session_free(session)
    }

    /// Internet sessions: curl (WebSockets, Mbed TLS), the Mac's root certificates, json-c, the event loop, PSN's IDs.
    func testWhatInternetSessionsNeedIsBuiltIn() {
        var info = [CChar](repeating: 0, count: 256)
        XCTAssertEqual(nk_ps_selftest_psn(&info, info.count), 0, String(cString: info))
        XCTAssertTrue(String(cString: info).contains("mbedTLS"), String(cString: info))
        var duid = [CChar](repeating: 0, count: 64)
        XCTAssertEqual(nk_ps_psn_client_duid(&duid, duid.count), 0)
        XCTAssertTrue(PlayStationPSNCheck.isClientDUID(String(cString: duid)))
    }

    /// PSN's sign-in server over HTTPS with the internet sessions' curl, trusting what the Mac trusts. Skipped offline.
    func testPSNsServersAreTrustedOverHTTPS() throws {
        var error = [CChar](repeating: 0, count: 512)
        let rc = nk_ps_selftest_https("https://auth.api.sonyentertainmentnetwork.com/", &error, error.count)
        if rc == 1 { throw XCTSkip("No internet: \(String(cString: error))") }
        XCTAssertNotEqual(rc, 2, "certificate not trusted: \(String(cString: error))")
        XCTAssertEqual(rc, 0, String(cString: error))
        // And a server whose certificate isn't trusted is refused.
        let bad = nk_ps_selftest_https("https://self-signed.badssl.com/", &error, error.count)
        if bad != 1 { XCTAssertEqual(bad, 2, String(cString: error)) }
    }

    func testAnInternetConnectionWithABadTokenFailsCleanly() {
        var list = [nk_ps_psn_device](repeating: nk_ps_psn_device(), count: 4)
        XCTAssertEqual(nk_ps_psn_devices("not-a-token", true, &list, Int32(list.count), nil, nil), -1)
        // Opened and cancelled before connecting: connecting then fails at once, and it frees cleanly.
        guard let psn = nk_ps_psn_open("not-a-token", nil, nil) else { return XCTFail("open") }
        nk_ps_psn_cancel(psn)
        var error = [CChar](repeating: 0, count: 256)
        XCTAssertNotEqual(nk_ps_psn_connect(psn, String(repeating: "ab", count: 32), true, &error, error.count), 0)
        nk_ps_psn_free(psn)
        // A session given a connection that never opened refuses it, and frees it (nothing leaks, nothing twice).
        var connect = nk_ps_connect()
        connect.psn = nk_ps_psn_open("not-a-token", nil, nil)
        XCTAssertNotNil(connect.psn)
        var callbacks = nk_ps_callbacks()
        connect.width = 1280; connect.height = 720; connect.fps = 60; connect.bitrate = 10_000
        XCTAssertNil(nk_ps_session_start(&connect, &callbacks, &error, error.count))
    }

    func testTheNetworkCheckAndPortGuessingFailCleanlyWithABadToken() {
        // A bad token: PSN refuses at its first step (or there's no network); nothing leaks or hangs.
        var n = nk_ps_psn_network()
        XCTAssertNotEqual(nk_ps_psn_check_network("not-a-token", &n, nil, nil), 0)
        XCTAssertNotEqual(n.failed_step, 0)
        guard let psn = nk_ps_psn_open("not-a-token", nil, nil) else { return XCTFail("open") }
        nk_ps_psn_set_port_guessing(psn, true)
        nk_ps_psn_free(psn)
    }

    func testLookingForConsolesStartsAndStops() {
        let all = nk_ps_discovery_start(nil, nil, nil, nil)
        XCTAssertNotNil(all)
        let one = nk_ps_discovery_start("127.0.0.1", nil, nil, nil)
        XCTAssertNotNil(one)
        usleep(200_000)
        nk_ps_discovery_stop(all)
        nk_ps_discovery_stop(one)
    }
}
