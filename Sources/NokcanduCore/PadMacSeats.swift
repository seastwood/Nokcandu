// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// On the Mac, with "Each controller uses its own profile at the same time" on: which connected controllers run
/// their own profile beside the one in use, each separately (its own keys, modifiers, layers and holds). Pure: the
/// app runs what this returns.
///
/// The controller in use keeps the main remapper, exactly as before. Every other controller that drives player 1
/// on the Mac and has a profile of its own gets one more. A controller left out (no own profile, set to another
/// player, a Steam Controller read directly) goes on working as it did.
public enum PadMacSeats {
    public struct Candidate: Equatable, Sendable {
        public let key: String
        /// Its own profile here (nil: none).
        public let profileID: String?
        /// Drives player 1 on the Mac (Auto or Player 1), and is a gamepad.
        public let drivesPlayerOne: Bool
        /// Read by Nokcandu's own Steam Controller driver, which only the main remapper reads.
        public let steamDriver: Bool
        public init(key: String, profileID: String?, drivesPlayerOne: Bool, steamDriver: Bool) {
            self.key = key; self.profileID = profileID; self.drivesPlayerOne = drivesPlayerOne; self.steamDriver = steamDriver
        }
    }

    /// Controller key → the profile it runs on its own. Empty while the setting is off, nothing applies (`active`
    /// false: a game, a stream, Everywhere, an app's own rule), or only one controller has a profile of its own.
    /// `usable`: whether a profile exists and can run on its own (not one that reads the Steam Controller directly).
    public static func plan(enabled: Bool, active: Bool, mainKey: String?, candidates: [Candidate],
                            usable: (String) -> Bool) -> [String: String] {
        guard enabled, active, let mainKey else { return [:] }
        var seats: [String: String] = [:]
        for c in candidates where c.key != mainKey && c.drivesPlayerOne && !c.steamDriver {
            guard let id = c.profileID, usable(id) else { continue }
            seats[c.key] = id
        }
        return seats
    }
}
