import AppKit
import Foundation
import NokcanduCore
import NokcanduAddonKit

/// Loads first-party addons (docs/plugin-architecture.md, section 6). Streams ships inside the app as
/// Contents/PlugIns/Streams.nokaddon and is loaded only when it's turned on: a remapper-only installation never maps
/// any streaming code. The loader takes the bundle's location as given, so a later version can load the same bundle
/// from a download (Application Support) with the same checks: the app version it was built with, and its signer.
@MainActor final class AddonLoader: ObservableObject {
    static let shared = AddonLoader()

    static let streamsBundleName = "Streams.nokaddon"
    /// The principal class, for a development run that loads the library straight from the build folder.
    static let streamsClassName = "NokcanduStreamsAddon"

    /// Why Streams couldn't be loaded, if it couldn't (shown in Settings › Addons).
    @Published private(set) var streamsProblem: String?
    private var loaded: StreamsAddon?
    private var started = false

    /// Turns Streams on (loading it the first time) or off. Off stops it; its code stays loaded until the app quits,
    /// and a stream that's running keeps running until it's ended.
    func setStreams(on: Bool) {
        Addons.shared.remapper = Addons.shared.remapper ?? AppRemapperServices.shared
        if on {
            guard let s = loaded ?? loadStreams() else { return }
            if !started { s.start(); started = true }
        } else if let s = loaded, started {
            s.stop(); started = false
        }
    }

    /// Loads Streams without starting it, for the UI check.
    static func streamsForCheck() -> StreamsAddon? {
        Addons.shared.remapper = Addons.shared.remapper ?? AppRemapperServices.shared
        return shared.loaded ?? shared.loadStreams()
    }

    /// Where Streams is: inside the app, or in a development run of the bare executable (`swift run`, the UI and
    /// mapping checks) the library in the build folder. An app bundle never falls back to a loose library.
    static func streamsLocation() -> URL? {
        if Bundle.main.bundleIdentifier != nil {
            return Bundle.main.builtInPlugInsURL?.appendingPathComponent(streamsBundleName)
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
            return s
        } catch {
            streamsProblem = error.localizedDescription
            NSLog("Nokcandu: Streams not loaded: %@", error.localizedDescription)
            return nil
        }
    }

    static func load(from location: URL?) throws -> StreamsAddon {
        guard let location else {
            throw NokError("Streams isn't part of this copy of Nokcandu (\(streamsBundleName) is missing). Reinstall Nokcandu.")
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
