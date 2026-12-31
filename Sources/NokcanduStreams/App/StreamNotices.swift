import AppKit
import Network
import SwiftUI
import NokcanduCore
import NokcanduAddonKit

/// On the streams pages: other apps' notifications over a full-screen stream add delay, so suggest Do Not Disturb
/// while streaming until it's set up (or turned down).
struct StreamQuietNotice: View {
    @AppStorage(FocusWhilePlaying.key) private var on = false
    @AppStorage("streamQuietNoticeDismissed") private var dismissed = false
    @State private var missing: [String] = []
    @State private var checked = false
    @State private var adding = false
    @State private var problem: String?

    var body: some View {
        Group {
            if !dismissed && checked && (!on || !missing.isEmpty) {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Silence notifications while streaming", systemImage: "moon.fill").font(.headline)
                    Text("A notification appearing over a full-screen stream makes macOS compose the screen again, which adds a lot of delay. Nokcandu can turn on Do Not Disturb while a stream or game is in front, and off when you leave, through two shortcuts it adds to Shortcuts (it asks you to confirm each one).")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button(adding ? "Adding…" : !on ? (missing.isEmpty ? "Turn On" : "Turn On and Add the Shortcuts") : "Add the Shortcuts") {
                            on = true
                            guard !missing.isEmpty else { return }
                            adding = true; problem = nil
                            Task { problem = await FocusWhilePlaying.addShortcuts(missing: missing); adding = false }
                        }
                        .buttonStyle(.borderedProminent).disabled(adding)
                        Button("Not Now") { dismissed = true }
                        Spacer()
                    }
                    if on && !missing.isEmpty { Text("In Shortcuts, click Add Shortcut for each one.").font(.caption).foregroundStyle(.secondary) }
                    if let problem { Text(problem).font(.caption).foregroundStyle(.red) }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.1)))
            }
        }
        .task { await check() }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await check() } }
    }

    private func check() async {
        let names = await FocusWhilePlaying.installedNames()
        missing = [FocusWhilePlaying.startName, FocusWhilePlaying.stopName].filter { !names.contains($0) }
        checked = true
    }
}

/// Whether this Mac reaches the network over Wi-Fi right now (the path's first interface), for suggestions that only
/// matter on Wi-Fi. One monitor for the whole app; it reports only when the path changes.
@MainActor final class WiFiPath: ObservableObject {
    static let shared = WiFiPath()
    @Published private(set) var onWiFi = false
    private let monitor = NWPathMonitor()
    private init() {
        monitor.pathUpdateHandler = { path in
            let wifi = path.status == .satisfied && path.availableInterfaces.first?.type == .wifi
            DispatchQueue.main.async { MainActor.assumeIsolated { if WiFiPath.shared.onWiFi != wifi { WiFiPath.shared.onWiFi = wifi } } }
        }
        monitor.start(queue: DispatchQueue(label: "nokcandu.wifipath", qos: .utility))
    }
}

/// On a stream's pages, beside the Do Not Disturb suggestion: Steadier Wi-Fi (AWDL off while playing) for a Mac on
/// Wi-Fi without the helper. Hidden on Ethernet, once the helper is installed (even if it's turned off in Settings,
/// which is the user's choice), or after Not Now.
struct StreamWiFiNotice: View {
    @ObservedObject private var path = WiFiPath.shared
    @AppStorage("streamWiFiNoticeDismissed") private var dismissed = false
    @State private var installed = NetworkSteady.installed
    @State private var working = false
    @State private var problem: String?

    var body: some View {
        Group {
            if path.onWiFi && !installed && !dismissed {
                VStack(alignment: .leading, spacing: 8) {
                    Label("Steadier Wi-Fi while streaming", systemImage: "wifi").font(.headline)
                    Text("This Mac is on Wi-Fi. Every few seconds, macOS's AWDL link (used by AirDrop, AirPlay, Sidecar and Universal Control) makes Wi-Fi hop channels, which shows up as stutters and lag spikes in a stream. Nokcandu can turn AWDL off while a stream or game runs and back on when it ends, with a small helper installed once with your password. Those features pause while you play.")
                        .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    HStack {
                        Button(working ? "Installing…" : "Install the Helper") { install() }
                            .buttonStyle(.borderedProminent).disabled(working)
                        Button("Not Now") { dismissed = true }
                        Spacer()
                    }
                    Text("Change it any time in Settings › Network. An Ethernet cable avoids the spikes altogether.").font(.caption).foregroundStyle(.secondary)
                    if let problem { Text(problem).font(.caption).foregroundStyle(.red) }
                }
                .padding(14)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 10).fill(Color.accentColor.opacity(0.1)))
            }
        }
        .onAppear { installed = NetworkSteady.installed }
        .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in installed = NetworkSteady.installed }
    }

    private func install() {
        working = true; problem = nil
        Task.detached {
            let r = Result { try NetworkSteady.install() }
            await MainActor.run {
                working = false
                installed = NetworkSteady.installed
                if installed { NetworkSteady.enabled = true; StreamLog.shared.add("Steadier Wi-Fi: helper installed from Streams") }
                if case .failure(let e) = r, e.localizedDescription != "Cancelled." { problem = e.localizedDescription }
            }
        }
    }
}
