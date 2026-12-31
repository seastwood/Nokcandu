// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// Streams became an optional addon in 0.17.3: a fresh installation starts with the remapper only. People who already
/// stream keep it exactly as it was and see one notice saying they may turn it off in Settings › Addons. Nothing is
/// turned off, removed or rewritten for them (docs/optional-features.md).
public enum StreamsOptionalNotice {
    public static let shownKey = "streamsOptionalNoticeShown.v1"

    /// Once, to an installation made before 0.17.3 (welcome completed) that shows Streams now.
    public static func shouldShow(defaults: UserDefaults) -> Bool {
        guard !defaults.bool(forKey: shownKey), defaults.bool(forKey: AppFeatures.welcomeDoneKey) else { return false }
        return AppFeatures(defaults: defaults).contains(.streams)
    }

    public static func markShown(defaults: UserDefaults) { defaults.set(true, forKey: shownKey) }
}

/// Nokcandu-Launcher, the companion app for Windows games, as listed in Settings › Addons. It stays a separate app
/// (docs/plugin-architecture.md); Nokcandu only finds, opens or links to it. It was called Nokcanlaunch up to its 0.17.1 release; the
/// bundle identifier kept that name so installed copies, their launcher connection and settings carry over.
public enum CompanionLauncher {
    public static let name = "Nokcandu-Launcher"
    public static let bundleIdentifier = "io.github.seastwood.nokcanlaunch"
    public static let pageURL = GamesMovedNotice.launcherURL
}
