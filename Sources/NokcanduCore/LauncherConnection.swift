// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// Nokcandu's connection to a game launcher that runs Windows games with Nokcandu's helper inside them: Nokcandu-Launcher,
/// and the game apps Nokcandu 0.16 and earlier made. Nokcandu itself installs, launches and changes no games; it only
/// recognises such a game when it comes to the front and talks to the helper the way the helper expects. Everything
/// here is optional: with no launcher on the Mac, none of it runs. The protocol is in docs/launcher-connection.md.
///
/// What Nokcandu publishes (in its Application Support folder, for every helper to read):
/// - `controller-profiles-off`: all profiles are off.
/// - `controller-profiles-everywhere` and `.map`: the profile used everywhere and its compiled text.
/// - `controller-calibrate`: touched to calibrate the gyro.
/// - `controller-players`: which player each controller is.
///
/// What the helper offers (beside the game, in the game app's `Contents/SharedSupport/nokcandu`, and in Nokcandu's
/// private socket folder): a socket for keys and mouse while the game is in front, `pad-feed` (a socket for a
/// controller Nokcandu reads itself), `pad-active` (the game is running a profile of its own) and
/// `pad-players-seen` (the player each controller became).
public enum LauncherConnection {
    /// A launcher's game in front.
    public struct Game: Equatable, Sendable {
        /// The game's name (its program's app name).
        public var name: String
        /// The game app's Contents folder, where the helper keeps its files (`SharedSupport/nokcandu`).
        public var contents: URL
        public init(name: String, contents: URL) { self.name = name; self.contents = contents }
        /// The helper's folder beside the game.
        public var helperFolder: URL { contents.appendingPathComponent("SharedSupport/nokcandu", isDirectory: true) }
    }

    /// The helper library's name, which marks a game app set up for the connection.
    public static let helperName = "nokcandu-rawmouse.dylib"

    /// The launcher game a running app belongs to: a program inside a game app (…/SharedSupport/GameApp/<Game>.app)
    /// or a game app itself, either carrying the helper. Nil for every other app. Reads at most one file's existence.
    public static func game(appURL: URL?) -> Game? {
        guard let url = appURL?.resolvingSymlinksInPath().standardizedFileURL, url.pathExtension.lowercased() == "app" else { return nil }
        let name = url.deletingPathExtension().lastPathComponent
        let contents = (PadApplicationTarget.helperHost(url) ?? url).appendingPathComponent("Contents", isDirectory: true)
        let game = Game(name: name, contents: contents)
        return FileManager.default.fileExists(atPath: game.helperFolder.appendingPathComponent(helperName).path) ? game : nil
    }

    /// The game in front runs a profile of its own inside it (its process wrote `pad-active`), so Nokcandu leaves
    /// the controller to it.
    public static func runsOwnProfile(_ game: Game, pid: Int32) -> Bool {
        guard let text = try? String(contentsOf: game.helperFolder.appendingPathComponent("pad-active"), encoding: .utf8),
              let written = Int32(text.split(separator: "\n").first ?? "") else { return false }
        return written > 0 && written == pid
    }

    /// The players the game's helper reported for each controller (empty: none, or its process is gone).
    public static func playersSeen(_ game: Game) -> [String: Int] {
        guard let t = try? String(contentsOf: game.helperFolder.appendingPathComponent("pad-players-seen"), encoding: .utf8),
              let pid = ControllerRoster.seenProcess(t), kill(pid_t(pid), 0) == 0 else { return [:] }
        return ControllerRoster.parseSeen(t)
    }

    // MARK: What Nokcandu publishes

    public static var profilesOffFile: URL { NokPaths.support.appendingPathComponent("controller-profiles-off") }
    public static var calibrateFile: URL { NokPaths.support.appendingPathComponent("controller-calibrate") }
}
