// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// Downloaded addons (docs/plugin-architecture.md, section 6). Since phase 1c Streams isn't part of the app: each
/// release publishes `Nokcandu-Streams-<version>.zip` next to its DMG, and the app built in the same run records the
/// zip's SHA-256 and size in its Info.plist (`Pin`). Nokcandu installs only a zip with exactly that checksum, then
/// checks the bundle's manifest (the app version and build it was made with) and its signer before using it, so the
/// place it was downloaded from doesn't need to be trusted.
///
/// Each version goes in its own folder, `Addons/Streams/<version>-<build>/Streams.nokaddon`, so an update can
/// download the next version's addon while the current one is loaded, and going back to the previous version finds
/// its addon still there.
public enum AddonStore {
    public static let streamsBundleName = "Streams.nokaddon"
    /// Info.plist keys build-app.sh writes into the app: the SHA-256 (lowercase hex) and byte size of the Streams zip
    /// built with it.
    public static let streamsSHA256Key = "NokcanduStreamsSHA256"
    public static let streamsSizeKey = "NokcanduStreamsSize"
    /// Development: a folder holding `Nokcandu-Streams-<version>.zip` to install from instead of the GitHub release
    /// (build-app.sh --install sets it to the build folder). The pinned checksum and the signer check still apply.
    public static let sourceOverrideKey = "NokcanduAddonSource"

    public static func streamsAssetName(version: String) -> String { "Nokcandu-Streams-\(version).zip" }
    public static var root: URL { NokPaths.support.appendingPathComponent("Addons", isDirectory: true) }
    public static func streamsFolder(root: URL = root) -> URL { root.appendingPathComponent("Streams", isDirectory: true) }

    /// What the app records about the Streams addon built with it.
    public struct Pin: Equatable, Sendable {
        public var version: String
        public var build: String
        public var sha256: String
        public var size: Int64
        public init(version: String, build: String, sha256: String, size: Int64) {
            self.version = version; self.build = build; self.sha256 = sha256.lowercased(); self.size = size
        }
        /// From an app's Info.plist; nil for an app that has no downloadable Streams (a version before 1c, which
        /// carries Streams inside, or a development run).
        public init?(info: [String: Any]) {
            guard let v = info["CFBundleShortVersionString"] as? String, let b = info["CFBundleVersion"] as? String,
                  let sha = info[AddonStore.streamsSHA256Key] as? String, sha.count == 64,
                  sha.allSatisfy(\.isHexDigit) else { return nil }
            let size = (info[AddonStore.streamsSizeKey] as? NSNumber)?.int64Value
                ?? (info[AddonStore.streamsSizeKey] as? String).flatMap { Int64($0) } ?? 0
            self.init(version: v, build: b, sha256: sha, size: size)
        }
        public var folderName: String { "\(version)-\(build)" }
        /// The manifest an addon made for this app carries (AddonManifest).
        var appInfo: [String: Any] { ["CFBundleShortVersionString": version, "CFBundleVersion": build] }
    }

    public static func streamsBundle(for pin: Pin, root: URL = root) -> URL {
        streamsFolder(root: root).appendingPathComponent(pin.folderName, isDirectory: true).appendingPathComponent(streamsBundleName)
    }
    /// The installed addon for this app, if it's there (not yet checked: the loader checks before loading).
    public static func installedStreams(for pin: Pin, root: URL = root) -> URL? {
        let url = streamsBundle(for: pin, root: root)
        return FileManager.default.fileExists(atPath: url.appendingPathComponent("Contents/Info.plist").path) ? url : nil
    }
    /// Whether any version of Streams is installed (an update then downloads the matching one).
    public static func hasInstalledStreams(root: URL = root) -> Bool {
        !installedVersions(root: root).isEmpty
    }
    static func installedVersions(root: URL) -> [URL] {
        let folder = streamsFolder(root: root)
        return ((try? FileManager.default.contentsOfDirectory(at: folder, includingPropertiesForKeys: [.contentModificationDateKey])) ?? [])
            .filter { !$0.lastPathComponent.hasPrefix(".") && FileManager.default.fileExists(atPath: $0.appendingPathComponent(streamsBundleName).path) }
    }

    /// Where the zip for `pin` comes from: the development folder, or the GitHub release of that version.
    public static func streamsURL(for pin: Pin, source: URL? = sourceOverride) -> URL {
        let name = streamsAssetName(version: pin.version)
        if let source { return source.appendingPathComponent(name) }
        return URL(string: "https://github.com/\(AppUpdate.repo)/releases/download/v\(pin.version)/\(name)")!
    }
    public static var sourceOverride: URL? {
        guard let path = UserDefaults.standard.string(forKey: sourceOverrideKey), !path.isEmpty else { return nil }
        return URL(fileURLWithPath: (path as NSString).expandingTildeInPath, isDirectory: true)
    }

    /// Downloads, verifies and installs the Streams addon for the app described by `pin` (signed like `app`), and
    /// returns the installed bundle. An installed copy that passes the checks is kept. Nothing is left behind when a
    /// check fails, and an installed copy is only replaced by one that passed every check.
    @discardableResult
    public static func installStreams(_ pin: Pin, app: URL, source: URL? = sourceOverride, root: URL = root,
                                      log: @escaping @Sendable (String) -> Void = { _ in }) async throws -> URL {
        let fm = FileManager.default
        let final = streamsBundle(for: pin, root: root)
        if let existing = installedStreams(for: pin, root: root), (try? check(existing, pin: pin, app: app)) != nil { return existing }

        let folder = streamsFolder(root: root)
        try NokPaths.ensure(folder)
        let work = folder.appendingPathComponent(".incoming-\(UUID().uuidString)", isDirectory: true)
        try NokPaths.ensure(work)
        defer { try? fm.removeItem(at: work) }

        let zip = work.appendingPathComponent(streamsAssetName(version: pin.version))
        let url = streamsURL(for: pin, source: source)
        log(pin.size > 0 ? "Downloading Streams (\(ByteCountFormatter.string(fromByteCount: pin.size, countStyle: .file)))…" : "Downloading Streams…")
        if url.isFileURL {
            guard fm.fileExists(atPath: url.path) else { throw NokError("\(url.lastPathComponent) isn't in \(url.deletingLastPathComponent().path).") }
            try fm.copyItem(at: url, to: zip)
        } else {
            var request = URLRequest(url: url)
            request.setValue("Nokcandu/\(pin.version)", forHTTPHeaderField: "User-Agent")
            request.timeoutInterval = 60
            let (tmp, response) = try await URLSession.shared.download(for: request)
            let code = (response as? HTTPURLResponse)?.statusCode ?? 0
            guard code == 200 else {
                try? fm.removeItem(at: tmp)
                throw NokError(code == 404
                    ? "Streams for Nokcandu \(pin.version) isn't published yet. Try again later."
                    : "Downloading Streams failed (\(code)). Check your connection and try again.")
            }
            try fm.moveItem(at: tmp, to: zip)
        }
        guard (try? Hashing.sha256(file: zip)) == pin.sha256 else {
            throw NokError("The Streams download didn't match the checksum this version of Nokcandu expects, so it wasn't installed.")
        }
        log("Installing Streams…")
        let unpacked = work.appendingPathComponent("unpacked", isDirectory: true)
        let ditto = try await Shell.runAsync("/usr/bin/ditto", ["-x", "-k", zip.path, unpacked.path], timeout: 120)
        guard ditto.ok else { throw NokError("The Streams download couldn't be unpacked.") }
        let bundle = unpacked.appendingPathComponent(streamsBundleName)
        try check(bundle, pin: pin, app: app)

        try NokPaths.ensure(final.deletingLastPathComponent())
        if fm.fileExists(atPath: final.path) { try fm.removeItem(at: final) }
        try fm.moveItem(at: bundle, to: final)
        log("Streams installed.")
        return final
    }

    /// The checks the loader applies too: a bundle made for this app version and build, signed by the app's signer.
    public static func check(_ bundle: URL, pin: Pin, app: URL) throws {
        guard let info = NSDictionary(contentsOf: bundle.appendingPathComponent("Contents/Info.plist")) as? [String: Any] else {
            throw NokError("\(streamsBundleName) has no Info.plist.")
        }
        if let problem = AddonManifest.mismatch(addon: info, app: pin.appInfo, name: streamsBundleName) { throw NokError(problem) }
        try AppSigner.checkAddon(bundle, app: app)
    }

    /// Removes every installed version of Streams (its code only).
    public static func removeStreams(root: URL = root) throws {
        let folder = streamsFolder(root: root)
        if FileManager.default.fileExists(atPath: folder.path) { try FileManager.default.removeItem(at: folder) }
    }

    /// Keeps the addon for `pin` and the newest other version (the one to go back to), and removes the rest.
    public static func prune(keeping pin: Pin, root: URL = root) {
        let date = { (u: URL) in (try? u.resourceValues(forKeys: [.contentModificationDateKey]).contentModificationDate) ?? .distantPast }
        let others = installedVersions(root: root).filter { $0.lastPathComponent != pin.folderName }.sorted { date($0) > date($1) }
        for old in others.dropFirst() { try? FileManager.default.removeItem(at: old) }
        // Downloads that were interrupted (the app quit while unpacking).
        let folder = streamsFolder(root: root)
        for name in (try? FileManager.default.contentsOfDirectory(atPath: folder.path)) ?? [] where name.hasPrefix(".incoming-") {
            try? FileManager.default.removeItem(at: folder.appendingPathComponent(name))
        }
    }

    /// Bytes on disk of every installed version.
    public static func installedSize(root: URL = root) -> Int64 {
        guard let e = FileManager.default.enumerator(at: streamsFolder(root: root), includingPropertiesForKeys: [.totalFileAllocatedSizeKey]) else { return 0 }
        var total: Int64 = 0
        for case let u as URL in e { total += Int64((try? u.resourceValues(forKeys: [.totalFileAllocatedSizeKey]).totalFileAllocatedSize) ?? 0) }
        return total
    }

    /// What Streams saves (the same paths as StreamLibrary, StreamClient, PlayStationStreams and StreamIcons in the
    /// addon): paired PCs, the pairing identity, PlayStation registrations and keys, and stream icons. Controller
    /// profiles, including those used in streams, belong to the remapper and stay.
    public static func streamsDataLocations(support: URL = NokPaths.support) -> [URL] {
        [support.appendingPathComponent("streams.json"),
         support.appendingPathComponent("Streams", isDirectory: true),
         support.appendingPathComponent("Stream Icons", isDirectory: true)]
    }
    public static let streamsDefaultsKeys = ["playStationAccountID"]

    /// Moves Streams' saved data to the Trash (so it can still be recovered), for "Also remove its data".
    public static func removeStreamsData(support: URL = NokPaths.support, defaults: UserDefaults = .standard) {
        for url in streamsDataLocations(support: support) where FileManager.default.fileExists(atPath: url.path) {
            if (try? FileManager.default.trashItem(at: url, resultingItemURL: nil)) == nil { try? FileManager.default.removeItem(at: url) }
        }
        for key in streamsDefaultsKeys { defaults.removeObject(forKey: key) }
    }
}
