// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// Windows games moved out of Nokcandu into Nokcandu-Launcher in 0.17. People who used them see one notice saying so: their
/// game apps, saves and settings stay where they are, untouched, and keep working as Mac apps; Nokcandu-Launcher manages
/// them from now on. Nokcandu never deletes, moves or rewrites any of it.
public enum GamesMovedNotice {
    public static let shownKey = "gamesMovedNoticeShown.v1"
    public static let launcherURL = URL(string: "https://github.com/seastwood/Nokcandu-Launcher")!
    public static let guideURL = URL(string: "https://github.com/seastwood/Nokcandu/blob/main/docs/windows-games-moved.md")!

    /// Shown once, to an installation that had Games turned on or has game apps Nokcandu made.
    public static func shouldShow(defaults: UserDefaults, folders: [URL] = NokPaths.legacyGameAppsFolders,
                                  support: URL = NokPaths.support) -> Bool {
        guard !defaults.bool(forKey: shownKey) else { return false }
        if defaults.stringArray(forKey: AppFeatures.defaultsKey)?.contains("games") == true { return true }
        return hadGames(folders: folders, support: support)
    }

    /// Game apps in the standard folders, or the library records Nokcandu kept for games elsewhere.
    public static func hadGames(folders: [URL] = NokPaths.legacyGameAppsFolders, support: URL = NokPaths.support) -> Bool {
        let fm = FileManager.default
        for folder in folders {
            if let names = try? fm.contentsOfDirectory(atPath: folder.path), names.contains(where: { $0.hasSuffix(".app") }) { return true }
        }
        return ["Installs", "Runtimes", "game-folders.json"].contains { fm.fileExists(atPath: support.appendingPathComponent($0).path) }
    }

    public static func markShown(defaults: UserDefaults) { defaults.set(true, forKey: shownKey) }
}
