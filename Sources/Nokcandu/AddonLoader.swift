import AppKit
import Foundation
import NokcanduCore
import NokcanduAddonKit

/// Loads first-party addons (docs/plugin-architecture.md, section 6). Streams is a separate download since phase 1c:
/// `AddonStore` installs the release's `Nokcandu-Streams-<version>.zip` (pinned by SHA-256 in the app's Info.plist)
/// into Application Support when Streams is turned on, and this loads it only while it's on: a remapper-only
/// installation never downloads or maps any streaming code. Before loading, the bundle must have been made for this
/// app version and build and signed by the app's signer, wherever it came from.
@MainActor final class AddonLoader: ObservableObject {
    static let shared = AddonLoader()

    static let streamsBundleName = AddonStore.streamsBundleName
    /// The principal class, for a development run that loads the library straight from the build folder.
    static let streamsClassName = "NokcanduStreamsAddon"

    /// Why Streams couldn't be loaded or installed, if it couldn't (shown in Settings › Addons and on its page).
    @Published private(set) var streamsProblem: String?
    /// While Streams is being downloaded and installed: what's happening.
    @Published private(set) var streamsInstallStatus: String?
    /// Bytes of Streams on disk (every installed version), for Settings › Addons.
    @Published private(set) var streamsInstalledSize: Int64 = AddonStore.installedSize()
    private var loaded: StreamsAddon?
    private var started = false
    private var installTask: Task<Void, Never>?
    private var repairTried = false

    var streamsInstalling: Bool { installTask != nil }
    /// This app's Streams download (nil in a development run of the bare executable).
    static var streamsPin: AddonStore.Pin? { AddonStore.Pin(info: Bundle.main.infoDictionary ?? [:]) }
    /// Whether the code is here: loaded, or installed for this version and build.
    var streamsInstalled: Bool { loaded != nil || Self.streamsLocation() != nil }

    /// Turns Streams on (installing it if it isn't installed for this version yet, then loading it the first time) or
    /// off. Off stops it; its code stays loaded until the app quits, and a stream that's running keeps running until
    /// it's ended. This also installs Streams at the first launch of a new version for anyone who has it on, when the
    /// update didn't download it already (an update from a version before phase 1c, a drag-and-drop install).
    func setStreams(on: Bool) {
        Addons.shared.remapper = Addons.shared.remapper ?? AppRemapperServices.shared
        if on {
            if loaded == nil, Self.streamsLocation() == nil, Self.streamsPin != nil { installStreams(); return }
            guard let s = loaded ?? loadStreams() else {
                // An installed copy that fails its checks (damaged, or replaced by hand) is downloaded again, once.
                if Self.streamsPin != nil, !repairTried { repairTried = true; installStreams() }
                return
            }
            if !started { s.start(); started = true }
        } else if let s = loaded, started {
            s.stop(); started = false
        }
    }

    /// Downloads and installs Streams for this version, then loads and starts it if it's (still) on.
    func installStreams() {
        guard installTask == nil, let pin = Self.streamsPin else { return }
        streamsProblem = nil
        streamsInstallStatus = "Preparing to download Streams…"
        let app = Bundle.main.bundleURL
        installTask = Task { [weak self] in
            do {
                try await AddonStore.installStreams(pin, app: app) { message in
                    Task { @MainActor in if self?.installTask != nil { self?.streamsInstallStatus = message } }
                }
                guard let self, !Task.isCancelled else { return }
                self.finishInstall()
                if AppFeatures.current.contains(.streams) { self.setStreams(on: true) }
            } catch {
                guard let self, !Task.isCancelled else { return }
                self.finishInstall()
                self.streamsProblem = error.localizedDescription
                NSLog("Nokcandu: Streams not installed: %@", error.localizedDescription)
            }
        }
        objectWillChange.send()
    }

    private func finishInstall() {
        installTask = nil
        streamsInstallStatus = nil
        streamsInstalledSize = AddonStore.installedSize()
    }

    /// Settings › Addons › Remove: Streams is turned off first (`AppModel.setFeatures`); its code is deleted, and its
    /// saved data too only when asked. The loaded code stays mapped until the app quits.
    func removeStreams(alsoData: Bool) {
        installTask?.cancel(); finishInstall()
        repairTried = false
        do { try AddonStore.removeStreams() } catch { streamsProblem = error.localizedDescription }
        if alsoData { AddonStore.removeStreamsData() }
        streamsProblem = nil
        streamsInstalledSize = AddonStore.installedSize()
        objectWillChange.send()
    }

    /// Loads Streams without starting it, for the UI check.
    static func streamsForCheck() -> StreamsAddon? {
        Addons.shared.remapper = Addons.shared.remapper ?? AppRemapperServices.shared
        return shared.loaded ?? shared.loadStreams()
    }

    /// Where Streams is: installed in Application Support for this version and build; in a build that has no
    /// download (made before phase 1c, or by hand without one) inside the app; in a development run of the bare
    /// executable (`swift run`, the UI and mapping checks) the library in the build folder. An app bundle never falls
    /// back to a loose library.
    static func streamsLocation() -> URL? {
        if Bundle.main.bundleIdentifier != nil {
            if let pin = streamsPin { return AddonStore.installedStreams(for: pin) }
            let inside = Bundle.main.builtInPlugInsURL?.appendingPathComponent(streamsBundleName)
            return inside.flatMap { FileManager.default.fileExists(atPath: $0.path) ? $0 : nil }
        }
        guard let exe = Bundle.main.executableURL else { return nil }
        let dylib = exe.deletingLastPathComponent().appendingPathComponent("libNokcanduStreams.dylib")
        return FileManager.default.fileExists(atPath: dylib.path) ? dylib : nil
    }

    /// A development library older than the shared library it was built against may expect other types (no
    /// library evolution), so it's refused rather than loaded: `swift build` rebuilds both.
    static func checkDevelopmentLibrary(_ dylib: URL) throws {
        let core = dylib.deletingLastPathComponent().appendingPathComponent("libNokcanduCore.dylib")
        func modified(_ u: URL) -> Date? { (try? u.resourceValues(forKeys: [.contentModificationDateKey]))?.contentModificationDate }
        if let a = modified(dylib), let b = modified(core), a < b {
            throw NokError("libNokcanduStreams.dylib is older than libNokcanduCore.dylib. Run swift build (all products) and try again.")
        }
    }

    private func loadStreams() -> StreamsAddon? {
        do {
            let s = try Self.load(from: Self.streamsLocation())
            loaded = s; streamsProblem = nil
            Addons.shared.setStreams(s)
            // The previous version's addon stays, for going back to it; older ones go.
            if let pin = Self.streamsPin { AddonStore.prune(keeping: pin); streamsInstalledSize = AddonStore.installedSize() }
            return s
        } catch {
            streamsProblem = error.localizedDescription
            NSLog("Nokcandu: Streams not loaded: %@", error.localizedDescription)
            return nil
        }
    }

    static func load(from location: URL?) throws -> StreamsAddon {
        guard let location else {
            throw NokError(streamsPin != nil
                ? "Streams isn't installed. Install it in Settings › Addons."
                : "Streams isn't part of this copy of Nokcandu (\(streamsBundleName) is missing). Reinstall Nokcandu.")
        }
        let app = Bundle.main.bundleURL
        if location.pathExtension == "dylib" {
            // Development: the library from the same build, next to the executable.
            try checkDevelopmentLibrary(location)
            try AppSigner.checkAddon(location, app: app)
            guard dlopen(location.path, RTLD_NOW | RTLD_LOCAL) != nil else {
                throw NokError("Streams couldn't be loaded: \(String(cString: dlerror()))")
            }
            guard let type = NSClassFromString(streamsClassName) as? StreamsAddon.Type else {
                throw NokError("Streams was loaded but has no \(streamsClassName).")
            }
            return type.init()
        }
        guard FileManager.default.fileExists(atPath: location.path) else {
            throw NokError("Streams isn't part of this copy of Nokcandu (\(streamsBundleName) is missing). Reinstall Nokcandu.")
        }
        guard let bundle = Bundle(url: location) else { throw NokError("\(location.lastPathComponent) isn't a bundle.") }
        try checkVersion(bundle)
        try AppSigner.checkAddon(location, app: app)
        do { try bundle.loadAndReturnError() } catch {
            throw NokError("Streams couldn't be loaded: \(error.localizedDescription)")
        }
        guard let type = bundle.principalClass as? StreamsAddon.Type else {
            throw NokError("\(location.lastPathComponent) has no Streams entry point.")
        }
        return type.init()
    }

    /// The addon must have been built with this app (AddonManifest).
    static func checkVersion(_ bundle: Bundle, app: Bundle = .main) throws {
        if let problem = AddonManifest.mismatch(addon: bundle.infoDictionary ?? [:], app: app.infoDictionary ?? [:],
                                                name: bundle.bundleURL.lastPathComponent) { throw NokError(problem) }
    }
}
