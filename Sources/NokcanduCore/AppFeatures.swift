import Foundation

/// Built-in features share data and ship together. Visibility never owns or deletes their data. Remapping is the core
/// of Nokcandu; Streams is an optional addon (Settings › Addons), off on a fresh installation since 0.17.3.
public enum AppFeature: String, CaseIterable, Identifiable, Codable {
    /// In the order of the tabs: Nokcandu is a controller remapper first and a streaming client second. (Windows
    /// games moved to Nokcandu-Launcher in 0.17; an old "games" value in the saved preference is ignored.)
    case profiles, streams
    public var id: String { rawValue }
    public var title: String {
        switch self { case .profiles: return "Remapping"; case .streams: return "Streaming" }
    }
    public var symbol: String {
        switch self { case .profiles: return "gamecontroller"; case .streams: return "moon.fill" }
    }
    public var detail: String {
        switch self {
        case .profiles: return "Create controller and gyro profiles for apps, games and streams."
        case .streams: return "Optional. Play remotely from a PC running Sunshine, Apollo or GameStream, or from a PlayStation on your home network."
        }
    }
}

public struct AppFeatures: Equatable {
    /// A fresh installation starts with the remapper only; Streams is turned on in the welcome or Settings › Addons.
    public static let freshInstall: Set<AppFeature> = [.profiles]
    /// What an installation made before 0.17.3 shows when it never saved a choice: every feature, as it always did.
    public static let existingInstall: Set<AppFeature> = Set(AppFeature.allCases)
    /// Set once the first-run welcome has been completed; its absence marks a fresh installation.
    public static let welcomeDoneKey = "welcomeDone"
    public static let defaultsKey = "enabledFeatures.v1"
    /// Remapping is Nokcandu's identity and can't be turned off: it is always part of the set, whatever is passed in or
    /// was saved by an earlier version (which allowed hiding it).
    public var enabled: Set<AppFeature> { didSet { enabled.insert(.profiles) } }
    public init(enabled: Set<AppFeature> = Set(AppFeature.allCases)) { self.enabled = enabled.union([.profiles]) }
    /// Saved streaming hosts (streams.json, the same file as `StreamLibrary.file`). Versions before 0.14.5 showed the
    /// welcome only to an empty library, so an installation that streams may never have completed it.
    public static func hasStreamsData(support: URL = NokPaths.support) -> Bool {
        FileManager.default.fileExists(atPath: support.appendingPathComponent("streams.json").path)
    }
    public init(defaults: UserDefaults) { self.init(defaults: defaults, hasStreamsData: { Self.hasStreamsData() }) }
    public init(defaults: UserDefaults, hasStreamsData: () -> Bool) {
        // An absent preference means the remapper only on a fresh installation, and every feature on an existing one
        // (welcome completed, or saved streaming hosts), so nobody who streams loses the Streams tab by updating. An empty array means all
        // hidden (Streams; Remapping always stays). Unknown values (such as "games", saved before Windows games moved to Nokcandu-Launcher) are skipped; a
        // list of nothing but unknown values (someone who showed only Windows games) shows every feature rather than
        // an empty window.
        if let values = defaults.stringArray(forKey: Self.defaultsKey) {
            let known = Set(values.compactMap(AppFeature.init(rawValue:)))
            enabled = (known.isEmpty && !values.isEmpty ? Self.existingInstall : known).union([.profiles])
        } else {
            enabled = defaults.bool(forKey: Self.welcomeDoneKey) || hasStreamsData() ? Self.existingInstall : Self.freshInstall
        }
    }
    public func contains(_ feature: AppFeature) -> Bool { enabled.contains(feature) }
    public var visible: [AppFeature] { AppFeature.allCases.filter(contains) }
    public func selection(_ requested: AppFeature) -> AppFeature? { contains(requested) ? requested : visible.first }
    /// Hiding the editor doesn't change the profile of an ongoing stream.
    public func allowsProfile(inStream: Bool) -> Bool { contains(.profiles) || inStream }
    public func ownsControllersInBackground(exclusivePreference: Bool) -> Bool { contains(.profiles) && exclusivePreference }
    public func save(to defaults: UserDefaults) { defaults.set(visible.map(\.rawValue), forKey: Self.defaultsKey) }
    public static var current: Self { Self(defaults: .standard) }
}
