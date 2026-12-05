import AppKit
import Network
import SwiftUI
import NokcanduCore

/// Other apps' notifications while playing: macOS lets no app turn a Focus on, but Shortcuts can ("Set Focus").
/// With this on, Nokcandu runs the user's shortcut "Nokcandu Playing" when a game or stream comes to the front and
/// "Nokcandu Stopped Playing" when it leaves, each through /usr/bin/shortcuts. The Gaming Focus's own automatic switch
/// only follows controllers macOS knows, not a Steam Controller.
@MainActor
final class FocusWhilePlaying {
    static let shared = FocusWhilePlaying()
    static let key = "focusShortcutsWhilePlaying"
    nonisolated static let startName = "Nokcandu Playing", stopName = "Nokcandu Stopped Playing"
    static var enabled: Bool {
        get { UserDefaults.standard.bool(forKey: key) }
        set { UserDefaults.standard.set(newValue, forKey: key) }
    }

    private var on = false
    private var pending: DispatchWorkItem?

    /// Called whenever what's in front is looked at again. Waits a second, so switching between a game's windows
    /// or a quick look at another app doesn't flip the Focus back and forth.
    func playing(_ playing: Bool) {
        guard Self.enabled || on else { return }
        let want = playing && Self.enabled
        pending?.cancel(); pending = nil
        guard want != on else { return }
        let work = DispatchWorkItem { [weak self] in
            guard let self, want != self.on else { return }
            self.on = want
            Self.run(want ? Self.startName : Self.stopName)
        }
        pending = work
        DispatchQueue.main.asyncAfter(deadline: .now() + 1, execute: work)
    }

    /// The names of the user's shortcuts (to say which of the two are missing).
    static func installedNames() async -> Set<String> {
        await Task.detached {
            let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts"); p.arguments = ["list"]
            let out = Pipe(); p.standardOutput = out; p.standardError = FileHandle.nullDevice
            guard (try? p.run()) != nil else { return Set<String>() }
            let data = out.fileHandleForReading.readDataToEndOfFile(); p.waitUntilExit()
            return Set(String(decoding: data, as: UTF8.self).split(separator: "\n").map(String.init))
        }.value
    }

    /// Makes the missing shortcuts and hands them to Shortcuts, which asks to add each one (“Add Shortcut”): apps
    /// can't add shortcuts by themselves. Each is one “Set Focus” action, Do Not Disturb on or off; shortcut files must be
    /// signed to be imported, which /usr/bin/shortcuts does. Returns what went wrong, if anything.
    static func addShortcuts(missing: [String]) async -> String? {
        await Task.detached { () -> String? in
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nokcandu-focus-shortcuts-\(UUID().uuidString)")
            try? FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            var made: [URL] = []
            for name in missing {
                let plain = folder.appendingPathComponent("plain-\(name == startName ? "on" : "off").shortcut")
                let signed = folder.appendingPathComponent("\(name).shortcut")
                guard let data = try? PropertyListSerialization.data(fromPropertyList: workflow(on: name == startName), format: .binary, options: 0),
                      (try? data.write(to: plain)) != nil else { return "Couldn't write the shortcut files." }
                let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts")
                p.arguments = ["sign", "--mode", "anyone", "--input", plain.path, "--output", signed.path]
                p.standardOutput = FileHandle.nullDevice; p.standardError = FileHandle.nullDevice
                guard (try? p.run()) != nil else { return "Shortcuts couldn't sign them." }
                p.waitUntilExit()
                guard p.terminationStatus == 0, FileManager.default.fileExists(atPath: signed.path) else { return "Shortcuts couldn't sign them (it needs an internet connection)." }
                made.append(signed)
            }
            for url in made { await MainActor.run { _ = NSWorkspace.shared.open(url) } }
            return nil
        }.value
    }

    nonisolated static func workflow(on: Bool) -> [String: Any] {
        [
            "WFWorkflowMinimumClientVersion": 900, "WFWorkflowMinimumClientVersionString": "900",
            "WFWorkflowIcon": ["WFWorkflowIconStartColor": on ? 4292093695 : 255, "WFWorkflowIconGlyphNumber": 61440],
            "WFWorkflowImportQuestions": [Any](), "WFWorkflowTypes": [Any](), "WFWorkflowInputContentItemClasses": [Any](),
            "WFWorkflowOutputContentItemClasses": [Any](), "WFWorkflowHasOutputFallback": false, "WFQuickActionSurfaces": [Any](),
            "WFWorkflowActions": [[
                "WFWorkflowActionIdentifier": "is.workflow.actions.dnd.set",
                // Do Not Disturb: every Mac has it (a Gaming Focus exists only once it's been set up in System Settings).
                "WFWorkflowActionParameters": ["Enabled": on ? 1 : 0] as [String: Any],
            ]],
        ]
    }

    /// Why the last shortcut failed (shown in Settings); nil once one runs.
    static let problemKey = "focusShortcutsProblem"
    static var problem: String? { UserDefaults.standard.string(forKey: problemKey) }

    private static func run(_ name: String) {
        let p = Process(); p.executableURL = URL(fileURLWithPath: "/usr/bin/shortcuts"); p.arguments = ["run", name]
        let err = Pipe(); p.standardOutput = FileHandle.nullDevice; p.standardError = err
        p.terminationHandler = { p in
            let text = String(decoding: err.fileHandleForReading.readDataToEndOfFile(), as: UTF8.self)
                .trimmingCharacters(in: .whitespacesAndNewlines).replacingOccurrences(of: "Error: ", with: "")
            let failed = p.terminationStatus != 0
            DispatchQueue.main.async {
                if failed { UserDefaults.standard.set("“\(name)” didn't run: \(text.isEmpty ? "Shortcuts reported an error." : text)", forKey: problemKey) }
                else { UserDefaults.standard.removeObject(forKey: problemKey) }
            }
        }
        try? p.run()
    }
}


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
