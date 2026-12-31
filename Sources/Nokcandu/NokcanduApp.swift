import SwiftUI
import AppKit
import NokcanduCore
import NokcanduAddonKit

@main
struct NokcanduApp: App {
    @NSApplicationDelegateAdaptor(AppDelegate.self) var delegate
    @StateObject private var model = AppModel()
    @ObservedObject private var addons = Addons.shared
    @Environment(\.openWindow) private var openWindow
    @AppStorage(MenuBarSetting.key) private var menuBarMenu = true
    init() {
        // `--ui-check <report>`: lay out the main window in worst cases and exit (build-app.sh --test runs it).
        if let report = UICheck.reportPath { MainActor.assumeIsolated { UICheck.runAndExit(report) } }
        // `--mapping-check <folder>`: draw the profile editor's controller pictures, check the schematic's rules and exit.
        if let folder = MappingCheck.folder { MainActor.assumeIsolated { MappingCheck.runAndExit(folder) } }
    }

    var body: some Scene {
        // The app's own open-window action, so the Dock icon can reopen the window even if it was never shown.
        let _ = MainWindow.remember(openWindow)
        WindowGroup("Nokcandu", id: "library") {
            LibraryView()
                .environmentObject(model)
                .background(RememberOpenWindow())
                .onOpenURL { url in model.openURL(url) }
                // nokcandu:// links go to the open window instead of opening another one.
                .handlesExternalEvents(preferring: ["*"], allowing: ["*"])
                .frame(minWidth: 860, minHeight: 680)
        }
        .handlesExternalEvents(matching: ["*"])
        .commands {
            CommandGroup(after: .newItem) {
                Button("Updates…") { model.showUpdates = true }.keyboardShortcut("u", modifiers: [.command, .shift])
            }
            if model.streamsEnabled || addons.runningStream != nil, let streams = addons.streams { CommandMenu("Stream") { streams.commands() } }
            CommandGroup(after: .help) {
                Button("Getting Started…") { model.showWelcome = true }
                if model.remappingEnabled { Button("Controller Input Test…") { openWindow(id: "pad-input-test") } }
                Button("What's New in Nokcandu") { model.showWhatsNew = true }
                Button("Report a Problem…") { model.showReport = true }
            }
        }
        Window("Controller Input Test", id: "pad-input-test") { PadInputTest() }
        Settings {
            SettingsView().environmentObject(model)
        }
        MenuBarExtra(isInserted: $menuBarMenu) {
            MenuBarMenu().environmentObject(model)
        } label: {
            MenuBarIcon().background(RememberOpenWindow())
        }
        WindowGroup("Controller Profile", id: "padprofile", for: PadEditorTarget.self) { $target in
            if let target { ControllerProfileWindow(target: target).environmentObject(model) }
        }
        .defaultSize(width: 1100, height: 760)
        .handlesExternalEvents(matching: [])
    }
}

/// Hands SwiftUI's open-window action to `MainWindow`, so the Dock icon can bring a closed window back.
private struct RememberOpenWindow: View {
    @Environment(\.openWindow) private var openWindow
    var body: some View { Color.clear.onAppear { MainWindow.remember(openWindow) } }
}

final class AppDelegate: NSObject, NSApplicationDelegate {
    /// Settings › General › Appearance (System unless the user picked Light or Dark), before any window is shown.
    func applicationWillFinishLaunching(_ notification: Notification) { MainActor.assumeIsolated { AppAppearance.apply() } }
    func applicationDidFinishLaunching(_ notification: Notification) {
        // Built as a plain SwiftPM executable: make sure it behaves like a normal foreground app.
        NSApp.setActivationPolicy(.regular)
        NSApp.activate(ignoringOtherApps: true)
        MainWindow.startDockTracking()
        OwnPadKeys.install()      // a live profile's keys don't drive Nokcandu's own lists and buttons
        LinkConnectors.shared.start()   // connectors such as the Tsuki connector (docs/link-protocol.md)
        // `kill` (and tools that end apps with it) quits Nokcandu like the Quit command does, so a running
        // stream is ended properly instead of vanishing from the host. A forced kill can't be caught.
        for number in [SIGTERM, SIGINT] {
            // A handler that does nothing, not "ignore": an ignored signal stays ignored in every tool
            // Nokcandu starts, which could then no longer be ended with it.
            signal(number) { _ in }
            let source = DispatchSource.makeSignalSource(signal: number, queue: .main)
            source.setEventHandler { NSApp.terminate(nil) }
            source.resume()
            quitSignals.append(source)
        }
    }
    private var quitSignals: [DispatchSourceSignal] = []
    private var endingStream = false
    /// Quit (the command, logging out, shutting down, an update): a running stream is ended first, the way End
    /// Stream does, and Nokcandu quits when the host has been told, or after five seconds.
    func applicationShouldTerminate(_ sender: NSApplication) -> NSApplication.TerminateReply {
        MainActor.assumeIsolated {
            if endingStream { return .terminateLater }
            guard let streams = Addons.shared.streams,
                  streams.endStreamBeforeQuit(then: { NSApp.reply(toApplicationShouldTerminate: true) }) else { return .terminateNow }
            endingStream = true
            return .terminateLater
        }
    }
    func applicationWillTerminate(_ notification: Notification) { MainActor.assumeIsolated { Addons.shared.streams?.appWillTerminate(); LinkConnectors.shared.stop(); PadDSUBridge.shared.stop(); PadProfileEdits.shared.flushAll(); ControllerOverlay.shared.flushSave(); Routines.shared.stop(); Routines.shared.stopRecording(keep: false); Routines.shared.flushSave(); DesktopPad.shared.stop() } }
    /// Closing the window doesn't quit: controller profiles, routines and streams keep running, and the Dock icon
    /// (or the menu bar menu, when it's on) brings the window back.
    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { false }
    /// Clicking the Dock icon, or opening Nokcandu again from Spotlight or Finder. AppKit's own check counts the
    /// menu bar item and floating notes as open windows, so it never brought the closed window back.
    func applicationShouldHandleReopen(_ sender: NSApplication, hasVisibleWindows flag: Bool) -> Bool {
        MainActor.assumeIsolated { MainWindow.reopen() }
    }
}

struct LibraryView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow
    @Environment(\.openSettings) private var openSettings

    func showSettings(_ tab: String) {
        UserDefaults.standard.set(tab, forKey: "settingsTab")
        openSettings()
    }

    var body: some View {
        NavigationSplitView {
            VStack(spacing: 0) {
                VStack(spacing: 8) {
                    if model.features.visible.count > 1 {
                        SidebarTabs(selection: $model.sidebarTab, features: model.features.visible)
                    } else if let feature = model.features.visible.first {
                        Label(feature.title, systemImage: feature.symbol).font(.headline)
                            .frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(.horizontal, 10).padding(.vertical, 6)
                Group {
                    if model.features.enabled.isEmpty {
                        VStack(spacing: 12) {
                            Text("Your workspace").font(.headline)
                            Text("Turn on Remapping in General settings or Streams in Addons.").font(.callout).foregroundStyle(.secondary)
                            Button("Choose Features…") { showSettings("general") }
                        }.padding()
                    } else {
                        switch model.sidebarTab {
                        case .profiles: ProfilesSidebar()
                        case .streams: StreamsAddonView { $0.sidebar() }
                        }
                    }
                }
                // No ideal height: the window's minimum size isn't raised by a long list or footer (AppKit sizes the
                // split view from the sidebar's ideal height).
                .frame(maxWidth: .infinity, minHeight: 0, idealHeight: 0, maxHeight: .infinity).clipped()
            }
            .navigationSplitViewColumnWidth(min: 170, ideal: 260)
            .toolbar {
                if #available(macOS 26.0, *) { ToolbarSpacer(.flexible) }
                ToolbarItem(placement: .automatic) { ActivityButton() }
                ToolbarItem(placement: .automatic) {
                    SettingsLink {
                        Image(systemName: "gearshape")
                            .overlay(alignment: .topTrailing) {
                                if model.updateCount > 0 { Circle().fill(Color.red).frame(width: 7, height: 7).offset(x: 3, y: -2) }
                            }
                    }
                    .help(model.updateCount > 0 ? "Settings — \(model.updateCount) update\(model.updateCount == 1 ? "" : "s") available" : "Settings")
                    .accessibilityLabel(model.updateCount > 0 ? "Settings, \(model.updateCount) update\(model.updateCount == 1 ? "" : "s") available" : "Settings")
                }
            }
        } detail: {
            if model.features.enabled.isEmpty {
                ContentUnavailableView {
                    Label("Make Nokcandu yours", systemImage: "slider.horizontal.3")
                } description: {
                    Text("Turn on Remapping in General settings or Streams in Addons. Your saved content is kept.")
                } actions: {
                    Button("Choose Features…") { showSettings("general") }
                }
            } else if model.sidebarTab == .profiles {
                ProfilesTabDetail()
            } else {
                StreamsAddonView { $0.detail() }
            }
        }
        .toolbar {
            ToolbarItem(placement: .principal) { RunningStrip() }
        }
        .modifier(LibrarySheets(model: model))
        .onChange(of: model.showUpdates) { if model.showUpdates { showSettings("updates"); model.showUpdates = false } }
        .overlay(alignment: .bottom) {
            if let b = model.banner {
                BannerView(banner: b) {
                    if model.banner?.id == b.id { model.banner = nil }
                }
                    .padding()
                    .transition(.move(edge: .bottom).combined(with: .opacity))
            }
        }
        .animation(.easeInOut(duration: 0.2), value: model.banner)
    }
}

struct BannerView: View {
    let banner: AppModel.Banner
    let dismiss: () -> Void
    var body: some View {
        HStack(alignment: .top) {
            Image(systemName: banner.isError ? "exclamationmark.triangle.fill" : "checkmark.circle.fill")
                .foregroundStyle(banner.isError ? .orange : .green)
            Text(banner.text).textSelection(.enabled).fixedSize(horizontal: false, vertical: true)
            Spacer()
            Button(action: dismiss) { Image(systemName: "xmark") }.buttonStyle(.borderless)
        }
        .padding(12)
        .frame(maxWidth: 560)
        .background(.regularMaterial, in: RoundedRectangle(cornerRadius: 10))
        .shadow(radius: 4)
        .task(id: banner.id) {
            // An old progress task is cancelled when an error replaces it.
            // Cancellation must never dismiss the new banner; errors stay put.
            guard !banner.isError else { return }
            do { try await Task.sleep(nanoseconds: 5_000_000_000) }
            catch { return }
            guard !Task.isCancelled else { return }
            dismiss()
        }
    }
}

/// Disclosure groups that open from anywhere on their title row, not just the small arrow. The row lights up under
/// the pointer (with a pointing-hand cursor) so it reads as clickable; Space or Return toggles it when focused.
struct WholeRowDisclosureStyle: DisclosureGroupStyle {
    func makeBody(configuration: Configuration) -> some View {
        VStack(alignment: .leading, spacing: 6) {
            DisclosureRowButton(isExpanded: configuration.isExpanded,
                                toggle: { withAnimation(.easeInOut(duration: 0.15)) { configuration.isExpanded.toggle() } }) {
                configuration.label
            }
            if configuration.isExpanded {
                configuration.content.padding(.leading, 18)
            }
        }
    }
}

/// The title row of a `WholeRowDisclosureStyle` group.
private struct DisclosureRowButton<Label: View>: View {
    let isExpanded: Bool
    let toggle: () -> Void
    @ViewBuilder let label: Label
    @State private var hovering = false

    var body: some View {
        Button(action: toggle) {
            HStack(spacing: 6) {
                Image(systemName: "chevron.right")
                    .font(.caption.weight(.bold))
                    .foregroundStyle(hovering ? Color.primary : Color.secondary)
                    .rotationEffect(.degrees(isExpanded ? 90 : 0))
                    .frame(width: 12)
                label
                Spacer(minLength: 0)
            }
            .padding(.vertical, 4)
            .padding(.horizontal, 4)
            .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(hovering ? 0.07 : 0)))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .padding(.horizontal, -4)
        .onHover { inside in
            hovering = inside
            if inside { NSCursor.pointingHand.push() } else { NSCursor.pop() }
        }
        .onDisappear { if hovering { NSCursor.pop(); hovering = false } }
        .accessibilityAddTraits(.isButton)
        .accessibilityValue(isExpanded ? "Expanded" : "Collapsed")
    }
}

/// The sidebar's top edge while scrolled: a soft fade under the title bar rather than a hard line across it.
/// The line itself is the title bar separator AppKit draws over the sidebar once its list scrolls; it's turned
/// off for the window and for each split-view column.
struct SoftTopEdge: ViewModifier {
    func body(content: Content) -> some View {
        let base = content.background(NoTitlebarSeparator())
        if #available(macOS 26.0, *) { base.scrollEdgeEffectStyle(.soft, for: .top) } else { base }
    }
}

private struct NoTitlebarSeparator: NSViewRepresentable {
    func makeNSView(context: Context) -> NSView { Probe() }
    func updateNSView(_ view: NSView, context: Context) { (view as? Probe)?.apply() }

    final class Probe: NSView {
        override func viewDidMoveToWindow() { super.viewDidMoveToWindow(); apply() }
        override func layout() { super.layout(); apply() }
        func apply() {
            guard let window else { return }
            if window.titlebarSeparatorStyle != .none { window.titlebarSeparatorStyle = .none }
            var vc = window.contentViewController
            var seen = 0
            while let c = vc, seen < 8 {
                if let split = c as? NSSplitViewController {
                    for item in split.splitViewItems where item.titlebarSeparatorStyle != .none { item.titlebarSeparatorStyle = .none }
                    break
                }
                vc = c.children.first; seen += 1
            }
            // SwiftUI may host the split view controller deeper; search the whole tree once.
            func walk(_ c: NSViewController) {
                if let split = c as? NSSplitViewController {
                    for item in split.splitViewItems where item.titlebarSeparatorStyle != .none { item.titlebarSeparatorStyle = .none }
                }
                c.children.forEach(walk)
            }
            if let root = window.contentViewController { walk(root) }
        }
    }
}

/// The library window's sheets and alerts, kept apart so the window's own view stays quick to type-check.
struct LibrarySheets: ViewModifier {
    @ObservedObject var model: AppModel
    func body(content: Content) -> some View {
            content
            .sheet(isPresented: $model.showReport) { ReportProblemView().environmentObject(model) }
            .sheet(isPresented: $model.showWelcome) {
                WelcomeView().environmentObject(model)
            }
            .sheet(isPresented: $model.showWhatsNew) { WhatsNewView() }
            .sheet(isPresented: $model.showGamesMoved) { GamesMovedView().environmentObject(model) }
            .sheet(isPresented: $model.showStreamsOptional) { StreamsOptionalView().environmentObject(model) }
            .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                let group = DispatchGroup(); var urls: [URL] = []; let lock = NSLock()
                for p in providers {
                    group.enter()
                    _ = p.loadObject(ofClass: URL.self) { u, _ in if let u { lock.lock(); urls.append(u); lock.unlock() }; group.leave() }
                }
                group.notify(queue: .main) { model.handleDrop(urls) }
                return true
            }
    }
}


/// The green mark for something running through Nokcandu, ringed so it reads on any icon.
struct RunningDot: View {
    var size: CGFloat = 8
    var body: some View {
        Circle().fill(.green).frame(width: size, height: size)
            .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 2))
    }
}

/// "P1" or "P1, 2" beside a toolbar profile once more than one profile is in use.
struct PlayersBadge: View {
    let players: [Int]
    static func text(_ players: [Int], prefix: String = "") -> String {
        players.isEmpty ? "" : prefix + (players.count == 1 ? "Player \(players[0])" : "Players " + players.map(String.init).joined(separator: ", "))
    }
    var body: some View {
        Text("P" + players.map(String.init).joined(separator: ","))
            .font(.caption2.weight(.semibold)).monospacedDigit().foregroundStyle(.secondary)
    }
}

/// Beside the window title, on every tab: what is running through Nokcandu right now. Click one to go to it.
struct RunningStrip: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var addons = Addons.shared
    @ObservedObject var pad = DesktopPad.shared
    @ObservedObject var seats = MacControllerSeats.shared
    @ObservedObject var devices = ControllerDevices.shared
    @State private var profileChoices: [PadProfiles.Profile] = []
    @State private var profileFolders = PadProfileFolders()

    private func loadChoices() {
        profileChoices = PadProfiles.profiles().sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        profileFolders = PadProfileFolders.load()
    }
    /// The profiles to switch to, in the same folders as the sidebar (each folder a submenu).
    private func choices(in folder: String?, current: String) -> AnyView {
        AnyView(Group {
            ForEach(profileFolders.children(of: folder)) { f in
                Menu(f.name) { choices(in: f.id, current: current) }
            }
            ForEach(profileFolders.profiles(in: folder, of: profileChoices)) { p in
                Button { if !pad.switchPlayed(to: p.id) { openProfile(current) } } label: {
                    if p.id == current { Label(p.name, systemImage: "checkmark") } else { Text(p.name) }
                }
                .disabled(p.id == current)
            }
        })
    }

    var body: some View {
        let profile = model.remappingEnabled ? pad.played : nil
        // Every profile in use (GitHub issue 19): the main one, then each one a controller runs on its own at the
        // same time, as the profile list shows them. Player numbers show once there is more than one.
        let inUse = model.remappingEnabled && pad.enabled
            ? PadMacSeats.inUse(mainID: profile?.id, mainKey: seats.mainKey, running: seats.running, slot: devices.slot) : []
        let mainPlayers = profile == nil ? [] : inUse.first?.players ?? []
        let others = inUse.dropFirst(profile == nil ? 0 : 1).compactMap { use in
            profileChoices.first { $0.id == use.id }.map { (profile: $0, players: use.players) }
        }
        let showPlayers = inUse.count > 1
        // Always present (empty when nothing runs), so the profile names stay loaded for chips that appear later.
        let running = addons.runningStream
        ZStack { if running != nil || profile != nil || !others.isEmpty {
            HStack(spacing: 6) {
                if let profile {
                    // The controller profile in use: one click opens it; its menu switches to another profile there.
                    Menu {
                        Button("Edit \(profile.name)") { openProfile(profile.id) }
                        if profile.kind != .other {
                            Divider()
                            Section("Use for \(profile.where)") { choices(in: nil, current: profile.id) }
                        }
                        Divider()
                        Button(pad.enabled ? "Turn Controller Profiles Off" : "Turn Controller Profiles On") { pad.enabled.toggle() }
                    } label: {
                        HStack(spacing: 4) {
                            // The same picture as the profile's row in the sidebar.
                            Group {
                                if let family = profile.icon { ControllerIcon(family: family, width: 20) }
                                else { Image(systemName: "gamecontroller").font(.system(size: 13)).foregroundStyle(Color.accentColor) }
                            }.frame(width: 20, height: 16)
                            Text(profile.name).font(.caption.weight(.medium)).lineLimit(1).truncationMode(.tail).frame(maxWidth: 140, alignment: .leading)
                            if showPlayers, !mainPlayers.isEmpty { PlayersBadge(players: mainPlayers) }
                        }
                        .padding(.horizontal, 7).frame(height: 22)
                        .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                    } primaryAction: { openProfile(profile.id) }
                    .menuStyle(.button).buttonStyle(.plain).menuIndicator(.visible).fixedSize()
                    .help("Controller profile in use: \(profile.name) (\(profile.where)\(PlayersBadge.text(mainPlayers, prefix: ", "))). Click to edit it; the arrow switches to another.")
                    .accessibilityLabel("Controller profile \(profile.name), in use \(profile.where)\(PlayersBadge.text(mainPlayers, prefix: ", "))")
                }
                // The profiles other controllers run on their own at the same time: one click opens each.
                ForEach(others, id: \.profile.id) { other in
                    Button { openProfile(other.profile.id) } label: {
                        HStack(spacing: 4) {
                            Group {
                                if let family = ControllerIcon.chosen(other.profile) { ControllerIcon(family: family, width: 20) }
                                else { Image(systemName: "gamecontroller").font(.system(size: 13)).foregroundStyle(Color.accentColor) }
                            }.frame(width: 20, height: 16)
                            Text(other.profile.name).font(.caption.weight(.medium)).lineLimit(1).truncationMode(.tail).frame(maxWidth: 140, alignment: .leading)
                            PlayersBadge(players: other.players)
                        }
                        .padding(.horizontal, 7).frame(height: 22)
                        .background(Color.accentColor.opacity(0.14), in: RoundedRectangle(cornerRadius: 5))
                    }
                    .buttonStyle(.plain).fixedSize()
                    .help("Controller profile in use: \(other.profile.name) (On the Mac\(PlayersBadge.text(other.players, prefix: ", "))). Click to edit it.")
                    .accessibilityLabel("Controller profile \(other.profile.name), in use On the Mac\(PlayersBadge.text(other.players, prefix: ", "))")
                }
                if (profile != nil || !others.isEmpty) && running != nil { Divider().frame(height: 16) }
                if running != nil { Text("Running").font(.caption).foregroundStyle(.secondary) }
                if let running, let streams = addons.streams {
                    let name = running.name
                    Button { streams.showStream() } label: {
                        Image(systemName: "dot.radiowaves.left.and.right").font(.system(size: 13, weight: .semibold))
                            .frame(width: 22, height: 22)
                            .background(Color.accentColor.opacity(0.18), in: RoundedRectangle(cornerRadius: 5))
                            .overlay(alignment: .bottomTrailing) { RunningDot(size: 7).offset(x: 2, y: 2) }
                    }
                    .buttonStyle(.plain)
                    .help("Streaming \(name)")
                    .accessibilityLabel("Streaming \(name)")
                    .contextMenu {
                        Button("Show Stream") { streams.showStream() }
                        if model.streamsEnabled { Button("Show in Streams") {
                            model.sidebarTab = .streams
                            streams.selectRunningStream()
                        } }
                        Divider()
                        Button("End Stream") { streams.endStream(quitApp: false) }
                        Button("End App on Host") { streams.endStream(quitApp: true) }
                    }
                }
            }
            .padding(.horizontal, 8)
            .accessibilityElement(children: .contain)
            .accessibilityLabel("Running now")
        } }
        .onAppear { loadChoices() }
        .onReceive(NotificationCenter.default.publisher(for: .padProfilesChanged)) { _ in loadChoices() }
        .onReceive(NotificationCenter.default.publisher(for: .padProfileFoldersChanged)) { _ in loadChoices() }
    }

    func openProfile(_ id: String) {
        model.sidebarTab = .profiles
        model.profileSelection = "pad:" + id
        NSApp.activate()
    }

}

/// Controls and Streams, each with its icon before its name. SwiftUI's segmented picker shows a segment's
/// icon or its text, never both, so this is AppKit's own segmented control, which can. When the sidebar is too
/// narrow for the names, the segments show their icons only (names stay as tooltips and for VoiceOver).
struct SidebarTabs: NSViewRepresentable {
    @Binding var selection: AppFeature
    let features: [AppFeature]

    static func title(_ f: AppFeature) -> String { f == .profiles ? "Controls" : "Streams" }

    func makeNSView(context: Context) -> SidebarTabControl {
        let c = SidebarTabControl()
        c.trackingMode = .selectOne
        c.segmentDistribution = .fillEqually
        c.target = context.coordinator
        c.action = #selector(Coordinator.changed(_:))
        c.setContentHuggingPriority(.defaultLow, for: .horizontal)
        c.setContentCompressionResistancePriority(.defaultLow, for: .horizontal)
        c.setAccessibilityLabel("Show")
        return c
    }

    func updateNSView(_ c: SidebarTabControl, context: Context) {
        context.coordinator.parent = self
        let tabs = features.map { SidebarTabControl.Tab(title: Self.title($0), symbol: $0.symbol, tooltip: $0.detail) }
        if c.tabs != tabs { c.tabs = tabs }
        if let i = features.firstIndex(of: selection), c.selectedSegment != i { c.selectedSegment = i }
    }

    /// As wide as offered (never narrower than the icons need), so the sidebar's width decides whether names show.
    func sizeThatFits(_ proposal: ProposedViewSize, nsView c: SidebarTabControl, context: Context) -> CGSize? {
        let height = c.intrinsicContentSize.height
        guard let w = proposal.width, w.isFinite else { return CGSize(width: c.fullWidth, height: height) }
        return CGSize(width: max(w, c.iconWidth), height: height)
    }

    func makeCoordinator() -> Coordinator { Coordinator(self) }
    final class Coordinator: NSObject {
        var parent: SidebarTabs
        init(_ p: SidebarTabs) { parent = p }
        @MainActor @objc func changed(_ c: NSSegmentedControl) {
            guard parent.features.indices.contains(c.selectedSegment) else { return }
            parent.selection = parent.features[c.selectedSegment]
        }
    }
}

/// The sidebar's segmented tabs: icon and name while every name fits, icons only when the control is narrower.
final class SidebarTabControl: NSSegmentedControl {
    struct Tab: Equatable { var title: String; var symbol: String; var tooltip: String }

    var tabs: [Tab] = [] { didSet { rebuild() } }
    /// Widths with names and with icons only, measured when the tabs change. AppKit's own width with names pads
    /// every segment generously (about 290 pt for three, more than the sidebar's usual 260), so `fullWidth` is the
    /// content instead: each segment as wide as the widest icon, gap and name, as the segments are equal.
    private(set) var fullWidth: CGFloat = 0
    private(set) var iconWidth: CGFloat = 0
    private(set) var showsTitles = true
    /// Between a segment's icon and name, and on each side of a segment's content. Small, as AppKit draws the names
    /// untruncated down to about the old 216 pt minimum; names show from about that width (a 236 pt sidebar) up.
    static let gap: CGFloat = 3, padding: CGFloat = 0

    private func rebuild() {
        segmentCount = tabs.count
        let config = NSImage.SymbolConfiguration(pointSize: 11, weight: .regular)
        for (i, t) in tabs.enumerated() {
            let image = NSImage(systemSymbolName: t.symbol, accessibilityDescription: t.title)?.withSymbolConfiguration(config)
            setImage(image, forSegment: i)
            setImageScaling(.scaleProportionallyDown, forSegment: i)
            setToolTip(t.tooltip, forSegment: i)
            setWidth(0, forSegment: i)
            setLabel("", forSegment: i)
        }
        iconWidth = super.intrinsicContentSize.width
        let font = self.font ?? .systemFont(ofSize: NSFont.systemFontSize(for: controlSize))
        let widest = tabs.indices.map { i in
            (image(forSegment: i)?.size.width ?? 0) + Self.gap + (tabs[i].title as NSString).size(withAttributes: [.font: font]).width
        }.max() ?? 0
        fullWidth = max(iconWidth, CGFloat(tabs.count) * (widest.rounded(.up) + 2 * Self.padding))
        for (i, t) in tabs.enumerated() { setLabel(t.title, forSegment: i) }
        showsTitles = true
        applyWidth(bounds.width)
    }

    /// Names only when the widest name fits its equal share of the control.
    private func applyWidth(_ width: CGFloat) {
        guard !tabs.isEmpty else { return }
        let show = width <= 0 || width >= fullWidth - 0.5
        guard show != showsTitles else { return }
        showsTitles = show
        for (i, t) in tabs.enumerated() { setLabel(show ? t.title : "", forSegment: i) }
    }

    override func setFrameSize(_ newSize: NSSize) {
        super.setFrameSize(newSize)
        applyWidth(newSize.width)
    }

    /// The narrowest it can be is the icons' width, whatever is showing; SwiftUI's sizeThatFits gives the rest.
    override var intrinsicContentSize: NSSize { NSSize(width: iconWidth, height: super.intrinsicContentSize.height) }
}

/// Nokcandu's menu-bar icon: the app icon's cornu and controller in their own colours (as the app icon without its
/// tile, 36 px tall for Retina), shown at 18 pt. Not a template, so macOS doesn't tint it. Falls back to a controller
/// symbol.
struct MenuBarIcon: View {
    private static let image: NSImage? = Bundle.main.url(forResource: "MenuBarIcon", withExtension: "png").flatMap { NSImage(contentsOf: $0) }.map {
        $0.isTemplate = false
        $0.size = NSSize(width: 18 * $0.size.width / max($0.size.height, 1), height: 18)
        $0.accessibilityDescription = "Nokcandu"
        return $0
    }
    var body: some View {
        if let image = Self.image { Image(nsImage: image) } else { Image(systemName: "gamecontroller") }
    }
}

/// A page the Streams addon provides, once it's loaded; its download while it's being installed; a note if it
/// couldn't be installed or loaded.
struct StreamsAddonView: View {
    @ObservedObject private var addons = Addons.shared
    @ObservedObject private var loader = AddonLoader.shared
    let page: (StreamsAddon) -> AnyView

    var body: some View {
        if let streams = addons.streams { page(streams) }
        else if loader.streamsInstalling {
            // The first launch after an update that didn't bring Streams along, or just after Install.
            VStack(spacing: 12) {
                ProgressView()
                Text("Installing Streams").font(.title3.weight(.semibold))
                Text(loader.streamsInstallStatus ?? "").font(.callout).foregroundStyle(.secondary)
            }.frame(maxWidth: .infinity, maxHeight: .infinity)
        } else {
            ContentUnavailableView {
                Label("Streams isn't available", systemImage: "exclamationmark.triangle")
            } description: {
                Text(loader.streamsProblem ?? "Streams is loading.")
            } actions: {
                if AddonLoader.streamsPin != nil, !loader.streamsInstalled {
                    Button("Try Again") { loader.installStreams() }
                }
            }
        }
    }
}
