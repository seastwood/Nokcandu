import Foundation

public enum PadNotificationPreferences {
    public static let gyroKey = "padGyroSwitchNotifications"
    public static func gyroSwitches(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: gyroKey) as? Bool ?? true
    }
    public static func setGyroSwitches(_ enabled: Bool, defaults: UserDefaults = .standard) {
        defaults.set(enabled, forKey: gyroKey)
    }
    /// "Per-profile notification settings": off, every profile follows the global note settings; on, a profile's own
    /// layer and gyro note switches apply. Unset: on only when a profile already has its own switch (saved before this
    /// setting existed), so nobody's earlier choice stops working.
    public static let perProfileKey = "padNotesPerProfile"
    public static func perProfile(profilesHaveOwn: Bool, _ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: perProfileKey) as? Bool ?? profilesHaveOwn
    }
    public static func setPerProfile(_ on: Bool, defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: perProfileKey)
    }
    /// Whether a note shows: a profile's own switch (nil = shown) counts only with per-profile settings on.
    public static func profileAllows(_ own: Bool?, perProfile: Bool) -> Bool { perProfile ? (own ?? true) : true }
    public static func shouldShowGyro(_ defaults: UserDefaults = .standard) -> Bool {
        !defaults.bool(forKey: "padHUDOff") && gyroSwitches(defaults)
    }

    /// Nokcandu's notes and notifications wait while a game or stream is in front (on unless turned off): anything
    /// appearing over a full-screen game or stream makes macOS compose the screen again, which adds delay.
    public static let holdKey = "holdNotificationsWhilePlaying"
    public static func holdWhilePlaying(_ defaults: UserDefaults = .standard) -> Bool {
        defaults.object(forKey: holdKey) as? Bool ?? true
    }
    public static func setHoldWhilePlaying(_ on: Bool, defaults: UserDefaults = .standard) {
        defaults.set(on, forKey: holdKey)
    }
}

/// Notifications held while playing, shown when you stop: the latest few, without repeats.
public struct HeldNotifications<Note: Equatable> {
    public private(set) var notes: [Note] = []
    public let limit: Int
    public init(limit: Int = 5) { self.limit = limit }
    public mutating func hold(_ note: Note) {
        notes.removeAll { $0 == note }
        notes.append(note)
        if notes.count > limit { notes.removeFirst(notes.count - limit) }
    }
    public mutating func release() -> [Note] { defer { notes = [] }; return notes }
}

/// Where Nokcandu's on-screen notes (layer, gyro, routines…) appear. One choice for every note, in a window over the
/// desktop or a game and in the picture of a full-screen stream, so both places use `frame`.
public enum PadNotePosition: String, CaseIterable, Sendable {
    case topCenter, topLeft, topRight, middleCenter, bottomCenter, bottomLeft, bottomRight

    public static let key = "padHUDPosition"
    public static let standard = PadNotePosition.bottomCenter
    public static func current(_ defaults: UserDefaults = .standard) -> PadNotePosition {
        defaults.string(forKey: key).flatMap(PadNotePosition.init(rawValue:)) ?? standard
    }
    public static func set(_ position: PadNotePosition, defaults: UserDefaults = .standard) {
        defaults.set(position.rawValue, forKey: key)
    }

    public var title: String {
        switch self {
        case .topCenter: "Top centre (below the notch)"
        case .topLeft: "Top left"
        case .topRight: "Top right"
        case .middleCenter: "Middle centre"
        case .bottomCenter: "Bottom centre"
        case .bottomLeft: "Bottom left"
        case .bottomRight: "Bottom right"
        }
    }

    /// Distances from the edges: the bottom keeps the original 90 points; the top and sides are closer.
    public static let bottomMargin: CGFloat = 90, topMargin: CGFloat = 24, sideMargin: CGFloat = 24

    /// The note's frame in macOS screen coordinates (origin at the bottom left, y up). `visible` is where it may go
    /// (a screen's visible frame, or the whole screen under a full-screen stream); its top is kept below the notch
    /// (`screen`'s top minus `safeTop`, the screen's top safe-area inset). A note larger than the area is centred.
    public func frame(size: CGSize, visible: CGRect, screen: CGRect, safeTop: CGFloat) -> CGRect {
        let top = min(visible.maxY, screen.maxY - max(0, safeTop))
        let area = CGRect(x: visible.minX, y: visible.minY, width: visible.width, height: max(0, top - visible.minY))
        let x: CGFloat, y: CGFloat
        switch self {
        case .topLeft, .bottomLeft: x = area.minX + Self.sideMargin
        case .topRight, .bottomRight: x = area.maxX - Self.sideMargin - size.width
        case .topCenter, .middleCenter, .bottomCenter: x = area.midX - size.width / 2
        }
        switch self {
        case .topCenter, .topLeft, .topRight: y = area.maxY - Self.topMargin - size.height
        case .middleCenter: y = area.midY - size.height / 2
        case .bottomCenter, .bottomLeft, .bottomRight: y = area.minY + Self.bottomMargin
        }
        // Kept on the area when it fits; centred on it when it doesn't.
        let cx = size.width > area.width ? area.midX - size.width / 2 : min(max(x, area.minX), area.maxX - size.width)
        let cy = size.height > area.height ? area.midY - size.height / 2 : min(max(y, area.minY), area.maxY - size.height)
        return CGRect(x: cx, y: cy, width: size.width, height: size.height)
    }

    /// The same frame for drawing into a full-screen stream, in points from the top left of the stream's window
    /// (`window`, in screen coordinates). macOS's full screen keeps a window below the notch on a notched Mac, while
    /// a window covering the whole screen reaches into it: the notch is only avoided where the window reaches it.
    public func streamFrame(size: CGSize, window: CGRect, screen: CGRect, safeTop: CGFloat) -> CGRect {
        let r = frame(size: size, visible: window, screen: screen, safeTop: safeTop)
        return CGRect(x: r.minX - window.minX, y: window.maxY - r.maxY, width: r.width, height: r.height)
    }
}
