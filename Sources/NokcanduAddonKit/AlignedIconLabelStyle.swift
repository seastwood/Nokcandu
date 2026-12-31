import SwiftUI

/// Icons in a fixed-width column so the titles line up, whatever each symbol's width. One line each: in a narrow
/// sidebar a long title ends in "…" rather than wrapping and making the footer taller.
public struct AlignedIconLabelStyle: LabelStyle {
    public init() {}
    public func makeBody(configuration: Configuration) -> some View {
        HStack(spacing: 6) {
            configuration.icon.frame(width: 18, alignment: .center)
            configuration.title.lineLimit(1).truncationMode(.tail)
        }
    }
}

