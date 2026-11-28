// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// Keeps a log readable: the same line again within `window` seconds is counted instead of written; the count is
/// written before the next different line, or with the line itself once the window has passed.
public struct RepeatFilter {
    public let window: Double
    private var last: String?, since = 0.0, skipped = 0
    public init(window: Double = 60) { self.window = window }

    /// The lines to write for this one (none, while it repeats).
    public mutating func lines(for line: String, at now: Double) -> [String] {
        if line == last, now - since < window { skipped += 1; return [] }
        var out: [String] = []
        if skipped > 0 { out.append("(the line before repeated \(skipped) more time\(skipped == 1 ? "" : "s"))") }
        out.append(line)
        last = line; since = now; skipped = 0
        return out
    }
}
