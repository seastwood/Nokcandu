import SwiftUI
import AppKit
import NokcanduCore
import NokcanduAddonKit

/// Settings › Addons: the optional parts around the remapper (docs/plugin-architecture.md). Streams is downloaded when
/// it's installed here and loaded only while it's installed (`AddonLoader`); the Windows games launcher is a separate
/// companion app.
struct AddonsSettings: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject private var addons = Addons.shared
    @ObservedObject private var loader = AddonLoader.shared
    @ObservedObject private var links = LinkConnectors.shared
    /// Looked up when the page opens and after Open/Get, so a launcher installed meanwhile shows up.
    @State private var launcherURL = AddonsSettings.findLauncher()
    @State private var confirmRemove = false
    @State private var removeData = false

    private var streamsOn: Bool { model.features.contains(.streams) }
    /// Installed: its size on disk. Not installed: the download's size.
    private var streamsState: String? {
        let size = { (n: Int64) in ByteCountFormatter.string(fromByteCount: n, countStyle: .file) }
        if streamsOn, loader.streamsInstalled {
            return loader.streamsInstalledSize > 0 ? "Installed · \(size(loader.streamsInstalledSize))" : "Installed"
        }
        if !streamsOn, let pin = AddonLoader.streamsPin, pin.size > 0 { return "Download: \(size(pin.size))" }
        return nil
    }

    private func setStreams(_ on: Bool) {
        var next = model.features
        if on { next.enabled.insert(.streams) } else { next.enabled.remove(.streams) }
        model.setFeatures(next)
    }

    var body: some View {
        Form {
            Section {
                Text("Nokcandu is a controller remapper first. Everything here is optional and can be installed or removed at any time; removing something keeps its saved data unless you choose otherwise.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section("Streams") {
                LabeledContent {
                    if loader.streamsInstalling {
                        ProgressView().controlSize(.small)
                    } else if streamsOn {
                        Button("Remove…") { removeData = false; confirmRemove = true }
                            .disabled(addons.runningStream != nil)
                            .help(addons.runningStream != nil ? "End the stream first." : "Remove Streams from this Mac.")
                    } else {
                        Button("Install") { setStreams(true) }
                    }
                } label: {
                    row(symbol: AppFeature.streams.symbol, title: "Streams",
                        detail: "Nokcandu's built-in streaming client: play from a PC running Sunshine, Apollo or GameStream, or from a PlayStation on your home network, with your controller profiles.")
                }
                if let status = loader.streamsInstallStatus {
                    Text(status).font(.caption).foregroundStyle(.secondary)
                } else if let state = streamsState {
                    Text(state).font(.caption).foregroundStyle(.secondary)
                }
                if addons.runningStream != nil, !streamsOn {
                    Label("The current stream keeps running until you end it.", systemImage: "info.circle")
                        .font(.caption).foregroundStyle(.secondary)
                }
                if streamsOn, !loader.streamsInstalling, let problem = loader.streamsProblem {
                    HStack(alignment: .firstTextBaseline) {
                        Label(problem, systemImage: "exclamationmark.triangle.fill")
                            .font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
                        Spacer()
                        if AddonLoader.streamsPin != nil, !loader.streamsInstalled {
                            Button("Try Again") { loader.installStreams() }.controlSize(.small)
                        }
                    }
                }
                Text("Streams is downloaded only when you install it, so Nokcandu stays small for people who only remap. Removing it deletes its code; paired PCs, PlayStation consoles and stream settings are kept unless you choose to remove them too.")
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
                LabeledContent {
                    Button("Get the Connector…") { NSWorkspace.shared.open(Self.tsukiConnectorPage) }
                } label: {
                    row(symbol: "powerplug", title: "Tsuki connector",
                        detail: "Preview. Lets Tsuki, a separate streaming app, use your controller profiles: while Tsuki is in front it gets player one through the profile for Tsuki (its app rule, Everywhere or the Mac's), the other controllers as players two and up, and the profile's keys and mouse. Rumble comes back to your controllers. Install it into Tsuki's core-plugins folder.")
                }
                if links.connections.isEmpty {
                    Text("No connector is connected. One connects while Tsuki streams with it installed.")
                        .font(.caption).foregroundStyle(.secondary)
                }
                ForEach(links.connections) { c in
                    LabeledContent("\(c.name) \(c.version)") {
                        Text(links.active === c ? "Getting your controllers" : "Connected · used while \(c.host.isEmpty ? "its app" : c.host) is in front")
                            .foregroundStyle(.secondary)
                    }
                    .help("Process \(c.pid), signed by \(c.signer)")
                }
            }
        }
        .formStyle(.grouped)
        .sheet(isPresented: $confirmRemove) {
            RemoveStreamsSheet(alsoData: $removeData) { confirmed in
                confirmRemove = false
                guard confirmed, !AppModel.inert else { return }
                setStreams(false)
                AddonLoader.shared.removeStreams(alsoData: removeData)
            }
        }
        .onAppear { launcherURL = Self.findLauncher() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in
            launcherURL = Self.findLauncher()
        }
    }

    static let tsukiConnectorPage = URL(string: "https://github.com/seastwood/Nokcandu-Tsuki-Plugin")!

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

/// Confirms Settings › Addons › Remove for Streams; its saved data stays unless "Also remove its data" is chosen.
struct RemoveStreamsSheet: View {
    @Binding var alsoData: Bool
    let done: (Bool) -> Void

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Remove Streams?").font(.headline)
            Text("Streams' code is deleted from this Mac. You can install it again at any time in Settings › Addons.")
                .fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 4) {
                Toggle("Also remove its data", isOn: $alsoData)
                Text("If ticked, paired PCs, PlayStation consoles and their keys, and stream icons are moved to the Trash. If not, they stay on this Mac. Controller profiles, including those used in streams, are always kept.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    .padding(.leading, 20)
            }
            HStack {
                Spacer()
                Button("Cancel") { done(false) }.keyboardShortcut(.cancelAction)
                Button("Remove") { done(true) }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(20)
        .frame(width: 420)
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
                    Text("Nokcandu is a controller remapper first; streaming is an addon you can keep or remove.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                point("checkmark.shield", "Nothing changed for you: Streams stays on, with your paired PCs, PlayStation consoles and stream profiles.")
                point("puzzlepiece.extension", "If you don't stream, you can remove Streams in Settings › Addons. Your streaming data is kept unless you choose otherwise, and you can install it again at any time.")
                point("arrow.down.circle", "Streams is now a separate download, so Nokcandu stays smaller for people who only remap. Because you use it, Nokcandu installs it for you, as it does after each update.")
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
