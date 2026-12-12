// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// On the Mac, with "Each controller uses its own profile at the same time" on: which connected controllers run
/// their own profile beside the one in use, each separately (its own keys, modifiers, layers and holds). Pure: the
/// app runs what this returns.
///
/// The controller in use keeps the main remapper, exactly as before. Every other controller with a profile of its
/// own gets one more, whichever player slot it's in (GitHub issues 16 and 18). A controller left out (no own
/// profile, a Steam Controller read directly) goes on working as it did.
public enum PadMacSeats {
    public struct Candidate: Equatable, Sendable {
        public let key: String
        /// Its own profile here (nil: none).
        public let profileID: String?
        /// Read by Nokcandu's own Steam Controller driver, which only the main remapper reads.
        public let steamDriver: Bool
        public init(key: String, profileID: String?, steamDriver: Bool) {
            self.key = key; self.profileID = profileID; self.steamDriver = steamDriver
        }
    }

    /// Controller key → the profile it runs on its own. Empty while the setting is off or nothing applies (`active`
    /// false: a game, a stream, Everywhere, an app's own rule). `mainKey`: the controller in use (the main
    /// remapper's), nil when no controller drives player 1. `usable`: whether a profile exists and can run on its
    /// own (not one that reads the Steam Controller directly).
    public static func plan(enabled: Bool, active: Bool, mainKey: String?, candidates: [Candidate],
                            usable: (String) -> Bool) -> [String: String] {
        guard enabled, active else { return [:] }
        var seats: [String: String] = [:]
        for c in candidates where c.key != mainKey && !c.steamDriver {
            guard let id = c.profileID, usable(id) else { continue }
            seats[c.key] = id
        }
        return seats
    }
}
