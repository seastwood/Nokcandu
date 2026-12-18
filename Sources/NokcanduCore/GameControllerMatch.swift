// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// Which connected HID device a GameController controller is. macOS's GameController framework gives no device id,
/// so a controller is matched by what both sides show: its name first, then (for macOS's own controller kinds, whose
/// GameController name can differ from the device's, as with controllers that present themselves as a Switch Pro)
/// its product category, then by elimination when exactly one controller and one device are left over.
///
/// A controller whose only matching devices are ones Nokcandu has taken from macOS (ControllerTakeover) is a copy
/// of a controller read from its own reports: its input must be ignored, never sent to a profile. An unmatched
/// copy used to count as "a controller Nokcandu doesn't list", which went into player 1's profile, so a controller
/// running its own profile beside it also typed player 1's keys (GitHub issue 22).
public enum GameControllerMatch {
    public struct Device: Equatable, Sendable {
        public let id: UInt64
        public let name: String
        public let vendorID: Int, productID: Int
        /// Taken from macOS: read from its own reports, under the source "owned:<id>".
        public let owned: Bool
        /// Read by one of Nokcandu's own drivers (community mapping, report driver): not a GameController controller.
        public let ownDriver: Bool
        public init(id: UInt64, name: String, vendorID: Int, productID: Int, owned: Bool, ownDriver: Bool = false) {
            self.id = id; self.name = name; self.vendorID = vendorID; self.productID = productID
            self.owned = owned; self.ownDriver = ownDriver
        }
    }
    public struct Controller: Equatable, Sendable {
        public let name: String?
        public let category: String?
        /// The device it was seen to move with, when identical ones had to be told apart by a press.
        public let link: UInt64?
        public init(name: String?, category: String?, link: UInt64? = nil) {
            self.name = name; self.category = category; self.link = link
        }
    }
    public enum Result: Equatable, Sendable {
        case device(UInt64)
        /// The GameController copy of a controller Nokcandu reads itself: ignore its input.
        case takenCopy
        /// Not known yet (identical controllers not told apart, or nothing matches).
        case unknown
    }

    /// The device controller `index` of `controllers` is, among `devices`.
    public static func match(_ index: Int, of controllers: [Controller], devices: [Device]) -> Result {
        guard controllers.indices.contains(index) else { return .unknown }
        let direct = controllers.map { direct($0, devices, among: controllers) }
        if case .device = direct[index] { return direct[index] }
        if direct[index] == .takenCopy { return .takenCopy }
        // By elimination: one controller unmatched and one device left that nothing else reads.
        let unmatched = controllers.indices.filter { direct[$0] == .unknown && !hasCandidates(controllers[$0], devices) }
        guard unmatched == [index] else { return .unknown }
        var used = Set<UInt64>()
        for r in direct { if case .device(let id) = r { used.insert(id) } }
        let named = Set(controllers.compactMap(\.name))
        let left = devices.filter { !$0.owned && !$0.ownDriver && !used.contains($0.id) && !named.contains($0.name) }
        return left.count == 1 ? .device(left[0].id) : .unknown
    }

    /// By name, or failing that by kind (product category): a device of its own, a taken copy, or unknown.
    /// More controllers than free devices of a name or kind (a taken one's copy beside one left to macOS): which is
    /// which is known only from a press (the link).
    static func direct(_ c: Controller, _ devices: [Device], among all: [Controller]) -> Result {
        let groups: [([Device], Int)] = [
            (byName(c, devices), all.filter { $0.name == c.name }.count),
            (byKind(c, devices), all.filter { $0.category == c.category }.count),
        ]
        for (candidates, sharing) in groups where !candidates.isEmpty {
            let free = candidates.filter { !$0.owned }
            if free.isEmpty { return .takenCopy }
            if let l = c.link, free.contains(where: { $0.id == l }) { return .device(l) }
            if free.count == 1, sharing <= 1 { return .device(free[0].id) }
            return .unknown
        }
        return .unknown
    }
    private static func hasCandidates(_ c: Controller, _ devices: [Device]) -> Bool {
        !byName(c, devices).isEmpty || !byKind(c, devices).isEmpty
    }
    private static func byName(_ c: Controller, _ devices: [Device]) -> [Device] {
        guard let n = c.name, !n.isEmpty else { return [] }
        return devices.filter { $0.name == n }
    }
    private static func byKind(_ c: Controller, _ devices: [Device]) -> [Device] {
        guard let cat = c.category, !cat.isEmpty else { return [] }
        return devices.filter { d in
            TakeoverPad.find(vendor: d.vendorID, product: d.productID)?.gameControllerCategories.contains(cat) ?? false
        }
    }
}

/// Whether input from a source Nokcandu can't put down to a listed controller is held back from player 1's profile
/// (GitHub issue 22). It is when another controller must stay apart from that profile (running its own profile, or
/// set to another player) and the controller in use already has identified input: the unknown input is then a copy
/// of a controller read another way, or that other controller not yet told apart, and sending it to player 1's
/// profile typed player 1's keys for it. With every controller on player 1 it goes to player 1's profile as before.
public enum UnidentifiedInput {
    public struct Other: Equatable, Sendable {
        public let key: String
        public let runsOwnProfile: Bool
        /// The player it's set to (nil: Auto).
        public let player: Int?
        public init(key: String, runsOwnProfile: Bool, player: Int?) {
            self.key = key; self.runsOwnProfile = runsOwnProfile; self.player = player
        }
    }
    public static func holdsBack(streaming: Bool, controllerInUse: String?, inUseHasIdentifiedInput: Bool, connected: [Other]) -> Bool {
        guard !streaming, let main = controllerInUse, inUseHasIdentifiedInput else { return false }
        return connected.contains { $0.key != main && ($0.runsOwnProfile || ($0.player ?? 1) > 1) }
    }
}
