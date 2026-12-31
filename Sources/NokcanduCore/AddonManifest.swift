// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// What an addon bundle's Info.plist records about the app it was built with (docs/plugin-architecture.md, section 6).
/// An addon is built from the same commit as the app; one from another version could expect other types in the
/// shared library, so the loader refuses it.
public enum AddonManifest {
    /// Info.plist keys build-app.sh writes into an addon: the app's CFBundleShortVersionString and CFBundleVersion.
    public static let appVersionKey = "NokcanduAppVersion"
    public static let appBuildKey = "NokcanduAppBuild"

    /// Nil when the addon (its Info.plist, `addon`) was built for the app with Info.plist `app`; otherwise why not.
    public static func mismatch(addon: [String: Any], app: [String: Any], name: String) -> String? {
        let want = (app["CFBundleShortVersionString"] as? String, app["CFBundleVersion"] as? String)
        let have = (addon[appVersionKey] as? String, addon[appBuildKey] as? String)
        if have.0 != nil, have.1 != nil, have == want { return nil }
        return "\(name) was made for Nokcandu \(have.0 ?? "?") (\(have.1 ?? "?")), not \(want.0 ?? "?") (\(want.1 ?? "?")), so it wasn't loaded. Reinstall Nokcandu."
    }
}
