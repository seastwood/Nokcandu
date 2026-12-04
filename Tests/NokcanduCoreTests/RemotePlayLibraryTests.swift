import XCTest
import NokcanduRemotePlay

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
