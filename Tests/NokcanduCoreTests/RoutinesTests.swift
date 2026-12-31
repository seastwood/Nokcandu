import XCTest
@testable import NokcanduCore
@testable import NokcanduStreams

final class RoutinesTests: XCTestCase {
    typealias S = Routine.Step

    func testTimelinePlacesEachStepInTime() {
        let tl = Routine.timeline([S(.key, key: 14, ms: 50), S(.wait, ms: 100), S(.click, mouse: .right, ms: 20), S(.scroll, amount: -2)])
        XCTAssertEqual(tl.events.map(\.action), [.key(14, true), .key(14, false), .mouse(1, true), .mouse(1, false), .scroll(-2)])
        XCTAssertEqual(tl.events.map(\.at), [0, 0.05, 0.15, 0.17, 0.17].map { $0 }, accuracy: 1e-9)
        XCTAssertEqual(tl.duration, 0.17, accuracy: 1e-9)
    }

    func testMovementIsSpreadWithoutLosingPixels() {
        let tl = Routine.timeline([S(.move, x: 101, y: -7, ms: 80)])
        var x = 0, y = 0
        for e in tl.events { if case .move(let dx, let dy) = e.action { x += dx; y += dy } }
        XCTAssertEqual(x, 101); XCTAssertEqual(y, -7)
        XCTAssertGreaterThan(tl.events.count, 5)
        XCTAssertLessThan(tl.events.last!.at, 0.08)
    }

    func testControllerButtonsTriggersAndSticks() {
        let tl = Routine.timeline([S(.button, button: .a, ms: 40), S(.buttonDown, button: .rt), S(.stick, x: 0, y: 1, stick: 1, ms: 100)])
        XCTAssertEqual(tl.events.map(\.action), [.pad(.a, true), .pad(.a, false), .axis(5, 32767), .axis(2, 0), .axis(3, -32767), .axis(2, 0), .axis(3, 0)])
        XCTAssertEqual(tl.duration, 0.14, accuracy: 1e-9)
    }

    func testRecordingBecomesTidySteps() {
        let rec: [Routine.Recorded] = [
            .init(at: 0, action: .key(13, true)), .init(at: 0.2, action: .key(13, false)),
            .init(at: 0.5, action: .move(3, 0)), .init(at: 0.51, action: .move(4, 1)), .init(at: 0.52, action: .move(1, 0)),
            .init(at: 1.0, action: .mouse(0, true)), .init(at: 1.002, action: .mouse(0, false)),
        ]
        let steps = Routine.steps(from: rec)
        XCTAssertEqual(steps.map(\.kind), [.key, .wait, .path, .wait, .click])
        XCTAssertEqual(steps[0].key, 13); XCTAssertEqual(steps[0].ms, 200)
        XCTAssertEqual(steps[2].path?.map(\.ms), [0, 10, 20]); XCTAssertEqual(steps[2].path?.reduce(0) { $0 + $1.dx }, 8); XCTAssertEqual(steps[2].duration, 20)
        XCTAssertEqual(steps[3].ms, 480)
        XCTAssertEqual(steps[4].mouse, .left)
    }

    func testRepeatsAndLimitsReadSafely() throws {
        let json = #"[{"id":"r","name":"Spam","steps":[{"id":"s","kind":"click"}],"repeatMode":"count","count":0,"startDelay":99,"stopAfterMinutes":-3}]"#
        let r = try JSONDecoder().decode([Routine].self, from: Data(json.utf8))[0]
        XCTAssertEqual(r.passes, 1)                      // count clamped to at least 1
        XCTAssertEqual(r.startDelay, 10)
        XCTAssertNil(r.stopAfterMinutes)
        XCTAssertEqual(r.steps[0].duration, 50)
        XCTAssertNil(Routine.autoClicker().passes)       // until stopped
    }

    func testStoreRoundTrips() throws {
        let u = FileManager.default.temporaryDirectory.appendingPathComponent("routines-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: u) }
        var r = Routine.autoClicker(); r.shortcut = 100
        let h = Routine.holdKey()
        try RoutineStore.save([r, h], to: u)
        XCTAssertEqual(RoutineStore.load(from: u), [r, h])
    }
}

private func XCTAssertEqual(_ a: [Double], _ b: [Double], accuracy: Double, file: StaticString = #filePath, line: UInt = #line) {
    XCTAssertEqual(a.count, b.count, file: file, line: line)
    for (x, y) in zip(a, b) { XCTAssertEqual(x, y, accuracy: accuracy, file: file, line: line) }
}

final class RoutineAppTests: XCTestCase {
    func testAnyAppOrOneApp() throws {
        var r = Routine.autoClicker()
        XCTAssertTrue(r.worksIn(bundleID: "com.example.game", path: "/Applications/Game.app"))
        r.appBundleID = "local.nokcandu.steam.730"; r.appName = "Counter-Strike 2"; r.appPath = "/Users/x/Applications/Nokcandu Games/Counter-Strike 2.app"
        XCTAssertTrue(r.worksIn(bundleID: "local.nokcandu.steam.730", path: nil))
        // The game's own program inside its Nokcandu app.
        XCTAssertTrue(r.worksIn(bundleID: "org.winehq.wine", path: r.appPath! + "/Contents/SharedSupport/GameApp/cs2.app"))
        XCTAssertFalse(r.worksIn(bundleID: "com.apple.Safari", path: "/Applications/Safari.app"))
        XCTAssertFalse(r.worksIn(bundleID: nil, path: r.appPath! + " Copy.app"))
        let back = try JSONDecoder().decode(Routine.self, from: JSONEncoder().encode(r))
        XCTAssertEqual(back.appBundleID, r.appBundleID); XCTAssertEqual(back.appPath, r.appPath)
    }
}

final class RoutinePositionAndStreamPictureTests: XCTestCase {
    func testRecordingStartsAtWhereThePointerWas() {
        let rec: [Routine.Recorded] = [.init(at: 0, action: .moveTo(640.4, 300)), .init(at: 0.2, action: .move(10, 0)), .init(at: 0.5, action: .mouse(0, true)), .init(at: 0.55, action: .mouse(0, false))]
        let steps = Routine.steps(from: rec)
        XCTAssertEqual(steps.first?.kind, .moveTo)
        XCTAssertEqual(steps.first?.x, 640); XCTAssertEqual(steps.first?.y, 300)
        XCTAssertEqual(Routine.timeline(steps).events.first?.action, .moveTo(640, 300))
    }

    func testPictureShapeReadsAndDefaultsToKeepingItsShape() throws {
        XCTAssertEqual(StreamProfile.Video().scaling, .fit)
        var v = StreamProfile.Video(); v.scaling = .fill; v.interpolation = true
        let back = try JSONDecoder().decode(StreamProfile.Video.self, from: JSONEncoder().encode(v))
        XCTAssertEqual(back.scaling, .fill); XCTAssertTrue(back.interpolation)
        XCTAssertEqual(try JSONDecoder().decode(StreamProfile.Video.self, from: Data("{}".utf8)).scaling, .fit)
    }
}

final class RoutinePathTests: XCTestCase {
    func testAContinuousMovementIsOneStepAndPlaysAsRecorded() {
        var rec: [Routine.Recorded] = []
        for i in 0..<200 { rec.append(.init(at: Double(i) * 0.008, action: .move(1, -1))) }
        rec.append(.init(at: 3, action: .move(5, 0)))          // after a pause: a path of its own
        let steps = Routine.steps(from: rec)
        XCTAssertEqual(steps.map(\.kind), [.path, .wait, .path])
        XCTAssertEqual(steps[0].path?.count, 200)
        let tl = Routine.timeline(steps)
        XCTAssertEqual(tl.events.count, 201)
        XCTAssertEqual(tl.events[199].at, 1.592, accuracy: 0.002)
        XCTAssertEqual(tl.events[200].at, 3, accuracy: 0.002)
    }

    func testOlderMovementStepsJoinIntoPathsWithTheSameMovement() {
        let old: [Routine.Step] = [.init(.moveTo, x: 10, y: 10), .init(.move, x: -85, y: -9, ms: 47), .init(.wait, ms: 8), .init(.move, x: -115, y: -64, ms: 49),
                                   .init(.wait, ms: 8), .init(.click, mouse: .left), .init(.move, x: 3, y: 0, ms: 0)]
        let joined = Routine.joinMovements(old)
        XCTAssertEqual(joined.map(\.kind), [.moveTo, .path, .wait, .click, .path])
        func sum(_ steps: [Routine.Step]) -> (Int, Int) {
            Routine.timeline(steps).events.reduce((0, 0)) { a, e in if case .move(let x, let y) = e.action { return (a.0 + x, a.1 + y) }; return a }
        }
        XCTAssertEqual(sum(joined).0, sum(old).0); XCTAssertEqual(sum(joined).1, sum(old).1)
    }
}

final class DualSenseTriggerTests: XCTestCase {
    func testDSXMessagesAreReadStrictly() {
        let json = #"{"instructions":[{"type":1,"parameters":[0,2,13,2,8]},{"type":1,"parameters":[0,1,14,1,6,8,8]},{"type":2,"parameters":[0,255,0,64]},{"type":5,"parameters":[0,0,255]},{"type":3,"parameters":[0,1]},{"type":1,"parameters":[0,2,12,1,2,3]}]}"#
        let m = DSXMessage.parse(Data(json.utf8))
        XCTAssertEqual(m.count, 5)
        XCTAssertEqual(m[0], .trigger(controller: 0, right: true, effect: .feedbackFrom(start: 2.0 / 9, strength: 1), mode: 13))
        if case .trigger(_, false, .weapon(let s, let e, let k)?, 14) = m[1] { XCTAssertEqual(s, 1.0 / 8, accuracy: 1e-6); XCTAssertEqual(e, 6.0 / 8, accuracy: 1e-6); XCTAssertEqual(k, 1) } else { XCTFail("bow") }
        XCTAssertEqual(m[2], .light(controller: 0, r: 255, g: 0, b: 64))
        XCTAssertEqual(m[3], .rumble(controller: 0, light: 0, heavy: 1))
        XCTAssertEqual(m[4], .trigger(controller: 0, right: true, effect: nil, mode: 12))   // custom values: left alone
        XCTAssertEqual(DSXMessage.parse(Data("not json".utf8)), [])
        XCTAssertEqual(DSXMessage.parse(Data(repeating: 32, count: DSXMessage.maxSize + 1)), [])
        let many = #"{"instructions":["# + Array(repeating: #"{"type":2,"parameters":[0,1,2,3]}"#, count: 40).joined(separator: ",") + "]}"
        XCTAssertEqual(DSXMessage.parse(Data(many.utf8)), [])
    }

    func testProfileTriggersSaveAndFollowTheirLayer() throws {
        var t = PadAdaptiveTrigger(mode: .wall); t.start = 0.2; t.end = 0.6; t.strength = 0.8
        if case .weapon(let s, let e, let k) = t.effect { XCTAssertEqual(s, 0.2, accuracy: 1e-6); XCTAssertEqual(e, 0.6, accuracy: 1e-6); XCTAssertEqual(k, 0.8, accuracy: 1e-6) } else { XCTFail() }
        var p = PadProfiles.Profile(name: "T", layers: [.init(id: "base", name: "Base"), .init(id: "aim", name: "Aim")])
        p.adaptiveTriggers = PadAdaptiveTriggers(right: PadAdaptiveTrigger(mode: .resistance))
        p.layers[1].adaptiveTriggers = PadAdaptiveTriggers(right: t)
        let back = try JSONDecoder().decode(PadProfiles.Profile.self, from: JSONEncoder().encode(p))
        XCTAssertEqual(back.adaptiveTriggers, p.adaptiveTriggers); XCTAssertEqual(back.layers[1].adaptiveTriggers, p.layers[1].adaptiveTriggers)
        let per = PadProfiles.adaptiveTriggers(back, all: [back])
        XCTAssertEqual(per.count, 2)
        XCTAssertEqual(per[0]?.right.mode, .resistance); XCTAssertEqual(per[1]?.right.mode, .wall)
        // Out-of-range values read back clamped.
        let odd = try JSONDecoder().decode(PadAdaptiveTrigger.self, from: Data(#"{"mode":"zones","strength":7,"zones":[2,-1]}"#.utf8))
        XCTAssertEqual(odd.strength, 1); XCTAssertEqual(odd.zones.count, 10); XCTAssertEqual(odd.zones[0], 1); XCTAssertEqual(odd.zones[1], 0)
    }
}
