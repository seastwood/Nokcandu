import Foundation

/// Labels for the controller profile editor's picture (compact and schematic views): what a button does, short
/// enough to sit beside it in full. Modifiers are their Mac symbols with the side they're on (“L⌘+L⌥+E”, as the
/// keyboard's own legends), arrows are arrows and the few keys with a well-known symbol use it; every other key
/// keeps its name. The 3D overlay's button caps use `PadLabel`, which drops the side to fit a cap.
public enum PadEditorLabel {
    /// Modifiers and the keys with a symbol everyone reads (Mac key codes).
    static let symbols: [Int: String] = [
        56: "L⇧", 60: "R⇧", 59: "L⌃", 62: "R⌃", 58: "L⌥", 61: "R⌥", 55: "L⌘", 54: "R⌘", 63: "fn", 57: "⇪",
        36: "↩", 76: "⌤", 48: "⇥", 51: "⌫", 117: "⌦", 53: "Esc",
        123: "←", 124: "→", 125: "↓", 126: "↑", 116: "PgUp", 121: "PgDn",
    ]
    /// Shift, Control, Option, Command (either side) and fn: held with another key, written into it.
    static let modifierCodes: Set<Int> = [56, 60, 59, 62, 58, 61, 55, 54, 63]

    /// One key.
    public static func key(_ code: Int) -> String {
        if let s = symbols[code] { return s }
        let title = PadProfiles.keyTitle(code)
        if title.hasPrefix("Keypad ") { return "Num " + title.dropFirst("Keypad ".count) }
        return title.replacingOccurrences(of: "Left ", with: "L").replacingOccurrences(of: "Right ", with: "R")
    }

    /// A key held to change another (it joins the next key with “+”).
    public static func isModifier(_ o: PadProfiles.Output) -> Bool {
        if case .key(let k) = o { return modifierCodes.contains(k) }
        return false
    }

    /// Several outputs at once. A key combination is written in full however many modifiers it has
    /// (“L⌃+L⇧+Esc”); anything else shows its first two and how many more (“Gyro + LT +1”).
    /// `title` names one output (nil: it has none to show, “—”: it does nothing).
    public static func join(_ outputs: [PadProfiles.Output], title: (PadProfiles.Output) -> String?) -> String? {
        let named = outputs.compactMap { o in title(o).map { (o, $0) } }
        guard !named.isEmpty else { return nil }
        let shown = named.filter { $0.1 != "—" }
        if shown.isEmpty { return "—" }
        if shown.count > 1, shown.dropLast().allSatisfy({ isModifier($0.0) }) { return shown.map(\.1).joined(separator: "+") }
        let parts = shown.map(\.1)
        return parts.prefix(2).joined(separator: " + ") + (parts.count > 2 ? " +\(parts.count - 2)" : "")
    }
}
