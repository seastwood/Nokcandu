import SwiftUI
import AppKit
import UniformTypeIdentifiers
import NokcanduCore
import NokcanduAddonKit

/// The app's state shared by its windows: which features show, the selected tab and profile, Nokcandu's own updates,
/// the welcome and messages.
@MainActor
final class AppModel: ObservableObject {
    @Published var activity: [Activity] = []
    @Published var banner: Banner?
    @Published var unseenErrors = 0
    @Published var showWhatsNew = false { didSet { if oldValue && !showWhatsNew { presentNextNoticeLater() } } }
    /// "profiles" is the Controls tab; its saved name predates the rename.
    typealias SidebarTab = AppFeature
    @Published private(set) var features = AppFeatures.current
    @Published private(set) var updatePreferences = UpdateNoticePreferences(defaults: .standard)
    @Published private(set) var updateNotices: [UpdateNotice] = []
    private var featureServicesReady = UserDefaults.standard.bool(forKey: "welcomeDone")
    var remappingEnabled: Bool { featureServicesReady && features.contains(.profiles) }
    var streamsEnabled: Bool { featureServicesReady && features.contains(.streams) }
    @Published var sidebarTab: SidebarTab = SidebarTab(rawValue: UserDefaults.standard.string(forKey: "sidebarTab") ?? "") ?? .profiles {
        didSet {
            if let visible = features.selection(sidebarTab), visible != sidebarTab { sidebarTab = visible }
            if !Self.inert { UserDefaults.standard.set(sidebarTab.rawValue, forKey: "sidebarTab") }
        }
    }
    /// Selected in the Profiles tab: "pad:<id>", "keys:<id>" or "mac".
    @Published var profileSelection: String? = "mac"
    @Published var showUpdates = false
    @Published var showReport = false
    /// The welcome opens once on a new installation, at the choice of Remapping or Streaming.
    @Published var showWelcome = !UserDefaults.standard.bool(forKey: "welcomeDone")
    /// Once, for people who had Windows games in Nokcandu 0.16 or earlier: where they went (Nokcandu-Launcher).
    @Published var showGamesMoved = false { didSet { if oldValue && !showGamesMoved { presentNextNoticeLater() } } }
    /// Once, for people who streamed before Streams became an optional addon: they may turn it off in Settings › Addons.
    @Published var showStreamsOptional = false
    /// A newer Nokcandu on GitHub Releases, if any.
    @Published var appUpdate: AppUpdate.Release? = AppUpdateAvailability.load(defaults: .standard, currentVersion: AppUpdate.currentVersion) { didSet { recountUpdates() } }

    struct Banner: Identifiable, Equatable {
        let id = UUID()
        var text: String
        var isError: Bool
    }

    /// Layout checks (`--ui-check`) make a model that starts nothing, reads nothing and saves nothing.
    static var inert = false

    init() {
        if Self.inert { return }
        if featureServicesReady { ControllerOwnershipCoordinator.shared.start() }
        if let visible = features.selection(sidebarTab) { sidebarTab = visible }
        if featureServicesReady { DesktopPad.shared.start(); PadDSUBridge.shared.configure(); ControllerOverlay.shared.start(); Routines.shared.watchShortcuts(); DualSenseEffects.shared.start()
            // Rumble a launcher game asks for on controllers only Nokcandu can rumble (docs/launcher-connection.md).
            ControllerRumbleRouter.shared.start() }
        // Streams is an addon: loaded at launch only when it's on (later, when it's turned on: setFeatures).
        if streamsEnabled { AddonLoader.shared.setStreams(on: true) }
        Notifier.shared.start()
        // A keyboard layout left on by an earlier Nokcandu that crashed during a stream: put the keyboard back.
        Task.detached(priority: .utility) { KeyRemap.recoverIfStale() }
        showWhatsNew = !showWelcome && WhatsNew.shouldShow()
        // One sheet at a time (two set together on the same view show only one): What's New, then the Games notice,
        // then the Streams notice, each after the previous one closes.
        if !showWhatsNew { presentNextNoticeIfDue() }
        if let crash = NokcanduCrashReports.checkAtLaunch() {
            let when = crash.date.formatted(date: .abbreviated, time: .shortened)
            let more = crash.count > 1 ? " (\(crash.count) times since the last launch)" : ""
            remember("Nokcandu quit unexpectedly on \(when)\(more). macOS kept a report: ~/Library/Logs/DiagnosticReports/\(crash.url.lastPathComponent). Attach it when you report the problem.", isError: true)
        }
        let replacementFailure = AppRollback.root.appendingPathComponent("last-failure.txt")
        if let text = try? String(contentsOf: replacementFailure, encoding: .utf8) {
            fail(NokError("Nokcandu version change: " + text))
            try? FileManager.default.removeItem(at: replacementFailure)
        }
        let lastAppCheck = UserDefaults.standard.object(forKey: "lastAppUpdateCheck") as? Date ?? .distantPast
        if Date().timeIntervalSince(lastAppCheck) > 86_400 {
            Task { await checkForUpdates(quiet: true) }
        }
        recountUpdates()
    }

    // MARK: Drag and drop

    /// Dropped controller profiles and routines are imported (each shown for review first).
    func handleDrop(_ urls: [URL]) {
        switch DropToAdd.classify(urls) {
        case .controllerProfiles(let files): ProfileActions.importFiles(files, model: self)
        case .routines(let files): RoutineActions.importFiles(files, model: self)
        case .unknown(let why): fail(NokError(why))
        }
    }

    // MARK: Updates

    func checkForUpdates(quiet: Bool = false) async {
        do {
            appUpdate = try await AppUpdate.check()
            AppUpdateAvailability.save(appUpdate, defaults: .standard)
            UserDefaults.standard.set(Date(), forKey: "lastAppUpdateCheck")
        } catch { if !quiet { fail(error) } }
        recountUpdates()
        if !quiet { say(appUpdate == nil ? "Nokcandu is up to date." : "Nokcandu \(appUpdate!.version) is available.") }
    }

    @Published private(set) var updateSummary = UpdateNoticeSummary(notices: [], preferences: UpdateNoticePreferences())
    var updateCount: Int { updateSummary.count }
    func recountUpdates() {
        updateNotices = appUpdate.map { [UpdateNotice.app($0)] } ?? []
        updateSummary = UpdateNoticeSummary(notices: updateNotices, preferences: updatePreferences)
    }
    func ignoreUpdate(_ notice: UpdateNotice, _ ignored: Bool = true) {
        updatePreferences.setIgnored(notice, ignored)
        updatePreferences.save(to: .standard)
        updateSummary = UpdateNoticeSummary(notices: updateNotices, preferences: updatePreferences)
    }
    func restoreUpdateNotices() {
        updatePreferences.reset(); updatePreferences.save(to: .standard)
        updateSummary = UpdateNoticeSummary(notices: updateNotices, preferences: updatePreferences)
    }

    // MARK: Features

    func finishFeatureWelcome(_ selection: AppFeatures) {
        UserDefaults.standard.set(true, forKey: AppFeatures.welcomeDoneKey)
        // The welcome already presents Streams as optional, so the notice for earlier installations isn't needed.
        StreamsOptionalNotice.markShown(defaults: .standard)
        setFeatures(selection)
    }

    /// One sheet at a time: the Games notice waits for the welcome and What's New, the Streams notice for those and
    /// the Games notice.
    private func presentNextNoticeIfDue() {
        guard !Self.inert, !showWelcome, !showWhatsNew, !showGamesMoved, !showStreamsOptional else { return }
        if GamesMovedNotice.shouldShow(defaults: .standard) { showGamesMoved = true }
        else if StreamsOptionalNotice.shouldShow(defaults: .standard) { showStreamsOptional = true }
    }
    private func presentNextNoticeLater() {
        // After the closing sheet's animation, so SwiftUI doesn't drop the next one.
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { [weak self] in self?.presentNextNoticeIfDue() }
    }

    func setFeatures(_ next: AppFeatures) {
        let firstSetup = !featureServicesReady
        let previous = features
        guard next != previous || firstSetup else { return }
        featureServicesReady = true
        features = next; features.save(to: .standard)
        ControllerOwnershipCoordinator.shared.start()
        DesktopPad.shared.start()
        if let visible = features.selection(sidebarTab) { sidebarTab = visible }
        // Streams is loaded only once it's on; turning it off stops it (a running stream keeps going until ended).
        AddonLoader.shared.setStreams(on: streamsEnabled)
        if firstSetup { PadDSUBridge.shared.configure(); ControllerOverlay.shared.start() }
        DesktopPad.shared.evaluate(force: true)
        if firstSetup { SteamControllerUSB.shared.updateFeatureVisibility() }
    }

    /// nokcandu:// links: a shared controller profile (Share → Copy Link).
    func openURL(_ url: URL) {
        if url.scheme == "nokcandu", url.host == PadProfileLink.host { ProfileActions.openLink(url, model: self); return }
        if url.scheme == "nokcandu" { say("Windows games, game stores and game recipes moved to Nokcandu-Launcher.") }
    }

    // MARK: Layout checks

    /// Worst-case state for `--ui-check`: every feature, warnings showing.
    func fillForLayoutCheck() {
        featureServicesReady = true
        features = AppFeatures(enabled: Set(AppFeature.allCases))
    }

    // MARK: Messages

    func say(_ text: String) { banner = Banner(text: text, isError: false); remember(text, isError: false) }
    func fail(_ error: Error) { banner = Banner(text: error.localizedDescription, isError: true); remember(error.localizedDescription, isError: true) }

    // MARK: Recent activity (messages stay readable after their banner fades)

    struct Activity: Identifiable, Equatable {
        let id = UUID()
        var date = Date()
        var text: String
        var isError: Bool
    }
    private func remember(_ text: String, isError: Bool) {
        activity.removeAll { $0.text == text }
        activity.insert(Activity(text: text, isError: isError), at: 0)
        if activity.count > 30 { activity.removeLast(activity.count - 30) }
        if isError { unseenErrors += 1 }
    }

    func reveal(_ url: URL) { NSWorkspace.shared.activateFileViewerSelecting([url]) }
}
