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
        let duid = PlayStationPSN.newClientDUID()
        let url = PlayStationAccount.signInURL(duid: duid).absoluteString
        XCTAssertTrue(url.contains("client_id=\(PlayStationAccount.clientID)"))
        // PSN only takes the sign-in's token over the internet from the device it was made for.
        XCTAssertTrue(url.contains("duid=\(duid)"))
    }

    func testThePSNSignInIsKeptForTheOwnerOnlyWithThisMacsDeviceID() throws {
        let file = folder.appendingPathComponent("Streams/psn.json")
        let fresh = PlayStationPSN.load(from: file)
        XCTAssertTrue(PlayStationPSN.isClientDUID(fresh.clientDUID))
        XCTAssertTrue(fresh.clientDUID.hasPrefix("0000000700410080"))
        XCTAssertEqual(fresh.clientDUID.count, 48)
        XCTAssertFalse(fresh.signedIn)
        XCTAssertNotEqual(PlayStationPSN.newClientDUID(), PlayStationPSN.newClientDUID())
        // The device ID for signing in is saved the first time, and the same afterwards.
        let duid = PlayStationPSN.clientDUIDForSignIn(file: file)
        XCTAssertEqual(PlayStationPSN.clientDUIDForSignIn(file: file), duid)
        var p = PlayStationPSN.load(from: file)
        XCTAssertEqual(p.clientDUID, duid)
        p.accessToken = "access"; p.refreshToken = "refresh"; p.expires = Date().addingTimeInterval(3600)
        p.accountID = Data([1, 2, 3, 4, 5, 6, 7, 8]).base64EncodedString(); p.signedInAt = Date()
        try p.save(to: file)
        let attrs = try FileManager.default.attributesOfItem(atPath: file.path)
        XCTAssertEqual((attrs[.posixPermissions] as? NSNumber)?.intValue, 0o600)
        let back = PlayStationPSN.load(from: file)
        XCTAssertTrue(back.signedIn)
        XCTAssertEqual(back.accountIDBytes, Data([1, 2, 3, 4, 5, 6, 7, 8]))
        XCTAssertEqual(back.usableToken(), "access")
        XCTAssertEqual(back.expires.map { Int($0.timeIntervalSince1970) }, p.expires.map { Int($0.timeIntervalSince1970) })
        // A token about to run out isn't used: it's renewed first.
        XCTAssertNil(back.usableToken(now: Date().addingTimeInterval(3590)))
        // Signing out keeps this Mac's device ID.
        try PlayStationPSN.signOut(file: file)
        let out = PlayStationPSN.load(from: file)
        XCTAssertFalse(out.signedIn)
        XCTAssertNil(out.usableToken())
        XCTAssertEqual(out.clientDUID, duid)
        // A damaged file gives a fresh record rather than a broken one.
        try Data("{}".utf8).write(to: file)
        XCTAssertTrue(PlayStationPSN.isClientDUID(PlayStationPSN.load(from: file).clientDUID))
    }

    func testAConsoleLinkedThroughPSNGetsAnAwayProfileOnce() {
        var lib = StreamLibrary()
        var c = PlayStationConsole(ps5: true, target: 1_000_100, consoleID: "ABC")
        c.registered = Date()
        let id = lib.addPlayStation(name: "PS5", address: "192.168.1.30", console: c)
        XCTAssertFalse(lib.hosts[0].playstation?.internetReady ?? true)
        let device = String(repeating: "ab", count: 32)
        XCTAssertNotNil(lib.linkPlayStation(hostID: id, psnDeviceID: device))
        XCTAssertEqual(lib.hosts[0].playstation?.psnDeviceID, device)
        XCTAssertTrue(lib.hosts[0].playstation?.internetReady ?? false)
        XCTAssertEqual(lib.profiles(for: id).map(\.name), ["Home", "Away"])
        XCTAssertEqual(lib.profiles(for: id).last?.route, .remote)
        XCTAssertEqual(lib.profiles(for: id).last?.video.renderer, .metal)      // as Home: the lowest-latency picture
        XCTAssertEqual(lib.profiles(for: id).last?.video.vsync, false)
        XCTAssertNil(lib.linkPlayStation(hostID: id, psnDeviceID: device))      // linked again: no second Away
        XCTAssertEqual(lib.profiles(for: id).count, 2)
        XCTAssertNil(lib.linkPlayStation(hostID: "nope", psnDeviceID: device))
    }

    func testAConsoleAddedFromPSNStreamsOverTheInternetWithoutRegisteringAtHome() {
        var lib = StreamLibrary()
        let device = String(repeating: "0f", count: 32)
        let id = lib.addPlayStationFromPSN(name: "Living Room", ps5: true, psnDeviceID: device)
        let h = lib.hosts.first { $0.id == id }
        XCTAssertEqual(h?.name, "Living Room")
        XCTAssertTrue(h?.isPlayStation ?? false)
        XCTAssertTrue(h?.isPaired ?? false)                     // ready to stream (through PSN)
        XCTAssertNil(h?.playstation?.registered)
        XCTAssertTrue(h?.candidates().isEmpty ?? false)          // no address of its own
        XCTAssertEqual(lib.profiles(for: id).map(\.route), [.remote])
        // Added again (or renamed on PSN): the same console, not a second one.
        XCTAssertEqual(lib.addPlayStationFromPSN(name: "PS5", ps5: true, psnDeviceID: device), id)
        XCTAssertEqual(lib.hosts.count, 1)
        XCTAssertEqual(lib.hosts.first?.name, "PS5")
        XCTAssertEqual(lib.profiles(for: id).count, 1)
        // A PS4 (PSN doesn't list them): 32 'A's, as chiaki-ng sends.
        XCTAssertEqual(PlayStationConsole.ps4PSNDeviceID.count, 64)
        let ps4 = lib.addPlayStationFromPSN(name: "PS4", ps5: false, psnDeviceID: PlayStationConsole.ps4PSNDeviceID)
        XCTAssertEqual(lib.hosts.first { $0.id == ps4 }?.playstation?.target, 1000)
        XCTAssertTrue(lib.hosts.first { $0.id == ps4 }?.playstation?.internetReady ?? false)
        XCTAssertFalse(PlayStationPSN.isDeviceID("xyz"))
    }

    func testAddingFromPSNAConsoleAlreadyAddedAtHomeLinksItInsteadOfAddingItTwice() {
        var lib = StreamLibrary()
        var c = PlayStationConsole(ps5: true, target: 1_000_100, consoleID: "ABC")
        c.registered = Date()
        let home = lib.addPlayStation(name: "Living Room PS5", address: "192.168.1.30", console: c)
        let device = String(repeating: "cd", count: 32)
        XCTAssertEqual(lib.addPlayStationFromPSN(name: "living room ps5", ps5: true, psnDeviceID: device), home)
        XCTAssertEqual(lib.hosts.count, 1)
        XCTAssertEqual(lib.hosts[0].playstation?.psnDeviceID, device)
        XCTAssertEqual(lib.hosts[0].playstation?.registered != nil, true)     // its home registration stays
        XCTAssertEqual(lib.profiles(for: home).map(\.name), ["Home", "Away"])
        // A differently named PS5 is another console.
        XCTAssertNotEqual(lib.addPlayStationFromPSN(name: "Bedroom", ps5: true, psnDeviceID: String(repeating: "ef", count: 32)), home)
        XCTAssertEqual(lib.hosts.count, 2)
    }

    func testOnlySonysOwnRedirectPageGivesACode() {
        // Look-alikes: another scheme, another host that starts the same, another path.
        XCTAssertNil(PlayStationAccount.code(fromRedirect: URL(string: "http://remoteplay.dl.playstation.net/remoteplay/redirect?code=A")!))
        XCTAssertNil(PlayStationAccount.code(fromRedirect: URL(string: "https://remoteplay.dl.playstation.net.evil.example/remoteplay/redirect?code=A")!))
        XCTAssertNil(PlayStationAccount.code(fromRedirect: URL(string: "https://remoteplay.dl.playstation.net/remoteplay/redirectX?code=A")!))
        XCTAssertNil(PlayStationAccount.code(fromRedirect: URL(string: "https://remoteplay.dl.playstation.net/remoteplay/redirect?code=")!))
    }

    func testRemotePlayLogsLeaveOutWhatIdentifiesAPlayer() {
        let r = PlayStationLogPrivacy.redact
        // Public addresses go; home-network ones stay (they're what troubleshooting needs).
        XCTAssertEqual(r("check_candidates: Received new candidate at 73.12.200.5:9303"), "check_candidates: Received new candidate at <public IP>:9303")
        XCTAssertEqual(r("Sent response to 192.168.1.30:9302"), "Sent response to 192.168.1.30:9302")
        XCTAssertEqual(r("local 10.0.0.4 and 172.20.1.1"), "local 10.0.0.4 and 172.20.1.1")
        XCTAssertEqual(r("candidate 2a01:4f8:c17:1::5 port 9303"), "candidate <IPv6> port 9303")
        XCTAssertEqual(r("link fe80::1 kept"), "link fe80::1 kept")
        // Device, session and account details.
        XCTAssertEqual(r("Duid: " + String(repeating: "ab", count: 32)), "Duid: <id>")
        XCTAssertEqual(r("session 3f2b8c1e-1234-4abc-9def-0123456789ab deleted"), "session <session id> deleted")
        XCTAssertEqual(r(#"Couldn't parse the following json: {"accountId":"123","onlineId":"me"}"#), "Couldn't parse the following json: {…}")
        // Ordinary lines are untouched (times, versions, counts).
        XCTAssertEqual(r("Took 16:31:48, version 1.10.1, 75 guesses"), "Took 16:31:48, version 1.10.1, 75 guesses")
        XCTAssertTrue(PlayStationLogPrivacy.isPrivate("169.254.3.3"))
        XCTAssertFalse(PlayStationLogPrivacy.isPrivate("8.8.8.8"))
        XCTAssertFalse(PlayStationLogPrivacy.isPrivate("172.32.0.1"))
    }

    func testOneTokenRenewalRunsAtATime() async throws {
        actor Counter { var n = 0; func next() -> Int { n += 1; return n } }
        let counter = Counter()
        async let a = PlayStationTokenGate.shared.run { try await Task.sleep(nanoseconds: 100_000_000); return "t\(await counter.next())" }
        async let b = PlayStationTokenGate.shared.run { try await Task.sleep(nanoseconds: 100_000_000); return "t\(await counter.next())" }
        let (x, y) = try await (a, b)
        XCTAssertEqual(x, y)                       // the second caller got the first renewal's token
        let n = await counter.n
        XCTAssertEqual(n, 1)
    }

    func testOlderConsolesWithoutAPSNLinkStillRead() throws {
        let json = #"{"ps5":true,"target":1000100,"consoleID":"ABC"}"#
        let c = try JSONDecoder().decode(PlayStationConsole.self, from: Data(json.utf8))
        XCTAssertNil(c.psnDeviceID)
        XCTAssertFalse(c.internetReady)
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
