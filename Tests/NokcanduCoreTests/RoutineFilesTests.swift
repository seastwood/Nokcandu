import XCTest
@testable import NokcanduCore

final class RoutineFilesTests: XCTestCase {
    func testRoundTripGivesSameRoutines() throws {
        var r = Routine.autoClicker()
        r.shortcut = 96
        let back = try RoutineFiles.read(RoutineFiles.data([r, .holdKey()]))
        XCTAssertEqual(back.count, 2)
        XCTAssertEqual(back[0], r.sanitized())
    }

    func testRejectsJunkNewerAndEmpty() {
        XCTAssertThrowsError(try RoutineFiles.read(Data("nope".utf8)))
        XCTAssertThrowsError(try RoutineFiles.read(Data(#"{"nokroutine":99,"routines":[{"name":"x","steps":[]}]}"#.utf8)))
        XCTAssertThrowsError(try RoutineFiles.read(Data(#"{"nokroutine":1,"routines":[]}"#.utf8)))
    }

    func testSanitizedCapsEverything() {
        var s = Routine.Step(.type, text: String(repeating: "a", count: 50_000))
        s.ms = 10_000_000
        var p = Routine.Step(.path)
        p.path = Array(repeating: .init(dx: 1, dy: 1, ms: 1), count: Routine.Step.maxPathPoints + 50)
        var m = Routine.Step(.move, x: .nan, y: .infinity)
        m.amount = 1_000_000
        var r = Routine(name: "   ", steps: [s, p, m])
        r.shortcut = 4000
        let c = r.sanitized()
        XCTAssertEqual(c.name, "Routine")
        XCTAssertEqual(c.steps[0].text?.count, Routine.maxTypedText)
        XCTAssertEqual(c.steps[0].ms, Routine.maxStepMS)
        XCTAssertEqual(c.steps[1].path?.count, Routine.Step.maxPathPoints)
        XCTAssertEqual(c.steps[2].x, 0)
        XCTAssertEqual(c.steps[2].y, 0)
        XCTAssertEqual(c.steps[2].amount, 1000)
        XCTAssertNil(c.shortcut)
    }

    func testMergeNamesIdsDuplicatesAndKeys() {
        var here = Routine.autoClicker(); here.shortcut = 96
        var same = here; same.id = "other"; same.name = "Renamed"
        var clash = Routine.holdKey(); clash.name = here.name; clash.shortcut = 96
        let m = RoutineFiles.merge([same, clash], into: [here])
        XCTAssertEqual(m.alreadyHere, 1)
        XCTAssertEqual(m.added.count, 1)
        XCTAssertEqual(m.added[0].name, here.name + " 2")
        XCTAssertNil(m.added[0].shortcut)
        XCTAssertNotEqual(m.added[0].id, clash.id)
        XCTAssertEqual(m.list.count, 2)
    }

    func testMergeStopsAtLimit() {
        let full = (0..<RoutineStore.limit).map { Routine(name: "R\($0)", steps: [.init(.wait, ms: $0 + 1)]) }
        let m = RoutineFiles.merge([Routine(name: "New", steps: [.init(.wait, ms: 99_999)])], into: full)
        XCTAssertEqual(m.overLimit, 1)
        XCTAssertTrue(m.added.isEmpty)
    }

    func testReviewShowsTypedText() {
        let r = Routine(name: "T", steps: [.init(.type, text: "rm -rf ~\n")])
        let notes = RoutineFiles.reviewNotes([r])
        XCTAssertTrue(notes.contains { $0.contains("types “rm -rf ~⏎”") })
    }

    func testFileNameIsSafe() {
        XCTAssertEqual(RoutineFiles.fileName(for: Routine(name: "a/b:c")), "a b c.nokroutine.json")
        XCTAssertEqual(RoutineFiles.fileName(for: Routine(name: "")), "Routine.nokroutine.json")
    }
}

final class RoutineButtonTests: XCTestCase {
    func testTokenRoundTripsAndRejectsJunk() {
        let o = PadProfiles.Output.routine("8F2C-ab12")
        XCTAssertEqual(PadProfiles.Output(token: o.token), o)
        XCTAssertNil(PadProfiles.Output(token: "routine:"))
        XCTAssertNil(PadProfiles.Output(token: "routine:a b"))
        XCTAssertNil(PadProfiles.Output(token: "routine:" + String(repeating: "a", count: 65)))
    }

    func testProfileNumbersItsRoutinesSorted() {
        var p = PadProfiles.Profile(name: "R")
        p.layers[0][.a] = .as(.routine("bbb-2"))
        p.layers[0][.b] = .as(.routine("aaa-1"))
        XCTAssertEqual(PadProfiles.routineIDs(p, all: [p]), ["aaa-1", "bbb-2"])
        let text = PadProfiles.compile(p, all: [p])
        XCTAssertTrue(text.contains("routine:0"), text)
        XCTAssertTrue(text.contains("routine:1"), text)
        XCTAssertFalse(text.contains("aaa-1"))
    }
}
