// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import NokcanduCore

/// A display's variable refresh range, from its shortest and longest refresh intervals (NSScreen's
/// minimumRefreshInterval / maximumRefreshInterval). A fixed-rate display has the two equal: nil.
public struct StreamVariableRefresh: Equatable, Sendable {
    public var lowestHz: Double
    public var highestHz: Double
    public init?(minimumInterval: TimeInterval, maximumInterval: TimeInterval) {
        guard minimumInterval > 0, maximumInterval > 0, minimumInterval.isFinite, maximumInterval.isFinite,
              maximumInterval - minimumInterval > 0.0005 else { return nil }
        lowestHz = 1 / maximumInterval; highestHz = 1 / minimumInterval
    }
    public var title: String { "\(Int(lowestHz.rounded()))–\(Int(highestHz.rounded())) Hz" }
}
