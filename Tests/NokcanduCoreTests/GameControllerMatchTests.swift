import XCTest
@testable import NokcanduCore

/// GitHub issue 22: an 8BitDo controller in Switch mode (a "Pro Controller" to macOS) running its own profile beside
/// a DualShock 4 also typed the DualShock 4's keys: its GameController input wasn't put down to its device, and input
/// from a controller Nokcandu didn't list went to player 1's profile.
final class GameControllerMatchTests: XCTestCase {
    private let ds4 = GameControllerMatch.Device(id: 1, name: "Wireless Controller", vendorID: 0x054C, productID: 0x09CC, owned: false)
    private let pro = GameControllerMatch.Device(id: 2, name: "Pro Controller", vendorID: 0x057E, productID: 0x2009, owned: false)
    private func taken(_ d: GameControllerMatch.Device) -> GameControllerMatch.Device {
        .init(id: d.id, name: d.name, vendorID: d.vendorID, productID: d.productID, owned: true)
    }
    private let gcDS4 = GameControllerMatch.Controller(name: "Wireless Controller", category: "DualShock 4")

    func testByNameAsBefore() {
        let gcPro = GameControllerMatch.Controller(name: "Pro Controller", category: "Switch Pro Controller")
        XCTAssertEqual(GameControllerMatch.match(0, of: [gcDS4, gcPro], devices: [ds4, pro]), .device(1))
        XCTAssertEqual(GameControllerMatch.match(1, of: [gcDS4, gcPro], devices: [ds4, pro]), .device(2))
    }

    /// The names differ (a controller presenting itself as a Switch Pro): matched by its kind.
    func testByKindWhenNamesDiffer() {
        let gc = GameControllerMatch.Controller(name: "8BitDo Micro", category: "Switch Pro Controller")
        XCTAssertEqual(GameControllerMatch.match(1, of: [gcDS4, gc], devices: [ds4, pro]), .device(2))
    }

    /// The copy of a controller Nokcandu has taken over is recognised by its device, even when macOS names its
    /// category differently from the taken kind's: it used to be "unlisted" and go to player 1's profile.
    func testCopyOfTakenControllerIsRecognised() {
        let byName = GameControllerMatch.Controller(name: "Pro Controller", category: "Some Other Category")
        XCTAssertEqual(GameControllerMatch.match(1, of: [gcDS4, byName], devices: [ds4, taken(pro)]), .takenCopy)
        let byKind = GameControllerMatch.Controller(name: "8BitDo Micro", category: "Switch Pro Controller")
        XCTAssertEqual(GameControllerMatch.match(1, of: [gcDS4, byKind], devices: [ds4, taken(pro)]), .takenCopy)
    }

    /// One of two identical controllers taken, the other left to macOS (set to another player): the copy that's
    /// left is the one not taken, as before.
    func testIdenticalOneTaken() {
        let pro2 = GameControllerMatch.Device(id: 3, name: "Pro Controller", vendorID: 0x057E, productID: 0x2009, owned: false)
        let gcPro = GameControllerMatch.Controller(name: "Pro Controller", category: "Switch Pro Controller")
        XCTAssertEqual(GameControllerMatch.match(0, of: [gcPro], devices: [taken(pro), pro2]), .device(3))
    }

    /// Both copies present (the taken one's and the one left to macOS): neither is guessed; a press tells them apart.
    func testIdenticalOneTakenBothCopies() {
        let pro2 = GameControllerMatch.Device(id: 3, name: "Pro Controller", vendorID: 0x057E, productID: 0x2009, owned: false)
        let a = GameControllerMatch.Controller(name: "Pro Controller", category: "Switch Pro Controller")
        let b = GameControllerMatch.Controller(name: "Pro Controller", category: "Switch Pro Controller", link: 3)
        XCTAssertEqual(GameControllerMatch.match(0, of: [a, a], devices: [taken(pro), pro2]), .unknown)
        XCTAssertEqual(GameControllerMatch.match(1, of: [a, b], devices: [taken(pro), pro2]), .device(3))
    }

    /// Identical controllers are still told apart only by a press (the link), never guessed.
    func testTwinsNeedTheirLink() {
        let pro2 = GameControllerMatch.Device(id: 3, name: "Pro Controller", vendorID: 0x057E, productID: 0x2009, owned: false)
        let a = GameControllerMatch.Controller(name: "Pro Controller", category: "Switch Pro Controller")
        let b = GameControllerMatch.Controller(name: "Pro Controller", category: "Switch Pro Controller", link: 3)
        XCTAssertEqual(GameControllerMatch.match(0, of: [a, b], devices: [pro, pro2]), .unknown)
        XCTAssertEqual(GameControllerMatch.match(1, of: [a, b], devices: [pro, pro2]), .device(3))
    }

    /// By elimination: one controller and one device left over, names and kinds unknown.
    func testByElimination() {
        let other = GameControllerMatch.Device(id: 4, name: "USB Gamepad", vendorID: 0x2DC8, productID: 0x9020, owned: false)
        let gc = GameControllerMatch.Controller(name: "8BitDo Micro gamepad", category: "Gamepad")
        XCTAssertEqual(GameControllerMatch.match(1, of: [gcDS4, gc], devices: [ds4, other]), .device(4))
        // Not a device another driver of Nokcandu's reads, a taken one, or one of two left over.
        let mapped = GameControllerMatch.Device(id: 4, name: "USB Gamepad", vendorID: 0x2DC8, productID: 0x9020, owned: false, ownDriver: true)
        XCTAssertEqual(GameControllerMatch.match(1, of: [gcDS4, gc], devices: [ds4, mapped]), .unknown)
        let fifth = GameControllerMatch.Device(id: 5, name: "Joystick", vendorID: 1, productID: 1, owned: false)
        XCTAssertEqual(GameControllerMatch.match(1, of: [gcDS4, gc], devices: [ds4, other, fifth]), .unknown)
    }
}

/// GitHub issue 22: an 8BitDo set to Player 2 with no profile, not told apart from the DualShock 4 in use, typed the
/// DualShock 4 profile's keys. Unknown input is held back only when another controller is kept apart.
final class UnidentifiedInputTests: XCTestCase {
    private func other(_ key: String, own: Bool = false, player: Int? = nil) -> UnidentifiedInput.Other {
        .init(key: key, runsOwnProfile: own, player: player)
    }

    func testHeldBackBesideAControllerOnAnotherPlayer() {
        XCTAssertTrue(UnidentifiedInput.holdsBack(streaming: false, controllerInUse: "ds4", inUseHasIdentifiedInput: true,
                                                  connected: [other("ds4", player: 1), other("8bitdo", player: 2)]))
    }
    func testHeldBackBesideAControllerRunningItsOwnProfile() {
        XCTAssertTrue(UnidentifiedInput.holdsBack(streaming: false, controllerInUse: "ds4", inUseHasIdentifiedInput: true,
                                                  connected: [other("ds4"), other("8bitdo", own: true)]))
    }
    /// Every controller on player 1: unknown input drives player 1's profile as before.
    func testEveryControllerOnPlayerOneAsBefore() {
        XCTAssertFalse(UnidentifiedInput.holdsBack(streaming: false, controllerInUse: "ds4", inUseHasIdentifiedInput: true,
                                                   connected: [other("ds4"), other("8bitdo", player: 1)]))
    }
    /// The controller in use not identified yet (the unknown input may be its own), or a stream: never held back.
    func testNeverSilencesTheControllerInUseOrAStream() {
        let both = [other("ds4"), other("8bitdo", player: 2)]
        XCTAssertFalse(UnidentifiedInput.holdsBack(streaming: false, controllerInUse: "ds4", inUseHasIdentifiedInput: false, connected: both))
        XCTAssertFalse(UnidentifiedInput.holdsBack(streaming: false, controllerInUse: nil, inUseHasIdentifiedInput: false, connected: both))
        XCTAssertFalse(UnidentifiedInput.holdsBack(streaming: true, controllerInUse: "ds4", inUseHasIdentifiedInput: true, connected: both))
    }
    /// The controller in use set to another player itself doesn't count as "kept apart".
    func testControllerInUseIsNotTheOther() {
        XCTAssertFalse(UnidentifiedInput.holdsBack(streaming: false, controllerInUse: "ds4", inUseHasIdentifiedInput: true,
                                                   connected: [other("ds4", own: true)]))
    }
}
