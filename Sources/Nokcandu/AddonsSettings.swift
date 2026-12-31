import SwiftUI
import AppKit
import NokcanduCore
import NokcanduAddonKit

/// Settings › Addons: the optional parts around the remapper (docs/plugin-architecture.md). Streams comes with the app
/// as a bundle loaded only while it's on (`AddonLoader`) and is turned on or off here; the Windows games launcher is a separate companion app.
struct AddonsSettings: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var addons = Addons.shared
    @ObservedObject private var loader = AddonLoader.shared
    /// Looked up when the page opens and after Open/Get, so a launcher installed meanwhile shows up.
    @State private var launcherURL = AddonsSettings.findLauncher()

    var body: some View {
        Form {
            Section {
                Text("Nokcandu is a controller remapper first. Everything here is optional and can be turned on or off at any time; turning something off keeps its saved data.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section("Streams") {
                Toggle(isOn: Binding(get: { model.features.contains(.streams) }, set: { on in
                    var next = model.features
                    if on { next.enabled.insert(.streams) } else { next.enabled.remove(.streams) }
                    model.setFeatures(next)
                })) {
                    row(symbol: AppFeature.streams.symbol, title: "Streams",
                        detail: "Nokcandu's built-in streaming client: play from a PC running Sunshine, Apollo or GameStream, or from a PlayStation on your home network, with your controller profiles.")
                }.toggleStyle(.switch)
                Text("Turning Streams off removes its tab and menu and stops looking for PCs and consoles on the network. Paired PCs, PlayStation consoles and stream profiles are kept and come back when you turn it on again.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                if addons.runningStream != nil, !model.features.contains(.streams) {
                    Label("The current stream keeps running until you end it.", systemImage: "info.circle")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if model.features.contains(.streams), let problem = loader.streamsProblem {
                    Label(problem, systemImage: "exclamationmark.triangle.fill")
                        .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                }
                Text("Streams comes with the app but is only loaded while it's turned on. A coming version downloads it only when it's turned on, so Nokcandu stays smaller for people who only remap.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section("Companion apps") {
                LabeledContent {
                    if let url = launcherURL {
                        Button("Open") { NSWorkspace.shared.openApplication(at: url, configuration: .init()) }
                    } else {
                        Button("Get \(CompanionLauncher.name)…") {
                            NSWorkspace.shared.open(CompanionLauncher.pageURL)
                        }
                    }
                } label: {
                    row(symbol: "square.stack.3d.up", title: CompanionLauncher.name,
                        detail: launcherURL == nil
                            ? "Install and play Windows games on your Mac through Wine. A separate app; your controller profiles work in its games."
                            : "Installed. Your controller profiles work in its games, as each game's profile or the one used everywhere.")
                }
            }
            Section("Connectors") {
                row(symbol: "powerplug", title: "Tsuki connector",
                    detail: "In development. It will let Tsuki, a separate streaming app, use Nokcandu's controller profiles, so you can choose between Nokcandu's built-in Streams and Tsuki.")
                    .foregroundStyle(.secondary)
            }
        }
        .formStyle(.grouped)
        .onAppear { launcherURL = Self.findLauncher() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            launcherURL = Self.findLauncher()
        }
    }

    static func findLauncher() -> URL? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: CompanionLauncher.bundleIdentifier)
    }

    private func row(symbol: String, title: String, detail: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).frame(width: 24).foregroundStyle(.tint)
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.body.weight(.semibold))
                Text(detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }.frame(maxWidth: .infinity, alignment: .leading)
        }
    }
}

/// Once, for people who used Streams before it became optional: nothing changed for them, and they may turn it off.
struct StreamsOptionalView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    @Environment(\.openSettings) private var openSettings

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Streams is now optional").font(.title2.bold())
                    Text("Nokcandu is a controller remapper first; streaming is an addon you can keep or turn off.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                point("checkmark.shield", "Nothing changed for you: Streams stays on, with your paired PCs, PlayStation consoles and stream profiles.")
                point("puzzlepiece.extension", "If you don't stream, you can turn Streams off in Settings › Addons. Your streaming data is kept, and you can turn it back on at any time.")
                point("arrow.down.circle", "A coming version installs Streams as a separate download, so Nokcandu stays smaller for people who only remap. If Streams is on, it is installed for you then.")
            }
            HStack {
                Button("Open Addons") {
                    UserDefaults.standard.set("addons", forKey: "settingsTab")
                    dismiss()
                    openSettings()
                }
                Spacer()
                Button("Keep Streams") { dismiss() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 560)
        // The layout check (inert model) lays this sheet out too; it must not save anything.
        .onDisappear { if !AppModel.inert { StreamsOptionalNotice.markShown(defaults: .standard) } }
    }

    func point(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).frame(width: 22).foregroundStyle(.tint)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}
