import AppKit
import NokcanduCore

/// Applies Settings › General › Appearance to the whole app through `NSApp.appearance`, so every window, sheet,
/// menu and popover follows it. Surfaces that are dark on purpose (the stream window's video and status, the
/// controller overlay and the on-screen notes) set their own colours and stay dark in either choice.
@MainActor enum AppAppearance {
    static func apply(_ choice: AppAppearanceChoice = .saved()) {
        switch choice {
        case .system: NSApp.appearance = nil
        case .light: NSApp.appearance = NSAppearance(named: .aqua)
        case .dark: NSApp.appearance = NSAppearance(named: .darkAqua)
        }
    }

    static func set(_ choice: AppAppearanceChoice) {
        if choice == .system { UserDefaults.standard.removeObject(forKey: AppAppearanceChoice.key) }
        else { UserDefaults.standard.set(choice.rawValue, forKey: AppAppearanceChoice.key) }
        apply(choice)
    }
}
