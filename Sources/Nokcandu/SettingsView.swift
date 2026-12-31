import GameController
import SwiftUI
import ServiceManagement
import AppKit
import NokcanduCore
import NokcanduAddonKit

/// Nokcandu ▸ Settings… (⌘,) and the gear in the toolbar: everything about Nokcandu itself.
struct SettingsView: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("settingsTab") private var tab = "general"

    var body: some View {
        TabView(selection: $tab) {
            GeneralSettings().tabItem { Label("General", systemImage: "gearshape") }.tag("general")
            AddonsSettings().tabItem { Label("Addons", systemImage: "puzzlepiece.extension") }.tag("addons")
            UpdatesView(embedded: true)
                .tabItem { Label(model.updateCount > 0 ? "Updates (\(model.updateCount))" : "Updates", systemImage: "arrow.down.circle") }
                .tag("updates")
            CreditsSettings().tabItem { Label("Credits", systemImage: "heart") }.tag("credits")
        }
        .frame(width: 780, height: 640)
        .onAppear { normalizeTab() }
    }
    /// Tabs of earlier versions (Storage, Accounts, Advanced) were for Windows games, which moved to Nokcandu-Launcher.
    private func normalizeTab() {
        if !["general", "addons", "updates", "credits"].contains(tab) { tab = "general" }
    }
}

struct GeneralSettings: View {
    @EnvironmentObject var model: AppModel
    @AppStorage("settingsTab") private var tab = "general"
    @AppStorage(AppAppearanceChoice.key) private var appearance = AppAppearanceChoice.system.rawValue
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        Form {
            Section("Features") {
                Label {
                    VStack(alignment: .leading, spacing: 2) {
                        Text(AppFeature.profiles.title).font(.body.weight(.semibold))
                        Text(AppFeature.profiles.detail).font(.caption).foregroundStyle(.secondary)
                    }
                } icon: { Image(systemName: AppFeature.profiles.symbol).foregroundStyle(.tint) }
                Text("Remapping is what Nokcandu does, so it is always on.").font(.caption).foregroundStyle(.secondary)
                HStack {
                    Text("Streams and companion apps are in Addons.").font(.caption).foregroundStyle(.secondary)
                    Button("Open Addons") { tab = "addons" }.controlSize(.small)
                }
            }
            Section("Appearance") {
                Picker("Appearance", selection: Binding(get: { AppAppearanceChoice(rawValue: appearance) ?? .system }, set: { appearance = $0.rawValue; AppAppearance.set($0) })) {
                    ForEach(AppAppearanceChoice.allCases) { Text($0.title).tag($0) }
                }
                .pickerStyle(.segmented)
                Text("System follows the Mac's Light or Dark appearance. The stream window, the controller overlay and on-screen notes stay dark so they don't glare over a game.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            Section("Startup") {
                Toggle("Open Nokcandu at login, in the menu bar", isOn: Binding(get: { SMAppService.mainApp.status == .enabled }, set: { on in
                    if on { try? SMAppService.mainApp.register(); UserDefaults.standard.set(true, forKey: MenuBarSetting.key) } else { try? SMAppService.mainApp.unregister() }
                    model.objectWillChange.send()
                }))
                .help("Keeps Nokcandu available from the moment you sign in.")

            }
            Section("Menu bar") {
                Toggle("Show Nokcandu in the menu bar", isOn: Binding(get: { MenuBarSetting.on }, set: { UserDefaults.standard.set($0, forKey: MenuBarSetting.key); model.objectWillChange.send() }))
                Text("Quick access to Nokcandu and active features. Closing Nokcandu's window keeps it running: in the menu bar when this is on, in the Dock when it's off. Choose Quit to end it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Notifications") {
                Toggle("Mac notifications while Nokcandu is in the background", isOn: Binding(get: { Notifier.enabled }, set: { Notifier.enabled = $0; model.objectWillChange.send() }))
                Text("When a controller is low on battery.")
                    .font(.caption).foregroundStyle(.secondary)
                Toggle("Hold notifications while playing or streaming", isOn: Binding(get: { PadNotificationPreferences.holdWhilePlaying() }, set: { PadNotificationPreferences.setHoldWhilePlaying($0); model.objectWillChange.send() }))
                Text("While a stream or a game launcher's game is in front, Nokcandu's notifications wait until you leave it, and its notes when a controller layer or the gyro switches aren't shown: anything that appears over a full-screen game or stream makes macOS compose the screen again, which adds delay. For other apps' notifications, use the Gaming Focus (System Settings › Focus › Gaming), which can turn on by itself when a controller macOS knows connects.")
                    .font(.caption).foregroundStyle(.secondary)
                FocusWhilePlayingRow()
            }
            if model.remappingEnabled {
                Section("Controllers") {
                    Text("Controller profiles on the Mac, the gyro, notes, pointer capture, headphone motion and connected controllers are in the Controls tab.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button("Open Controller Settings") {
                        model.sidebarTab = .profiles; model.profileSelection = "settings"
                        MainWindow.show()
                    }
                }
            }
            if model.streamsEnabled {
                Section("Network") { NetworkSteadySetting() }
            }
            Section("About") {
                LabeledContent("Version", value: AppUpdate.currentVersion)
                if let r = model.appUpdate {
                    LabeledContent("Available") {
                        Button("Nokcandu \(r.version) — see Updates") { UserDefaults.standard.set("updates", forKey: "settingsTab") }
                    }
                }
                HStack {
                    Button("Nokcandu on GitHub") { NSWorkspace.shared.open(URL(string: "https://github.com/seastwood/Nokcandu")!) }
                    Button("Report a Problem") { NSWorkspace.shared.open(URL(string: "https://github.com/seastwood/Nokcandu/issues/new")!) }
                }
            }
        }
        .formStyle(.grouped)
    }
}

/// Settings → General: steadier Wi-Fi while playing (a small system helper switches AWDL off during games).
struct NetworkSteadySetting: View {
    @State private var installed = NetworkSteady.installed
    @State private var enabled = NetworkSteady.enabled
    @State private var working = false
    @State private var error: String?

    var body: some View {
        Toggle("Steadier Wi-Fi while playing", isOn: Binding(get: { installed && enabled }, set: { on in
            if on && !installed { install() } else { NetworkSteady.enabled = on; enabled = on }
        }))
        .disabled(working)
        Text("Turns off AWDL — the wireless link AirDrop, AirPlay, Sidecar and Universal Control use — while a game or a stream runs, and back on when it stops. It makes Wi-Fi hop channels every few seconds, which shows up as lag spikes online. Needs a small helper, installed once with your password\(installed ? "" : " when you turn this on"). A wired connection avoids the spikes altogether.")
            .font(.caption).foregroundStyle(.secondary)
        if let error { Text(error).font(.caption).foregroundStyle(.orange) }
        if installed {
            Button("Remove the Wi-Fi Helper…") { uninstall() }.buttonStyle(.link).font(.caption).disabled(working)
        }
    }

    func install() {
        working = true; error = nil
        Task.detached {
            let r = Result { try NetworkSteady.install() }
            await MainActor.run {
                working = false
                installed = NetworkSteady.installed
                if case .failure(let e) = r, e.localizedDescription != "Cancelled." { error = e.localizedDescription }
                if installed { NetworkSteady.enabled = true; enabled = true }
            }
        }
    }
    func uninstall() {
        working = true; error = nil
        Task.detached {
            let r = Result { try NetworkSteady.uninstall() }
            await MainActor.run {
                working = false
                installed = NetworkSteady.installed
                if case .failure(let e) = r, e.localizedDescription != "Cancelled." { error = e.localizedDescription }
            }
        }
    }
}


/// Controls → Controller on the Mac: a controller profile for the Mac itself and per-app choices.
/// Controls → Controller Settings: the gyro's calibration and the notes shown on screen. They apply to every
/// profile, in games, on the Mac and in streams, so they don't depend on using a profile on the Mac.
struct PadGyroAndNotesSettings: View {
    @ObservedObject var pad = DesktopPad.shared

    var body: some View {
        Section("Gyro and notes") {
            ShortcutRecorder(title: "Calibrate the gyro", shortcut: $pad.calibrateShortcut)
            Toggle("Calibrate the gyro automatically", isOn: Binding(get: { PadProfiles.automaticCalibration }, set: {
                PadProfiles.automaticCalibration = $0; pad.objectWillChange.send()
                NotificationCenter.default.post(name: .padProfilesChanged, object: nil)
            }))
                .help("On: whenever the controller hasn’t moved for five seconds, its drift is measured again (profiles can still turn this off for themselves). Off: no profile calibrates by itself; the gyro is calibrated only when you use the shortcut above.")
            Toggle("Show automatic gyro calibration notifications", isOn: Binding(get: { PadHUD.automaticCalibration }, set: { PadHUD.automaticCalibration = $0; pad.objectWillChange.send() }))
                .help("Automatic calibration runs quietly whenever the controller hasn’t moved for five seconds. With this on, a note appears only for the first measurement and when a clear drift was corrected.")
                .disabled(!PadProfiles.automaticCalibration)
            Toggle("Show a note when a layer or the gyro switches", isOn: Binding(get: { PadHUD.enabled }, set: { PadHUD.enabled = $0; pad.objectWillChange.send() }))
            Toggle("Gyro on/off notifications", isOn: Binding(get: { PadHUD.gyroSwitches }, set: { PadHUD.gyroSwitches = $0; pad.objectWillChange.send() }))
                .disabled(!PadHUD.enabled)
            Toggle("Per-profile notification settings", isOn: Binding(get: { PadNotificationPreferences.perProfile(profilesHaveOwn: PadProfiles.profiles().contains { $0.showLayerNote != nil || $0.showGyroNote != nil }) },
                                                                      set: { PadNotificationPreferences.setPerProfile($0); pad.objectWillChange.send(); NotificationCenter.default.post(name: .padProfilesChanged, object: nil) }))
                .help("Off: the two note switches above apply to every profile. On: each profile can also hide its own layer notes and gyro on/off notes, in its Rumble settings (the Rumble button under the controller picture, or the Gyro settings). The switches above still turn a note off everywhere.")
            Picker("Note position", selection: Binding(get: { PadHUD.position }, set: { PadHUD.position = $0; pad.objectWillChange.send() })) {
                ForEach(PadNotePosition.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            .help("Where every on-screen note appears: over the desktop, over games and inside full-screen streams. A profile can hide its layer notes in its Rumble and Light settings.")
        }
    }
}

struct DesktopPadSettings: View {
    @EnvironmentObject private var model: AppModel
    @ObservedObject var pad = DesktopPad.shared
    @Environment(\.openWindow) private var openWindow
    @State private var profiles = PadProfiles.profiles()

    var body: some View {
        Section("Controller on the Mac") {
            Toggle("Controller profiles", isOn: $pad.enabled)
            Text("Off turns every controller profile off — in games and on the Mac — so controllers work as they are.").font(.caption).foregroundStyle(.secondary)
            Toggle("Use a controller profile on the Mac", isOn: $pad.on).disabled(!pad.enabled)
            Text("Move the pointer, click and type with your controller in any app — to pick a game, browse, or play Mac games and others that don't support controllers. Apps set to Off below are left alone. Buttons set to controller buttons only change anything in streams and in a connected game launcher's games.")
                .font(.caption).foregroundStyle(.secondary)
            if pad.on {
                LabeledContent("Now") { Text(pad.status).foregroundStyle(pad.status.hasPrefix("Needs") ? .orange : .secondary) }
                if !pad.trusted {
                    HStack {
                        Text("macOS needs to let Nokcandu control the pointer and keyboard (Privacy & Security → Accessibility).").font(.caption)
                        Button("Allow…") { pad.askForAccess() }
                    }
                }
                Picker("Profile", selection: Binding(get: { pad.profileID ?? "" }, set: { pad.profileID = $0.isEmpty ? nil : $0 })) {
                    Text("None").tag("")
                    ForEach(profiles) { p in Text(p.name).tag(p.id) }
                }
                HStack {
                    if let id = pad.profileID, profiles.contains(where: { $0.id == id }) {
                        Button("Edit Profile…") { openWindow(id: "padprofile", value: PadEditorTarget(gameID: "", profileID: id)) }
                    }
                    Menu("New From") {
                        ForEach(PadProfiles.starters()) { s in Button(s.name) { adopt(s) } }
                        Button("Pointer and Clicks") { adopt(PadProfiles.desktopStarter()) }
                    }.fixedSize()
                }
                LabeledContent("Particular controllers") {
                    Button("Controllers…") { model.sidebarTab = .profiles; model.profileSelection = "controllers" }
                }
                .help("A controller can have a profile of its own, used here instead of the one above while it's the one you're using.")
            }
        }
        Section("Profiles for Mac Apps") {
            Text("A profile of its own for any Mac app — a browser, Blender, a video editor — switched to whenever that app is in front, whether or not a profile is used on the Mac otherwise. Off leaves the controller as it is in that app.")
                .font(.caption).foregroundStyle(.secondary)
            ForEach(pad.rules.keys.sorted(), id: \.self) { bundle in
                LabeledContent {
                    HStack {
                        Picker("", selection: Binding(get: { pad.rules[bundle] ?? "off" }, set: { pad.rules[bundle] = $0 })) {
                            Text("Off").tag("off")
                            ForEach(profiles) { p in Text(p.name).tag(p.id) }
                        }.labelsHidden().frame(width: 180)
                        Button { pad.rules[bundle] = nil } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless).accessibilityLabel("Remove")
                    }
                } label: {
                    HStack(spacing: 6) {
                        if let icon = appIcon(bundle) { Image(nsImage: icon).resizable().frame(width: 18, height: 18) }
                        Text(appName(bundle))
                    }
                }
            }
            HStack {
                Menu("Add a Running App") {
                    ForEach(runningApps(), id: \.0) { app in
                        Button(app.1) { pad.rules[app.0] = pad.profileID ?? profiles.first?.id ?? "off" }
                    }
                }.fixedSize()
                Button("Add an App…") { addApp() }
            }
        }
        .onReceive(NotificationCenter.default.publisher(for: .padProfilesChanged)) { _ in profiles = PadProfiles.profiles() }
        .onAppear { profiles = PadProfiles.profiles(); DesktopPad.shared.start() }
    }

    func appIcon(_ bundle: String) -> NSImage? {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle).map { NSWorkspace.shared.icon(forFile: $0.path) }
    }
    /// Apps open now that have a window (not Nokcandu, not ones already listed), by name.
    func runningApps() -> [(String, String)] {
        NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != Bundle.main.bundleIdentifier }
            .compactMap { a in a.bundleIdentifier.flatMap { id in pad.rules[id] == nil ? (id, a.localizedName ?? id) : nil } }
            .sorted { $0.1.localizedCaseInsensitiveCompare($1.1) == .orderedAscending }
    }
    func appName(_ bundle: String) -> String {
        NSWorkspace.shared.urlForApplication(withBundleIdentifier: bundle).map { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? bundle
    }
    func addApp() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.application]
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        p.prompt = "Choose"
        if p.runModal() == .OK, let u = p.url, let id = Bundle(url: u)?.bundleIdentifier { pad.rules[id] = "off" }
    }
    func adopt(_ starter: PadProfiles.Profile) {
        var p = starter; p.id = UUID().uuidString
        var n = p.name, i = 2
        while profiles.contains(where: { $0.name == n }) { n = "\(p.name) \(i)"; i += 1 }
        p.name = n
        do { try PadProfiles.store(p) }
        catch { model.fail(error); return }
        profiles = PadProfiles.profiles()
        pad.profileID = p.id
        openWindow(id: "padprofile", value: PadEditorTarget(gameID: "", profileID: p.id))
    }
}


/// Records a keyboard shortcut (a key with at least one of ⌘ ⌥ ⌃ ⇧).
struct ShortcutRecorder: View {
    let title: String
    @Binding var shortcut: [Int]?
    @State private var monitor: Any?
    var label: String {
        guard let s = shortcut, s.count == 2 else { return "None" }
        let f = NSEvent.ModifierFlags(rawValue: UInt(s[1]))
        var t = ""
        if f.contains(.control) { t += "⌃" }; if f.contains(.option) { t += "⌥" }; if f.contains(.shift) { t += "⇧" }; if f.contains(.command) { t += "⌘" }
        return t + PadProfiles.keyTitle(s[0])
    }
    var body: some View {
        LabeledContent(title) {
            HStack {
                Button(monitor == nil ? label : "Press a shortcut…") { monitor == nil ? start() : stop() }
                if shortcut != nil { Button { shortcut = nil } label: { Image(systemName: "xmark.circle") }.buttonStyle(.borderless).accessibilityLabel("Clear shortcut") }
            }
        }
        .help("Works in any app and in games. A controller button, combination or sequence can calibrate too: give it “Calibrate the gyro”.")
    }
    func start() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: .keyDown) { e in
            let mods = e.modifierFlags.intersection([.command, .option, .control, .shift])
            if e.keyCode == 53 { stop(); return nil }                  // Escape cancels
            guard !mods.isEmpty else { return nil }
            shortcut = [Int(e.keyCode), Int(mods.rawValue)]
            stop(); return nil
        }
    }
    func stop() { if let m = monitor { NSEvent.removeMonitor(m) }; monitor = nil }
}

/// Turning a Focus on while playing, through two Shortcuts the user makes.
private struct FocusWhilePlayingRow: View {
    @AppStorage(FocusWhilePlaying.key) private var on = false
    @State private var missing: [String] = []
    @State private var adding = false
    @State private var problem: String?
    var body: some View {
        Toggle("Turn on a Focus while playing or streaming", isOn: $on)
            .onChange(of: on) { _, v in if !v { FocusWhilePlaying.shared.playing(false) }; Task { await check() } }
            .task { await check() }
            // Back from Shortcuts after adding them.
            .onReceive(NotificationCenter.default.publisher(for: NSApplication.didBecomeActiveNotification)) { _ in Task { await check() } }
        VStack(alignment: .leading, spacing: 6) {
            Text("Silences other apps' notifications too, with Do Not Disturb. macOS only lets Shortcuts turn a Focus on, so Nokcandu runs two shortcuts, “\(FocusWhilePlaying.startName)” and “\(FocusWhilePlaying.stopName)”, when a game or stream comes to the front and when it leaves. Useful with a Steam Controller, which doesn't turn the Gaming Focus on by itself. To use another Focus, change it in the two shortcuts (a Focus such as Gaming must be set up in System Settings › Focus first).")
            if on && !missing.isEmpty {
                Label("Not in Shortcuts yet: \(missing.map { "“\($0)”" }.joined(separator: " and ")).", systemImage: "exclamationmark.triangle")
                    .foregroundStyle(.orange)
                HStack {
                    Button(adding ? "Adding…" : "Add the Shortcuts") {
                        adding = true; problem = nil
                        Task { problem = await FocusWhilePlaying.addShortcuts(missing: missing); adding = false }
                    }.disabled(adding)
                    Text("Shortcuts asks you to add each one: click Add Shortcut.")
                }
                if let problem { Text(problem).foregroundStyle(.red) }
            }
            if on, let failed = FocusWhilePlaying.problem {
                Label(failed, systemImage: "exclamationmark.triangle").foregroundStyle(.orange)
            }
        }
        .font(.caption).foregroundStyle(.secondary)
    }
    private func check() async {
        guard on else { missing = []; return }
        let names = await FocusWhilePlaying.installedNames()
        missing = [FocusWhilePlaying.startName, FocusWhilePlaying.stopName].filter { !names.contains($0) }
    }
}


/// Controls → Controller Settings: the DSX bridge for Windows game mods.
struct DSXBridgeSettings: View {
    @ObservedObject private var effects = DualSenseEffects.shared
    var body: some View {
        Section("DualSense Effects from Game Mods (DSX, experimental)") {
            Toggle("Play DSX effects on the DualSense", isOn: Binding(get: { effects.bridgeOn }, set: { effects.bridgeOn = $0 }))
            if effects.bridgeOn {
                LabeledContent("Status") {
                    Text(effects.bridgeStatus + (effects.lastMessage.map { " · last effect \($0.formatted(.relative(presentation: .named)))" } ?? ""))
                        .foregroundStyle(effects.bridgeStatus.hasPrefix("Listening") ? Color.secondary : Color.orange)
                }
            }
            Text("Many Windows game mods (Cyberpunk 2077, Red Dead Redemption 2, GTA V, Skyrim, Forza and more) give the DualSense adaptive triggers, light-bar colours and rumble through DSX (DualSenseX). With this on, Nokcandu takes their place: it listens on this Mac only (127.0.0.1, UDP port 6969, as DSX does) and plays what it can on your DualSense. Experimental: mods differ in what they send, and few have been tried with it. Adaptive triggers become the nearest standard effect; DSX's raw custom values aren't supported. While a mod sends effects they replace the profile's; 10 seconds after it stops, the profile's come back. Off by default.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }
}
