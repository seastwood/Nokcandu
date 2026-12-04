import XCTest
@testable import NokcanduCore

final class PadEdgeFeelTests: XCTestCase {
    private func settings(enter: Double? = nil, leave: Double? = nil, pulse: Double? = nil, every: Double? = nil) -> PadSteamTrackpadSettings {
        var s = PadSteamTrackpadSettings(mode: .mouse); s.edge = 0.2
        s.edgeEnterHaptic = enter; s.edgeLeaveHaptic = leave; s.edgeHaptic = pulse; s.edgeHapticMS = every
        return s
    }

    func testDetentOnlyClicksOnceAndNeverRepeats() {
        let s = settings(enter: 0.6)
        var f = PadEdgeFeel()
        XCTAssertEqual(f.update(held: false, touching: true, at: 0, settings: s), 0)
        XCTAssertEqual(f.update(held: true, touching: true, at: 1, settings: s), 0.6)
        for t in stride(from: 1.01, through: 3, by: 0.01) { XCTAssertEqual(f.update(held: true, touching: true, at: t, settings: s), 0) }
        // Moving off without a leave click set: nothing.
        XCTAssertEqual(f.update(held: false, touching: true, at: 3.1, settings: s), 0)
        // And back on: a click again.
        XCTAssertEqual(f.update(held: true, touching: true, at: 3.2, settings: s), 0.6)
    }

    func testLeaveClickOnMovingOffButNotOnLifting() {
        let s = settings(enter: 0.6, leave: 0.25)
        var f = PadEdgeFeel()
        _ = f.update(held: true, touching: true, at: 1, settings: s)
        XCTAssertEqual(f.update(held: false, touching: true, at: 1.2, settings: s), 0.25)
        _ = f.update(held: true, touching: true, at: 1.4, settings: s)
        XCTAssertEqual(f.update(held: false, touching: false, at: 1.6, settings: s), 0)     // lifted
    }

    func testPulsesAloneMarkArrivalAsBefore() {
        let s = settings(pulse: 0.3, every: 100)
        var f = PadEdgeFeel()
        XCTAssertEqual(f.update(held: true, touching: true, at: 1.0, settings: s), 0.3)
        XCTAssertEqual(f.update(held: true, touching: true, at: 1.05, settings: s), 0)
        XCTAssertEqual(f.update(held: true, touching: true, at: 1.10, settings: s), 0.3)
        // A long gap: one pulse, not a burst.
        XCTAssertEqual(f.update(held: true, touching: true, at: 2.0, settings: s), 0.3)
        XCTAssertEqual(f.update(held: true, touching: true, at: 2.05, settings: s), 0)
    }

    func testDetentThenPulsesStartOneIntervalLater() {
        let s = settings(enter: 0.8, pulse: 0.2, every: 100)
        var f = PadEdgeFeel()
        XCTAssertEqual(f.update(held: true, touching: true, at: 1.0, settings: s), 0.8)
        XCTAssertEqual(f.update(held: true, touching: true, at: 1.05, settings: s), 0)
        XCTAssertEqual(f.update(held: true, touching: true, at: 1.10, settings: s), 0.2)
    }

    func testEdgeFallsBackToKeyFeelUntilItHasItsOwn() {
        var s = settings(); s.keyEnterHaptic = 0.4; s.keyLeaveHaptic = 0.1
        XCTAssertEqual(s.edgeEnterStrength, 0.4); XCTAssertEqual(s.edgeLeaveStrength, 0.1)
        s.edgeEnterHaptic = 0; s.edgeLeaveHaptic = 0.5
        XCTAssertEqual(s.edgeEnterStrength, 0); XCTAssertEqual(s.edgeLeaveStrength, 0.5)
    }

    func testAMissedClickIsTriedAgainBriefly() {
        let s = settings(enter: 0.6)
        var f = PadEdgeFeel()
        XCTAssertEqual(f.update(held: true, touching: true, at: 1, settings: s), 0.6)
        f.missed(0.6, at: 1)
        XCTAssertEqual(f.update(held: true, touching: true, at: 1.004, settings: s), 0.6)
        XCTAssertEqual(f.update(held: true, touching: true, at: 1.008, settings: s), 0)       // once
        f.missed(0.6, at: 2)
        XCTAssertEqual(f.update(held: true, touching: true, at: 2.1, settings: s), 0)         // too late
    }
}

final class PadEdgeGlideTests: XCTestCase {
    private func settings(_ mode: PadSteamTrackpadSettings.Mode = .mouse) -> PadSteamTrackpadSettings {
        var s = PadSteamTrackpadSettings(mode: mode); s.edge = 0.2; s.rotation = 0; s.keepsMovingAtEdge = true; s.edgeMoveSpeed = 1000
        return s
    }

    func testKeepsMovingTowardsTheFingerAtTheSetSpeed() {
        let s = settings()
        var g = PadEdgeGlide()
        XCTAssertTrue(g.touch(down: true, x: 0.95, y: 0, at: 1.0, settings: s).isEmpty)          // arriving
        var total = 0
        for i in 1...250 { total += g.tick(at: 1.0 + Double(i) * 0.004, settings: s).x }          // one second
        XCTAssertEqual(Double(total), 1000, accuracy: 2)
        // Up on the pad is up on the screen (y down).
        var up = PadEdgeGlide()
        _ = up.touch(down: true, x: 0, y: 0.95, at: 0, settings: s)
        XCTAssertLessThan(up.tick(at: 0.1, settings: s).y, 0)
    }

    func testReportsAndTicksTogetherDontDoubleTheSpeed() {
        let s = settings()
        var g = PadEdgeGlide(); var total = 0
        _ = g.touch(down: true, x: 0.95, y: 0, at: 0, settings: s)
        for i in 1...500 {
            let t = Double(i) * 0.002
            total += i % 2 == 0 ? g.tick(at: t, settings: s).x : g.touch(down: true, x: 0.95, y: 0, at: t, settings: s).x
        }
        XCTAssertEqual(Double(total), 1000, accuracy: 2)
    }

    func testNothingInsideTheEdgeOrWhenOff() {
        var s = settings()
        var g = PadEdgeGlide()
        _ = g.touch(down: true, x: 0.5, y: 0, at: 0, settings: s)
        XCTAssertTrue(g.tick(at: 0.1, settings: s).isEmpty)
        s.keepsMovingAtEdge = false
        var off = PadEdgeGlide()
        _ = off.touch(down: true, x: 0.95, y: 0, at: 0, settings: s)
        XCTAssertTrue(off.tick(at: 0.1, settings: s).isEmpty)
        // Lifting stops it.
        var lift = PadEdgeGlide(); let on = settings()
        _ = lift.touch(down: true, x: 0.95, y: 0, at: 0, settings: on)
        _ = lift.touch(down: false, x: 0.95, y: 0, at: 0.01, settings: on)
        XCTAssertTrue(lift.tick(at: 0.1, settings: on).isEmpty)
    }

    func testTheEarlierStickOnlySettingStillReadsAndStaysWithTheStick() {
        var s = PadSteamTrackpadSettings(mode: .velocityStick); s.velocityEdgeHold = true
        XCTAssertTrue(s.keepsMovingAtEdge)
        s.mode = .trackball
        XCTAssertFalse(s.keepsMovingAtEdge)        // never turns on by itself for another behavior
        s.keepsMovingAtEdge = true
        XCTAssertTrue(s.keepsMovingAtEdge); XCTAssertNil(s.velocityEdgeHold)
        s.mode = .velocityStick
        XCTAssertTrue(s.keepsMovingAtEdge)
        s.keepsMovingAtEdge = false
        XCTAssertNil(s.edgeMove); XCTAssertNil(s.velocityEdgeHold)
    }
}

final class PadProfileIntegrityTests: XCTestCase {
    private var folder: URL!
    override func setUpWithError() throws {
        folder = FileManager.default.temporaryDirectory.appendingPathComponent("NokcanduProfileIntegrity-\(UUID().uuidString)", isDirectory: true)
        try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: folder) }

    func testCoopPlayersProfilesTravelAndStayLinked() throws {
        var guest = PadProfiles.Profile(name: "Guest")
        guest.base[.a] = .as(.key(1))
        var host = PadProfiles.Profile(name: "Host")
        host.players = [.profile(guest.id), .same, .profile(host.id)]
        let text = try PadProfiles.exportText(host, all: [guest, host])
        let imported = try PadProfiles.importText(text, existing: [])
        XCTAssertEqual(imported.map(\.name), ["Guest", "Host"])
        let g = imported[0], h = imported[1]
        XCTAssertNotEqual(g.id, guest.id); XCTAssertNotEqual(h.id, host.id)
        XCTAssertEqual(h.players, [.profile(g.id), .same, .profile(h.id)])
        XCTAssertEqual(g.base[.a], .as(.key(1)))
    }

    func testABackupOfEverythingComesBackExactlyWithItsFolders() throws {
        var a = PadProfiles.Profile(name: "A")
        a.steamRightTrackpad = { var s = PadSteamTrackpadSettings(mode: .trackball); s.edge = 0.25; s.keepsMovingAtEdge = true
            s.edgeMoveSpeed = 900; s.edgeEnterHaptic = 0.7; s.edgeLeaveHaptic = 0; s.edgeHaptic = 0.2; s.edgeHapticMS = 150; return s }()
        var b = PadProfiles.Profile(name: "B", buildsOn: [a.id])
        b.players = [.profile(a.id)]
        let c = PadProfiles.Profile(name: "C")
        let all = [a, b, c]
        var folders = PadProfileFolders()
        let fps = folders.add("FPS"), tactical = folders.add("Tactical", in: fps.id)
        _ = folders.add("Empty")
        folders.place(a.id, in: tactical.id); folders.place(b.id, in: fps.id)
        let zip = folder.appendingPathComponent("all.zip")
        try PadProfiles.exportArchive(all, all: all, folders: folders, to: zip)

        // On a fresh Mac: every profile exactly as it was, apart from its id.
        let r = try PadProfiles.importFiles([zip], existing: [])
        XCTAssertTrue(r.unreadable.isEmpty); XCTAssertTrue(r.skippedSettings.isEmpty)
        for p in all {
            let q = try XCTUnwrap(r.added.first { $0.name == p.name })
            var expected = PadProfiles.remapped(p, ids: r.ids, keep: { _ in false }); expected.id = q.id
            XCTAssertEqual(q, expected, p.name)
        }
        // And sorted into the same folders, empty ones too.
        var here = PadProfileFolders()
        here.restore(try XCTUnwrap(r.folders), ids: r.ids)
        XCTAssertEqual(Set(here.paths().map(\.path)), ["FPS", "FPS / Tactical", "Empty"])
        let newA = try XCTUnwrap(r.ids[a.id]), newB = try XCTUnwrap(r.ids[b.id])
        XCTAssertEqual(here.folder(here.placement[newA])?.name, "Tactical")
        XCTAssertEqual(here.folder(here.placement[newB])?.name, "FPS")
        // Restoring again uses the folders already there rather than doubling them.
        here.restore(try XCTUnwrap(r.folders), ids: r.ids)
        XCTAssertEqual(here.folders.count, 3)
    }

    func testAnExportThatCantBeWrittenFailsInsteadOfSavingNothing() {
        var p = PadProfiles.Profile(name: "Broken")
        p.steamRightTrackpad = { var s = PadSteamTrackpadSettings(mode: .mouse); s.sensitivity = .nan; return s }()
        XCTAssertThrowsError(try PadProfiles.exportText(p, all: [p]))
        XCTAssertThrowsError(try PadProfiles.exportFiles([p], all: [p], to: folder.appendingPathComponent("out")))
    }

    func testASettingFromANewerVersionDoesntLoseTheWholeProfile() throws {
        var p = PadProfiles.Profile(name: "Newer")
        p.base[.a] = .as(.key(49)); p.base[.b] = .as(.key(50))
        var text = try PadProfiles.exportText(p, all: [p])
        text = text.replacingOccurrences(of: "\"key:50\"", with: "\"hologram:on\"")
        let file = folder.appendingPathComponent("newer.nokpad.json")
        try Data(text.utf8).write(to: file)
        let r = try PadProfiles.importFiles([file], existing: [])
        XCTAssertEqual(r.added.count, 1); XCTAssertEqual(r.skippedSettings.count, 1)
        XCTAssertEqual(r.added[0].base[.a], .as(.key(49)))
    }
}
