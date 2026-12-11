import SwiftUI

/// Keep sidebar actions outside the list's scrolling/drawing area on every supported macOS.
struct SidebarFooter<Footer: View>: ViewModifier {
    let footer: Footer
    init(@ViewBuilder footer: () -> Footer) { self.footer = footer() }
    func body(content: Content) -> some View {
        VStack(spacing: 0) {
            // No ideal height of its own: the list fills whatever the footer leaves, and a long list (or a third
            // footer button) never makes the sidebar ask for more height than the window has.
            content.frame(minHeight: 0, idealHeight: 0, maxHeight: .infinity).clipped()
            Divider()
            footer.fixedSize(horizontal: false, vertical: true)
        }
    }
}
