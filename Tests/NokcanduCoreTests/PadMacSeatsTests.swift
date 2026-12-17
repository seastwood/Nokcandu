import XCTest
@testable import NokcanduCore

final class PadMacSeatsTests: XCTestCase {
    private func c(_ key: String, _ profile: String?, steam: Bool = false) -> PadMacSeats.Candidate {
        .init(key: key, profileID: profile, steamDriver: steam)
    }
    private let everyProfile: (String) -> Bool = { _ in true }

    /// Off (the default), nothing changes: no controller runs a profile of its own beside the one in use.
    func testOffByDefaultChangesNothing() {
        XCTAssertEqual(PadMacSeats.plan(enabled: false, active: true, mainKey: "a", candidates: [c("a", "pa"), c("b", "pb")], usable: everyProfile), [:])
    }

    /// Only where a controller's own profile applies (not a game, stream, Everywhere or app rule).
    func testOnlyWhereOwnProfilesApply() {
        XCTAssertEqual(PadMacSeats.plan(enabled: true, active: false, mainKey: "a", candidates: [c("a", "pa"), c("b", "pb")], usable: everyProfile), [:])
    }

    /// The controller in use keeps the main remapper; every other one with its own profile runs it too.
    func testOthersWithTheirOwnProfileRunIt() {
        let plan = PadMacSeats.plan(enabled: true, active: true, mainKey: "a",
                                    candidates: [c("a", "pa"), c("b", "pb"), c("c", "pc"), c("d", nil)], usable: everyProfile)
        XCTAssertEqual(plan, ["b": "pb", "c": "pc"])
    }

    /// Two controllers may share one profile and still run it separately.
    func testSameProfileTwiceRunsTwice() {
        XCTAssertEqual(PadMacSeats.plan(enabled: true, active: true, mainKey: "a", candidates: [c("a", "p"), c("b", "p")], usable: everyProfile), ["b": "p"])
    }

    /// Left out, working as before: the Steam Controller read directly, a missing or unusable profile.
    func testLeftOut() {
        let plan = PadMacSeats.plan(enabled: true, active: true, mainKey: "a",
                                    candidates: [c("a", "pa"), c("steam", "pc", steam: true), c("gone", "deleted"), c("raw", "steamOnly")],
                                    usable: { $0 != "deleted" && $0 != "steamOnly" })
        XCTAssertEqual(plan, [:])
    }

    /// Slots (GitHub issue 18): a controller in Player 2's slot with its own profile runs it too, and with no
    /// controller on player 1 every one with its own profile does.
    func testEveryPlayerSlot() {
        XCTAssertEqual(PadMacSeats.plan(enabled: true, active: true, mainKey: "p1", candidates: [c("p1", "pa"), c("p2", "pb")], usable: everyProfile),
                       ["p2": "pb"])
        XCTAssertEqual(PadMacSeats.plan(enabled: true, active: true, mainKey: nil, candidates: [c("p2", "pb"), c("p3", "pc")], usable: everyProfile),
                       ["p2": "pb", "p3": "pc"])
    }

    /// The controller in use without a profile of its own (the Mac's profile, or none) still lets the others run theirs.
    func testMainWithoutOwnProfile() {
        XCTAssertEqual(PadMacSeats.plan(enabled: true, active: true, mainKey: "a", candidates: [c("a", nil), c("b", "pb")], usable: everyProfile), ["b": "pb"])
    }

    // MARK: The toolbar's profiles in use (GitHub issue 19)

    private let slots = ["a": 1, "b": 2, "c": 3]
    private func inUse(_ main: String?, _ mainKey: String?, _ running: [String: String]) -> [PadMacSeats.InUse] {
        PadMacSeats.inUse(mainID: main, mainKey: mainKey, running: running, slot: { self.slots[$0] ?? 1 })
    }

    /// Two profiles active (player 1's and player 2's own): the toolbar shows both, player 1's first.
    func testInUseShowsEveryActiveProfile() {
        XCTAssertEqual(inUse("wasd", "a", ["b": "gyro"]), [.init(id: "wasd", players: [1]), .init(id: "gyro", players: [2])])
    }

    /// Only the main profile: unchanged, one entry.
    func testInUseMainOnly() {
        XCTAssertEqual(inUse("wasd", "a", [:]), [.init(id: "wasd", players: [1])])
    }

    /// A profile shared by several controllers, or also the main one, appears once with all its players.
    func testInUseMergesSharedProfiles() {
        XCTAssertEqual(inUse("p", "a", ["b": "p", "c": "q"]), [.init(id: "p", players: [1, 2]), .init(id: "q", players: [3])])
        XCTAssertEqual(inUse(nil, nil, ["c": "x", "b": "x"]), [.init(id: "x", players: [2, 3])])
    }

    /// No main profile: the others still show, ordered by player.
    func testInUseWithoutMainOrdersByPlayer() {
        XCTAssertEqual(inUse(nil, "a", ["c": "z", "b": "y"]).map(\.id), ["y", "z"])
    }
}
