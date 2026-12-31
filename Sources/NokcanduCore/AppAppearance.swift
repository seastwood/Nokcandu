import Foundation

/// Settings › General › Appearance: whether Nokcandu follows the Mac's Light or Dark appearance (the default) or
/// keeps one of them. Stored as a string under `key`; an unset or unknown value means System, so nothing changes
/// for existing installs until the user picks one.
public enum AppAppearanceChoice: String, CaseIterable, Identifiable, Sendable {
    case system, light, dark

    public static let key = "appearance"
    public var id: String { rawValue }

    public var title: String {
        switch self {
        case .system: "System"
        case .light: "Light"
        case .dark: "Dark"
        }
    }

    /// The saved choice; System when nothing (or an unknown value) is saved.
    public static func saved(_ defaults: UserDefaults = .standard) -> AppAppearanceChoice {
        defaults.string(forKey: key).flatMap(AppAppearanceChoice.init(rawValue:)) ?? .system
    }
}
