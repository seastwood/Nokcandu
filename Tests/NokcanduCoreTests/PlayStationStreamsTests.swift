import XCTest
@testable import NokcanduCore

final class PlayStationStreamsTests: XCTestCase {
    private var folder: URL!
    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("NokcanduPS-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    func testAccountIDFromSonysUserIDIsTheNumberLittleEndian() {
        XCTAssertEqual(PlayStationAccount.bytes(userID: "1"), Data([1, 0, 0, 0, 0, 0, 0, 0]))
        XCTAssertEqual(PlayStationAccount.bytes(userID: "7279847329471023811"), withUnsafeBytes(of: UInt64(7279847329471023811).littleEndian) { Data($0) })
        XCTAssertNil(PlayStationAccount.bytes(userID: "0"))
        XCTAssertNil(PlayStationAccount.bytes(userID: "abc"))
        // As base64 (what other Remote Play apps show), 8 bytes only.
        let id = Data([1, 2, 3, 4, 5, 6, 7, 8])
        XCTAssertEqual(PlayStationAccount.bytes(id.base64EncodedString()), id)
        XCTAssertNil(PlayStationAccount.bytes(Data([1, 2, 3]).base64EncodedString()))
        XCTAssertNil(PlayStationAccount.bytes(Data(count: 8).base64EncodedString()))
    }

    func testTheSignInRedirectGivesItsCode() {
        XCTAssertEqual(PlayStationAccount.code(fromRedirect: URL(string: "https://remoteplay.dl.playstation.net/remoteplay/redirect?code=AbC123&cid=x")!), "AbC123")
        XCTAssertNil(PlayStationAccount.code(fromRedirect: URL(string: "https://example.com/redirect?code=AbC123")!))
        XCTAssertNil(PlayStationAccount.code(fromRedirect: URL(string: "https://remoteplay.dl.playstation.net/remoteplay/redirect?error=denied")!))
        XCTAssertTrue(PlayStationAccount.signInURL.absoluteString.contains("client_id=\(PlayStationAccount.clientID)"))
    }

    func testKeysAreSavedForTheOwnerOnlyAndReadBack() throws {
        let file = folder.appendingPathComponent("Streams/playstation.json")
        let k = PlayStationKeys(registKey: Data(repeating: 0x31, count: 16), rpKey: Data(repeating: 7, count: 16), rpKeyType: 1, accountID: Data([1, 2, 3, 4, 5, 6, 7, 8]))
        try PlayStationKeys.set(k, for: "ps-a", file: file)
        let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
        XCTAssertEqual((attrs[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        XCTAssertEqual(PlayStationKeys.load(from: file)["ps-a"], k)
        XCTAssertEqual(PlayStationKeys.load(from: file)["ps-a"]?.registKeyBytes?.count, 16)
        try PlayStationKeys.set(nil, for: "ps-a", file: file)
        XCTAssertNil(PlayStationKeys.load(from: file)["ps-a"])
        // Damaged keys aren't offered as usable.
        try Data(#"{"ps-b":{"registKey":"AAE=","rpKey":"AAE=","rpKeyType":0,"accountID":"AAE="}}"#.utf8).write(to: file)
        XCTAssertNil(PlayStationKeys.load(from: file)["ps-b"])
    }

    func testPictureUsesSonysSizesRatesAndBitrates() {
        var v = StreamProfile.Video()
        XCTAssertEqual(PlayStationVideo.size(for: v, ps5: true).name, "1080p")           // this Mac's display → the most
        v.width = 2560; v.height = 1600
        XCTAssertEqual(PlayStationVideo.size(for: v, ps5: true).name, "1080p")
        v.width = 1280; v.height = 800
        XCTAssertEqual(PlayStationVideo.size(for: v, ps5: true).name, "720p")
        v.height = 100
        XCTAssertEqual(PlayStationVideo.size(for: v, ps5: true).name, "360p")
        v.fps = 120; XCTAssertEqual(PlayStationVideo.fps(for: v), 60)
        v.fps = 30; XCTAssertEqual(PlayStationVideo.fps(for: v), 30)
        v.height = 1080; v.bitrateKbps = nil
        XCTAssertEqual(PlayStationVideo.bitrate(for: v, ps5: true), 15000)
        v.bitrateKbps = 900_000; XCTAssertEqual(PlayStationVideo.bitrate(for: v, ps5: true), 50000)
        v.codec = .automatic; v.hdr = false
        XCTAssertEqual(PlayStationVideo.codec(for: v, ps5: true, hevcDecodes: true), 1)
        v.hdr = true; XCTAssertEqual(PlayStationVideo.codec(for: v, ps5: true, hevcDecodes: true), 2)
        XCTAssertEqual(PlayStationVideo.codec(for: v, ps5: true, hevcDecodes: false), 0)
        XCTAssertEqual(PlayStationVideo.codec(for: v, ps5: false, hevcDecodes: true), 0)       // PS4: H.264 only
        v.codec = .h264; XCTAssertEqual(PlayStationVideo.codec(for: v, ps5: true, hevcDecodes: true), 0)
    }

    func testAConsoleIsAddedOnceWithALowLatencyFirstProfileAndSavedAndReadBack() throws {
        var lib = StreamLibrary()
        var pc = PlayStationConsole(ps5: true, target: 1_000_100, consoleID: "ABC")
        pc.registered = Date(timeIntervalSince1970: 1_000_000)
        let id = lib.addPlayStation(name: "PS5-123", address: "192.168.1.30", console: pc)
        XCTAssertEqual(lib.hosts.count, 1)
        XCTAssertTrue(lib.hosts[0].isPlayStation); XCTAssertTrue(lib.hosts[0].isPaired)
        let p = try XCTUnwrap(lib.profiles(for: id).first)
        XCTAssertEqual(p.video.renderer, .metal); XCTAssertFalse(p.video.vsync); XCTAssertEqual(p.video.pacing, .lowestLatency)
        XCTAssertEqual(p.video.codec, .hevc); XCTAssertEqual(p.video.height, 1080); XCTAssertEqual(p.video.fps, 60)
        // The same console at a new address (found by its ID): updated, not added again; profiles kept.
        let again = lib.addPlayStation(name: "Living room", address: "192.168.1.44", console: pc)
        XCTAssertEqual(again, id); XCTAssertEqual(lib.hosts.count, 1); XCTAssertEqual(lib.profiles(for: id).count, 1)
        XCTAssertEqual(lib.hosts[0].localAddress, "192.168.1.44"); XCTAssertEqual(lib.hosts[0].name, "Living room")
        // Through streams.json and back, and an older file without the field still reads.
        let file = folder.appendingPathComponent("streams.json")
        try lib.save(to: file)
        let back = StreamLibrary.load(from: file)
        XCTAssertEqual(back.hosts[0].playstation, lib.hosts[0].playstation)
        XCTAssertEqual(back, lib)
        let old = #"{"hosts":[{"id":"h1","name":"PC"}],"profiles":[]}"#
        try Data(old.utf8).write(to: file)
        XCTAssertNil(StreamLibrary.load(from: file).hosts.first?.playstation)
    }

    func testMicrophoneChoiceIsSavedAndOldProfilesStillRead() throws {
        var a = StreamProfile.Audio()
        a.microphone = true; a.microphoneDevice = "uid-1"
        let back = try JSONDecoder().decode(StreamProfile.Audio.self, from: JSONEncoder().encode(a))
        XCTAssertEqual(back.microphoneDevice, "uid-1"); XCTAssertTrue(back.microphone)
        XCTAssertNil(try JSONDecoder().decode(StreamProfile.Audio.self, from: Data(#"{"volume":1}"#.utf8)).microphoneDevice)
    }
}
