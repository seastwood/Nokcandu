import AppKit
import Combine
import SwiftUI
import NokcanduCore
import NokcanduAddonKit

/// The remapper's services (controller profiles, controllers, feedback), provided by the app.
@MainActor var remapper: RemapperServices { Addons.shared.remapper }

/// Republishes changes to the remapper's profile settings (on/off, the profile used everywhere), for views that
/// show what a stream's controller routing does.
@MainActor final class ProfileSettingsChanges: ObservableObject {
    static let shared = ProfileSettingsChanges()
    private var token: AnyCancellable?
    private init() {
        token = remapper.profileSettingsWillChange.sink { [weak self] in self?.objectWillChange.send() }
    }
}

/// The Streams addon's principal class (`NSPrincipalClass` in Streams.nokaddon's Info.plist): what the app sees of
/// Streams. Everything else in this module is internal to the addon.
@objc(NokcanduStreamsAddon)
@MainActor public final class NokcanduStreamsAddon: NSObject, StreamsAddon {
    private var running: AnyCancellable?

    public required override init() { super.init() }

    public func start() {
        // The bar at the bottom of the window and the profile chosen for a stream follow the running stream.
        running = StreamsModel.shared.objectWillChange.sink { _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { Self.publishRunning() } }
        }
        Self.publishRunning()
    }

    public func stop() {
        StreamsModel.shared.stopWatching()
    }

    public func appWillTerminate() {
        StreamsModel.shared.endStreamForQuit()
        StreamKeyLayout.shared.stop()
    }

    private static func publishRunning() {
        let m = StreamsModel.shared
        let now = m.running.map { RunningStream(hostID: $0.hostID, profileID: $0.profileID, name: m.streamName ?? "Stream") }
        if Addons.shared.runningStream != now { Addons.shared.runningStream = now }
    }

    public func sidebar() -> AnyView { AnyView(StreamsSidebar()) }
    public func detail() -> AnyView { AnyView(StreamsDetail()) }
    public func menuBarSection() -> AnyView { AnyView(StreamMenuBarSection()) }
    public func commands() -> AnyView { AnyView(StreamCommands()) }
    public func showStream() { StreamsModel.shared.showStream() }
    public func endStream(quitApp: Bool) { StreamsModel.shared.endStream(quitApp: quitApp) }
    public func selectRunningStream() {
        let m = StreamsModel.shared
        if let r = m.running { m.selectedHost = r.hostID; m.selectedProfile = r.profileID }
    }
    public func endStreamBeforeQuit(then done: @escaping () -> Void) -> Bool {
        StreamsModel.shared.endStreamBeforeQuit(then: done)
    }
    public func controllerProfileID(streamProfile id: String) -> String?? {
        StreamsModel.shared.profile(id).map { $0.controller.profileID }
    }
    @discardableResult public func setControllerProfileID(_ profileID: String?, streamProfile id: String) -> Bool {
        guard var p = StreamsModel.shared.profile(id) else { return false }
        p.controller.profileID = profileID
        StreamsModel.shared.setProfile(p)
        return true
    }
    public func log(_ line: String) { StreamLog.shared.add(line) }

    public func uiCheckPages() -> [(String, AnyView)] {
        var host = StreamHost(id: "nokcandu-ui-check", name: "A Host With A Rather Long Name For Checking Layout")
        host.apps = [StreamApp(id: 1, name: "Desktop")]
        var stream = StreamProfile(id: "nokcandu-ui-check", hostID: host.id, name: "A Stream Profile With A Long Name")
        stream.video.renderer = .metal; stream.video.vrr = true
        return [
            ("stream profile page", AnyView(StreamProfileEditor(profile: stream, host: host))),
            ("PlayStation risk notice", AnyView(PlayStationRiskNotice(onCancel: {}))),
            ("PlayStation risk notice, read again", AnyView(PlayStationRiskNotice(onDone: {}).frame(width: 440))),
        ]
    }
}
