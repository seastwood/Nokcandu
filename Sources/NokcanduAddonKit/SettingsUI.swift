import SwiftUI

// Uniform settings layout. Every setting is one row: its name (with an (i) button when there's more to say) on
// the left, its control on the right. Explanations live in the (i) popovers; only things the user must notice
// (warnings, why something is unavailable, live status) stay visible as notes.

/// (i) button: the explanation behind a setting, in a popover.
public struct InfoButton: View {
    let text: String
    @State private var shown = false
    public init(_ text: String) { self.text = text }

    public var body: some View {
        Button { shown.toggle() } label: {
            Image(systemName: "info.circle").foregroundStyle(.secondary)
        }
        .buttonStyle(.borderless)
        .help("More about this")
        .accessibilityLabel("More about this")
        .popover(isPresented: $shown, arrowEdge: .bottom) {
            Text(text)
                .font(.callout)
                .frame(width: 340, alignment: .leading)
                .fixedSize(horizontal: false, vertical: true)
                .padding(14)
                .textSelection(.enabled)
        }
    }
}

/// Standard width for pickers and menus in a setting row, so controls line up down the page.
public let settingControlWidth: CGFloat = 220

public extension View {
    /// Native menu pickers can hug their text instead of filling the proposed width.
    /// Anchor that intrinsic control at the row's trailing edge, not the slot's center.
    func settingControl() -> some View {
        frame(width: settingControlWidth, alignment: .trailing)
    }
}

private struct PendingControlTitlesKey: EnvironmentKey {
    static let defaultValue = Set<String>()
}
public extension EnvironmentValues {
    var pendingControlTitles: Set<String> {
        get { self[PendingControlTitlesKey.self] }
        set { self[PendingControlTitlesKey.self] = newValue }
    }
}
private struct AppliedControlTitlesKey: EnvironmentKey { static let defaultValue = Set<String>() }
private struct PendingControlHelpKey: EnvironmentKey { static let defaultValue: String? = nil }
public extension EnvironmentValues {
    /// Settings (by lowercased name) that have just taken effect: marked "Applied" for a moment.
    var appliedControlTitles: Set<String> {
        get { self[AppliedControlTitlesKey.self] }
        set { self[AppliedControlTitlesKey.self] = newValue }
    }
    /// What "Pending" means on this page (the default is a game's settings waiting for its environment).
    var pendingControlHelp: String? {
        get { self[PendingControlHelpKey.self] }
        set { self[PendingControlHelpKey.self] = newValue }
    }
}
public struct PendingSettingBadge: View {
    @Environment(\.pendingControlTitles) private var pending
    @Environment(\.appliedControlTitles) private var applied
    @Environment(\.pendingControlHelp) private var pendingHelp
    let title: String
    public init(title: String) { self.title = title }
    public var body: some View {
        if pending.contains(title.lowercased()) {
            Label("Pending", systemImage: "clock").font(.caption2).foregroundStyle(.orange)
                .help(pendingHelp ?? "Saved; applies automatically once this Windows environment is idle.")
                .accessibilityLabel("\(title): pending")
        } else if applied.contains(title.lowercased()) {
            Label("Applied", systemImage: "checkmark.circle.fill").font(.caption2).foregroundStyle(.green)
                .help("Changed in the stream that's running.")
                .accessibilityLabel("\(title): applied")
                .transition(.opacity)
        }
    }
}

/// One setting: name and (i) on the left, its control on the right.
public struct SettingRow<Control: View>: View {
    let title: String
    var info: String? = nil
    @ViewBuilder var control: () -> Control
    public init(title: String, info: String? = nil, @ViewBuilder control: @escaping () -> Control) {
        self.title = title; self.info = info; self.control = control
    }

    public var body: some View {
        HStack(alignment: .center, spacing: 6) {
            Text(title)
            if let info, !info.isEmpty { InfoButton(info) }
            Spacer(minLength: 12)
            PendingSettingBadge(title: title)
            control()
        }
    }
}

/// An on/off setting, as a switch on the right.
public struct SettingToggle: View {
    let title: String
    var info: String? = nil
    @Binding var isOn: Bool
    public init(title: String, info: String? = nil, isOn: Binding<Bool>) { self.title = title; self.info = info; _isOn = isOn }

    public var body: some View {
        SettingRow(title: title, info: info) {
            Toggle(title, isOn: $isOn).labelsHidden().toggleStyle(.switch)
        }
    }
}

/// A short line for things the user must notice: warnings, why something is unavailable, live status.
public struct SettingNote: View {
    let text: String
    var warning = false
    public init(_ text: String, warning: Bool = false) { self.text = text; self.warning = warning }

    public var body: some View {
        HStack(alignment: .firstTextBaseline, spacing: 5) {
            if warning { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.caption) }
            Text(text).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }
}

/// A titled group of settings.
public struct SettingsSection<Content: View>: View {
    let title: String
    var info: String? = nil
    @ViewBuilder var content: () -> Content
    public init(title: String, info: String? = nil, @ViewBuilder content: @escaping () -> Content) {
        self.title = title; self.info = info; self.content = content
    }

    public var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) { content() }
                .padding(6)
                .frame(maxWidth: .infinity, alignment: .leading)
        } label: {
            HStack(spacing: 6) {
                Text(title).font(.headline)
                if let info, !info.isEmpty { InfoButton(info) }
            }
        }
    }
}
