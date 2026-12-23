import Foundation

/// Built-in features share data and ship together. Visibility never owns or deletes their data.
public enum AppFeature: String, CaseIterable, Identifiable, Codable {
    /// In the order of the tabs: Nokcandu is a controller remapper first and a streaming client second. (Windows
    /// games moved to Nokcanlaunch in 0.17; an old "games" value in the saved preference is ignored.)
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
        case .streams: return "Play remotely from a PC running Sunshine, Apollo or GameStream."
        }
    }
}

public struct AppFeatures: Equatable {
    /// A fresh installation starts with every feature.
    public static let freshInstall: Set<AppFeature> = Set(AppFeature.allCases)
    public static let defaultsKey = "enabledFeatures.v1"
    public var enabled: Set<AppFeature>
    public init(enabled: Set<AppFeature> = Set(AppFeature.allCases)) { self.enabled = enabled }
    public init(defaults: UserDefaults) {
        // An absent preference shows every feature. An empty array means all hidden. Unknown values (such as
        // "games", saved before Windows games moved to Nokcanlaunch) are skipped; a list of nothing but unknown
        // values (someone who showed only Windows games) shows every feature rather than an empty window.
        if let values = defaults.stringArray(forKey: Self.defaultsKey) {
            let known = Set(values.compactMap(AppFeature.init(rawValue:)))
            enabled = known.isEmpty && !values.isEmpty ? Self.freshInstall : known
        } else { enabled = Self.freshInstall }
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
