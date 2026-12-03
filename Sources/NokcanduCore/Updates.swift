import Foundation

// MARK: - Versions

/// A Sikarugir Wine engine version, e.g. WS12WineSikarugir11.0_1 = "wine sikarugir 11.0 (revision 1)".
public struct EngineVersion: Comparable, Hashable, Codable, CustomStringConvertible {
    public var major: Int, minor: Int, revision: Int
    /// nil: an Intel (x86_64) engine, as every engine so far. .arm64: a native Apple silicon engine.
    public var arch: EngineLayout.Arch? = nil
    /// An engine from another project (`ExternalEngines`), by its runtime id; nil for Sikarugir's.
    public var external: String? = nil

    public init(major: Int, minor: Int, revision: Int, arch: EngineLayout.Arch? = nil, external: String? = nil) {
        self.major = major; self.minor = minor; self.revision = revision; self.arch = arch == .x86_64 ? nil : arch
        self.external = external
    }

    /// From a release asset name like "WS12WineSikarugir11.0_1.tar.xz" (other engine families are ignored).
    /// A native Apple silicon build is expected to carry an "arm64" or "aarch64" suffix ("…11.0_1_arm64.tar.xz").
    public init?(assetName: String) {
        guard let m = assetName.firstMatch(of: #/^WS12WineSikarugir(\d+)\.(\d+)(?:_(\d+))?(?:[_-](arm64|aarch64|ARM64))?\.tar\.xz$/#) else { return nil }
        major = Int(m.1)!; minor = Int(m.2)!; revision = m.3.flatMap { Int($0) } ?? 0
        arch = m.4 == nil ? nil : .arm64
    }
    public var isARM: Bool { arch == .arm64 }

    /// From an engine's version file: "wine sikarugir 10.0 (revision 8)" or "wine sikarugir 10.0".
    public init?(versionString: String) {
        if let m = versionString.firstMatch(of: #/^wine external (\S+) (\d+)\.(\d+)( x86_64)?/#) {
            major = Int(m.2)!; minor = Int(m.3)!; revision = 0; arch = m.4 == nil ? .arm64 : nil; external = String(m.1)
            return
        }
        guard let m = versionString.firstMatch(of: #/sikarugir (\d+)\.(\d+)(?: \(revision (\d+)\))?/#) else { return nil }
        major = Int(m.1)!; minor = Int(m.2)!; revision = m.3.flatMap { Int($0) } ?? 0
    }

    public var tag: String {
        if let external { return external }
        return "\(major).\(minor)" + (revision > 0 ? "_\(revision)" : "") + (isARM ? "_arm64" : "")
    }
    public var engineName: String { external ?? "WS12WineSikarugir" + tag }
    public var versionString: String {
        if let external { return ExternalEngines.versionString(id: external, wine: "\(major).\(minor)", arch: isARM ? .arm64 : .x86_64) }
        return "wine sikarugir \(major).\(minor)" + (revision > 0 ? " (revision \(revision))" : "")
    }
    public var description: String {
        if let external {
            let name = ExternalEngines.info(id: external)?.title ?? external
            return "\(name), Wine \(major).\(minor) " + (isARM ? "(Apple silicon, preview)" : "(imported)")
        }
        return "Wine \(major).\(minor)" + (revision > 0 ? " r\(revision)" : "") + (isARM ? " (Apple silicon, experimental)" : "")
    }

    /// Same Wine version: Intel builds sort above ARM ones, which stay a manual, experimental choice; Sikarugir's
    /// above other projects'.
    public static func < (a: Self, b: Self) -> Bool {
        if (a.major, a.minor, a.revision, a.isARM ? 0 : 1, a.external == nil ? 1 : 0) != (b.major, b.minor, b.revision, b.isARM ? 0 : 1, b.external == nil ? 1 : 0) {
            return (a.major, a.minor, a.revision, a.isARM ? 0 : 1, a.external == nil ? 1 : 0) < (b.major, b.minor, b.revision, b.isARM ? 0 : 1, b.external == nil ? 1 : 0)
        }
        return (a.external ?? "") < (b.external ?? "")
    }

    /// The engine Nokcandu's recipes were validated with.
    public static let tested = EngineVersion(versionString: RecipeCatalog.sikarugirWine10.wineVersionString)!
}

/// Sikarugir wrapper template version (Frameworks, graphics translators, Vulkan driver), e.g. 1.0.24.
public struct TemplateVersion: Comparable, Hashable, Codable, CustomStringConvertible {
    public var parts: [Int]
    public init(_ parts: [Int]) { self.parts = parts }
    public init?(assetName: String) {
        guard let m = assetName.firstMatch(of: #/^Template-(\d+(?:\.\d+)+)\.tar\.xz$/#) else { return nil }
        parts = m.1.split(separator: ".").compactMap { Int($0) }
    }
    public init?(string: String) {
        guard let m = string.firstMatch(of: #/(\d+(?:\.\d+)+)/#) else { return nil }
        parts = m.1.split(separator: ".").compactMap { Int($0) }
    }
    public var description: String { parts.map(String.init).joined(separator: ".") }
    public static func < (a: Self, b: Self) -> Bool { a.parts.lexicographicallyPrecedes(b.parts) }
    public static let tested = TemplateVersion(string: RecipeCatalog.sikarugirWine10.template)!
}

public struct ReleaseAsset: Codable, Hashable, Sendable {
    public var name: String
    public var size: Int64
    public var url: URL
    /// SHA-256 published by GitHub for the asset. Assets without one are never installed.
    public var sha256: String?
    public var updated: Date?
}

// MARK: - Update catalog

/// What's available upstream. Fetched from GitHub's public release API at most once a day (or on demand).
public struct UpdateCatalog: Codable {
    public var checkedAt: Date
    public var engines: [ReleaseAsset]
    public var templates: [ReleaseAsset]
    public var lav: CinematicFix.Release?
    /// Engine builds that run natively on Apple silicon (none exist yet; watched for macOS 28).
    public var nativeEngines: [String]

    /// Newest Intel engine: what updates move games to. Apple silicon engines are chosen per game, by hand,
    /// until they run 32-bit games, the window driver and the graphics translators like Intel engines do.
    public var latestEngine: (version: EngineVersion, asset: ReleaseAsset)? {
        engines.compactMap { a in EngineVersion(assetName: a.name).map { ($0, a) } }
            .filter { $0.1.sha256 != nil && !$0.0.isARM }.max { $0.0 < $1.0 }
    }
    /// Native Apple silicon engines with a published checksum.
    public var armEngines: [EngineVersion] {
        engines.filter { $0.sha256 != nil }.compactMap { EngineVersion(assetName: $0.name) }.filter(\.isARM).sorted(by: >)
    }
    public var latestTemplate: (version: TemplateVersion, asset: ReleaseAsset)? {
        templates.compactMap { a in TemplateVersion(assetName: a.name).map { ($0, a) } }
            .filter { $0.1.sha256 != nil }.max { $0.0 < $1.0 }
    }
    public func template(_ v: TemplateVersion) -> ReleaseAsset? { templates.first { TemplateVersion(assetName: $0.name) == v && $0.sha256 != nil } }
    public func engine(_ v: EngineVersion) -> ReleaseAsset? { engines.first { EngineVersion(assetName: $0.name) == v && $0.sha256 != nil } }
}

public enum Updates {
    static var catalogURL: URL { NokPaths.support.appendingPathComponent("updates.json") }

    public static func cached() -> UpdateCatalog? {
        guard let d = try? Data(contentsOf: catalogURL) else { return nil }
        return try? ChangeJournal.decoder.decode(UpdateCatalog.self, from: d)
    }

    public static var isStale: Bool { (cached()?.checkedAt).map { Date().timeIntervalSince($0) > 86_400 } ?? true }

    struct GHRelease: Decodable { var tag_name: String; var assets: [GHAsset]; var prerelease: Bool? = nil }
    struct GHAsset: Decodable { var name: String; var size: Int64; var browser_download_url: URL; var digest: String?; var updated_at: Date? }

    static func releases(_ repo: String, perPage: Int = 5) async throws -> [GHRelease] {
        var req = URLRequest(url: URL(string: "https://api.github.com/repos/\(repo)/releases?per_page=\(perPage)")!)
        req.setValue("Nokcandu", forHTTPHeaderField: "User-Agent")
        req.setValue("application/vnd.github+json", forHTTPHeaderField: "Accept")
        req.timeoutInterval = 30
        let (data, resp) = try await URLSession.shared.data(for: req)
        let code = (resp as? HTTPURLResponse)?.statusCode ?? 0
        guard code == 200 else { throw NokError("GitHub answered \(code) for \(repo)" + (code == 403 ? " (rate limit; try again in an hour)." : ".")) }
        let dec = JSONDecoder(); dec.dateDecodingStrategy = .iso8601
        return try dec.decode([GHRelease].self, from: data)
    }

    static func asset(_ a: GHAsset) -> ReleaseAsset {
        var sha: String?
        if let d = a.digest, d.hasPrefix("sha256:") { sha = String(d.dropFirst(7)).lowercased() }
        return ReleaseAsset(name: a.name, size: a.size, url: a.browser_download_url, sha256: sha, updated: a.updated_at)
    }

    /// Asks GitHub what's new. Saves the result for the next launch.
    @discardableResult
    public static func check() async throws -> UpdateCatalog {
        async let eng = releases("Sikarugir-App/Engines", perPage: 3)
        async let tpl = releases("Sikarugir-App/Template", perPage: 3)
        async let lav = releases("Nevcairiel/LAVFilters", perPage: 1)
        let engines = try await eng.flatMap(\.assets).map(asset)
        let templates = try await tpl.flatMap(\.assets).map(asset)
        var lavRelease: CinematicFix.Release?
        if let r = (try? await lav)?.first {
            var sha: [String: String] = [:]
            for a in r.assets.map(asset) {
                for arch in CinematicFix.Arch.allCases where a.name == "LAVFilters-\(r.tag_name)-\(arch.rawValue).zip" { sha[arch.rawValue] = a.sha256 }
            }
            if sha.count == CinematicFix.Arch.allCases.count { lavRelease = CinematicFix.Release(version: r.tag_name, sha: sha) }
        }
        let native = engines.map(\.name).filter { $0.range(of: #"arm64|aarch64|native"#, options: [.regularExpression, .caseInsensitive]) != nil }
        let cat = UpdateCatalog(checkedAt: Date(), engines: engines, templates: templates, lav: lavRelease, nativeEngines: native)
        try NokPaths.ensure(NokPaths.support)
        try ChangeJournal.encoder.encode(cat).write(to: catalogURL, options: .atomic)
        return cat
    }

    /// Downloads a release asset into Nokcandu's Downloads (reused if already there) and checks its SHA-256.
    static func download(_ a: ReleaseAsset, log: @escaping @Sendable (String) -> Void) async throws -> URL {
        guard let want = a.sha256 else { throw NokError("\(a.name) has no published checksum; Nokcandu won't install it.") }
        try NokPaths.ensure(NokPaths.downloads)
        let dest = NokPaths.downloads.appendingPathComponent(a.name)
        if FileManager.default.fileExists(atPath: dest.path), (try? Hashing.sha256(file: dest)) == want { return dest }
        log("Downloading \(a.name) (\(ByteCountFormatter.string(fromByteCount: a.size, countStyle: .file)))…")
        let (tmp, resp) = try await URLSession.shared.download(from: a.url)
        guard (resp as? HTTPURLResponse)?.statusCode == 200 else { throw NokError("Download of \(a.name) failed (\((resp as? HTTPURLResponse)?.statusCode ?? 0)).") }
        try? FileManager.default.removeItem(at: dest)
        try FileManager.default.moveItem(at: tmp, to: dest)
        guard (try? Hashing.sha256(file: dest)) == want else {
            try? FileManager.default.removeItem(at: dest)
            throw NokError("\(a.name) didn't match its published checksum; it was deleted and nothing changed.")
        }
        log("Verified \(a.name).")
        return dest
    }
}

// MARK: - Building a runtime from an engine + template

extension RuntimeManager {
    public static func runtimeID(engine: EngineVersion, template: TemplateVersion) -> String { "sikarugir-\(template)-wine-\(engine.tag)" }

    public static func isCached(id: String) -> Bool {
        manifest(for: id) != nil &&
        components.allSatisfy { FileManager.default.fileExists(atPath: folder(for: id).appendingPathComponent("Contents/\($0)").path) }
    }

    /// Runtimes in the cache, newest engine first.
    public static func cachedRuntimes() -> [RuntimeManifest] {
        let ids = (try? FileManager.default.contentsOfDirectory(atPath: NokPaths.runtimes.path)) ?? []
        return ids.filter { !$0.hasPrefix(".") && isCached(id: $0) }.compactMap(manifest(for:))
            .sorted { (EngineVersion(versionString: $0.wineVersion) ?? .tested) > (EngineVersion(versionString: $1.wineVersion) ?? .tested) }
    }

    public static let templateParts = ["Frameworks", "SharedSupport/renderer", "Resources/vulkan"]

    /// Assembles engine + template into Nokcandu's runtime cache (downloads only what's missing; reuses the
    /// template parts of an already-cached runtime with the same template version).
    public static func build(engine: EngineVersion, template: TemplateVersion, catalog: UpdateCatalog,
                             log: @escaping @Sendable (String) -> Void) async throws -> String {
        let id = runtimeID(engine: engine, template: template)
        if isCached(id: id) {
            if manifest(for: id)?.selfTest != true { try await runSelfTest(id: id, log: log) }
            return id
        }
        if EngineSelfTests.failed(id) { throw NokError("\(engine) with template \(template) already failed Nokcandu's test on this Mac. It isn't offered until a newer build appears.") }
        let fm = FileManager.default
        let work = NokPaths.support.appendingPathComponent("Work/runtime-\(UUID().uuidString.prefix(6))")
        let staging = NokPaths.runtimes.appendingPathComponent(".\(id)-incoming")
        try NokPaths.ensure(work); try? fm.removeItem(at: staging)
        defer { try? fm.removeItem(at: work) }

        // Engine
        guard let engAsset = catalog.engine(engine) else { throw NokError("\(engine) isn't in the latest release list. Check for updates again.") }
        let engZip = try await Updates.download(engAsset, log: log)
        log("Unpacking \(engine)…")
        let ex = work.appendingPathComponent("engine")
        try NokPaths.ensure(ex)
        let r1 = try await Shell.runAsync("/usr/bin/tar", ["-xJf", engZip.path, "-C", ex.path], timeout: 900)
        guard r1.ok else { throw NokError("Couldn't unpack the engine: \(r1.combined.suffix(300))") }
        let bundle = ex.appendingPathComponent("wswine.bundle")
        let verText = (try? String(contentsOf: bundle.appendingPathComponent("version"), encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines) ?? ""
        guard EngineVersion(versionString: verText) == engine, fm.isExecutableFile(atPath: bundle.appendingPathComponent("bin/wine").path) else {
            throw NokError("The downloaded engine doesn't look like \(engine) (version file says \"\(verText)\"). Nothing changed.")
        }
        try fm.createDirectory(at: staging.appendingPathComponent("Contents/SharedSupport"), withIntermediateDirectories: true)
        try fm.moveItem(at: bundle, to: staging.appendingPathComponent("Contents/SharedSupport/wine"))

        // Template parts
        let engineArch = EngineLayout(wine: staging.appendingPathComponent("Contents/SharedSupport/wine")).arch
        if engine.isARM != (engineArch == .arm64) {
            throw NokError("The downloaded engine is built for \(engineArch.title), not what its name says. Nothing changed.")
        }
        if let donor = cachedRuntimes().first(where: { TemplateVersion(string: $0.template) == template }) {
            log("Reusing graphics/wrapper files from template \(template).")
            for p in templateParts {
                try fm.cloneItem(at: folder(for: donor.id).appendingPathComponent("Contents/\(p)"), to: staging.appendingPathComponent("Contents/\(p)"))
            }
        } else {
            guard let tAsset = catalog.template(template) else { throw NokError("Template \(template) isn't available. Check for updates again.") }
            let tZip = try await Updates.download(tAsset, log: log)
            log("Unpacking template \(template)…")
            let tx = work.appendingPathComponent("template")
            try NokPaths.ensure(tx)
            let r2 = try await Shell.runAsync("/usr/bin/tar", ["-xJf", tZip.path, "-C", tx.path], timeout: 900)
            guard r2.ok else { throw NokError("Couldn't unpack the template: \(r2.combined.suffix(300))") }
            guard let app = try fm.contentsOfDirectory(at: tx, includingPropertiesForKeys: nil).first(where: { $0.pathExtension == "app" }) else {
                throw NokError("The template download has no app inside.")
            }
            for p in templateParts {
                let src = app.appendingPathComponent("Contents/\(p)")
                guard fm.fileExists(atPath: src.path) else { throw NokError("Template \(template) is missing \(p).") }
                try fm.createDirectory(at: staging.appendingPathComponent("Contents/\(p)").deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: src, to: staging.appendingPathComponent("Contents/\(p)"))
            }
        }
        _ = try? Shell.run("/usr/bin/xattr", ["-dr", "com.apple.quarantine", staging.path])
        // An Apple silicon engine can only load Apple silicon libraries (Vulkan, graphics translators).
        if engineArch == .arm64, let lib = intelOnlyLibrary(in: staging.appendingPathComponent("Contents/Frameworks")) {
            throw NokError("\(engine) is built for Apple silicon, but template \(template)'s libraries are Intel-only (\(lib)). It needs an Apple silicon template, which isn't published yet. Nothing changed.")
        }

        let wineSHA = try Hashing.sha256(file: staging.appendingPathComponent("Contents/SharedSupport/wine/bin/wine"))
        let m = RuntimeManifest(id: id, engine: engine.engineName, wineVersion: engine.versionString, template: "Sikarugir \(template)",
                                importedFrom: engAsset.url.absoluteString, importedAt: Date(),
                                verifiedHashes: ["SharedSupport/wine/bin/wine": wineSHA],
                                licenses: ["Wine (Sikarugir engine \(engine.engineName)): LGPL-2.1-or-later — https://github.com/Sikarugir-App/Engines",
                                           "Sikarugir wrapper template \(template): see the Sikarugir project licenses"])
        try ChangeJournal.encoder.encode(m).write(to: staging.appendingPathComponent("manifest.json"))
        let dest = folder(for: id)
        if fm.fileExists(atPath: dest.path) { try fm.removeItem(at: dest) }
        try fm.moveItem(at: staging, to: dest)
        try? fm.removeItem(at: engZip)          // the unpacked cache is what counts; free the space
        try await runSelfTest(id: id, log: log)
        log("\(engine) with template \(template) is ready.")
        return id
    }

    /// The first top-level library in a Frameworks folder without an arm64 slice (nil: all have one, or none found).
    static func intelOnlyLibrary(in frameworks: URL) -> String? {
        let fm = FileManager.default
        for name in ((try? fm.contentsOfDirectory(atPath: frameworks.path)) ?? []).sorted() where name.hasSuffix(".dylib") {
            let url = frameworks.appendingPathComponent(name)
            guard (try? url.resourceValues(forKeys: [.isSymbolicLinkKey]).isSymbolicLink) != true,
                  let archs = MacCompat.architectures(url) else { continue }
            if !archs.contains("arm64") && !archs.contains("arm64e") { return name }
        }
        return nil
    }

    /// Runs `cmd /c ver` with this runtime in a throwaway Windows environment. A runtime that can't run a
    /// Windows program is removed from the cache and remembered as failed, so no game is offered it.
    static func runSelfTest(id: String, log: @escaping @Sendable (String) -> Void) async throws {
        let fm = FileManager.default
        let c = folder(for: id).appendingPathComponent("Contents")
        let scratch = NokPaths.support.appendingPathComponent("Work/selftest-\(UUID().uuidString.prefix(6))")
        try NokPaths.ensure(scratch)
        defer { try? fm.removeItem(at: scratch) }
        var env = WineTools.environment(contents: c)
        env["WINEPREFIX"] = scratch.appendingPathComponent("prefix").path
        log("Testing \(id) in a scratch Windows environment…")
        let wine = c.appendingPathComponent("SharedSupport/wine/bin/wine").path
        let r = try await Shell.runAsync(wine, ["cmd", "/c", "ver"], env: env, timeout: 300)
        _ = try? await Shell.runAsync(c.appendingPathComponent("SharedSupport/wine/bin/wineserver").path, ["-k"], env: env, timeout: 60)
        let ok = r.stdout.contains("Windows")
        if ok, var m = manifest(for: id) {
            m.selfTest = true
            try ChangeJournal.encoder.encode(m).write(to: folder(for: id).appendingPathComponent("manifest.json"))
            EngineSelfTests.record(id, passed: true)
            log("Self-test passed: \(r.stdout.trimmingCharacters(in: .whitespacesAndNewlines))")
            // Nokcandu's audio fixes find exact bytes in Wine's audio driver; say so if a new engine changed them.
            switch AudioBuffer.status(host: c) {
            case .needsFix, .fixed: log("Audio driver recognized: microphone fix and audio buffer will apply.")
            case .unrecognized: log("⚠︎ This engine's audio driver isn't one Nokcandu knows: microphones may not work in games that switch to it, and the audio buffer setting won't be available. Please report it on GitHub.")
            case .missing: log("⚠︎ This engine has no Mac audio driver where Nokcandu expects it.")
            }
        } else {
            EngineSelfTests.record(id, passed: false)
            try? fm.removeItem(at: folder(for: id))
            throw NokError("\(id) can't run Windows programs on this Mac (self-test failed), so it was removed and won't be offered. Your games keep their current engine.")
        }
    }

    /// Who needs a cached engine: games using it, games that can roll back to it, and why Nokcandu keeps it.
    public struct Usage: Sendable {
        public var users: [String] = []
        public var rollback: [String] = []
        /// Kept because it's the tested engine, the default for new games, or an unfinished install's choice.
        public var keptFor: String?
        public var unused: Bool { users.isEmpty && rollback.isEmpty && keptFor == nil }
        public var summary: String {
            var parts: [String] = []
            if !users.isEmpty { parts.append("Used by " + ListFormatter.localizedString(byJoining: users)) }
            if !rollback.isEmpty { parts.append("kept so " + ListFormatter.localizedString(byJoining: rollback) + " can roll back") }
            if let keptFor { parts.append(keptFor) }
            return parts.isEmpty ? "Not used by any game — safe to remove" : parts.joined(separator: "; ")
        }
    }

    public static func usage(games: [InstalledGame]) -> [String: Usage] {
        var out: [String: Usage] = [:]
        for g in games {
            guard let st = EngineUpdate.state(for: g) else { continue }
            out[st.runtimeID, default: Usage()].users.append(g.name)
            if let prev = st.previousRuntimeID, prev != st.runtimeID { out[prev, default: Usage()].rollback.append(g.name) }
        }
        let defaultID = WineSelection.spec(for: WineSelection.defaultEngine()).id
        for id in WineSelection.protectedRuntimeIDs(defaultEngine: WineSelection.defaultEngine(), installs: InstallExecutor.savedInstalls()) {
            out[id, default: Usage()].keptFor = id == defaultID ? "the engine new games use" : id == RecipeCatalog.sikarugirWine10.id ? "the tested engine Nokcandu's recipes use" : "chosen for an unfinished installation"
        }
        if out[RecipeCatalog.sikarugirWine10.id]?.keptFor == nil { out[RecipeCatalog.sikarugirWine10.id, default: Usage()].keptFor = "the tested engine Nokcandu's recipes use" }
        for g in games { for e in PendingSettings.entries(for: g) { if case .wine(let id) = e.change { out[id, default: Usage()].keptFor = "waiting to be applied to \(g.name)" } } }
        return out
    }

    /// Removes one cached engine, only if nothing needs it.
    public static func remove(_ id: String, games: [InstalledGame]) throws {
        guard usage(games: games)[id]?.unused ?? true else { throw NokError("That engine is still needed (\(usage(games: games)[id]!.summary)).") }
        try FileManager.default.removeItem(at: folder(for: id))
    }

    /// Removes cached runtimes no game uses (keeps the tested one). Returns bytes freed (approximate).
    public static func removeUnused(games: [InstalledGame]) -> [String] {
        let inUse = Set(games.compactMap { EngineUpdate.state(for: $0)?.runtimeID } + [RecipeCatalog.sikarugirWine10.id])
            .union(games.compactMap { EngineUpdate.state(for: $0)?.previousRuntimeID })
            .union(WineSelection.protectedRuntimeIDs(defaultEngine: WineSelection.defaultEngine(), installs: InstallExecutor.savedInstalls()))
            .union(games.flatMap { PendingSettings.entries(for: $0) }.compactMap { entry -> String? in if case .wine(let id) = entry.change { return id }; return nil })
        var removed: [String] = []
        for m in cachedRuntimes() where !inUse.contains(m.id) {
            if (try? FileManager.default.removeItem(at: folder(for: m.id))) != nil { removed.append(m.id) }
        }
        return removed
    }
}

// MARK: - Per-game engine update with rollback

/// Moves one app (a game, Battle.net, or the shared Steam) to a different engine + template, keeping the old
/// one and the old Windows system files so it can be rolled back exactly. Saves, game files and settings
/// are never touched.
public enum EngineUpdate {
    public struct State: Codable, Equatable {
        public enum Status: String, Codable { case trying, kept }
        public var runtimeID: String
        public var engine: String              // version string now in use
        public var previousEngine: String
        public var previousRuntimeID: String?
        public var appliedAt: Date
        public var status: Status
    }

    static func stateURL(_ c: URL) -> URL { c.appendingPathComponent("SharedSupport/nokcandu/engine.json") }
    static func rollbackDir(_ c: URL) -> URL { c.appendingPathComponent("SharedSupport/nokcandu/engine-rollback", isDirectory: true) }
    /// Parts of the prefix a Wine update rewrites (wineboot -u). Everything else in drive_c stays.
    static let prefixParts = ["drive_c/windows", "system.reg", "user.reg", "userdef.reg", ".update-timestamp"]

    public static func state(for g: InstalledGame) -> State? {
        guard !g.usesSharedSteam, let d = try? Data(contentsOf: stateURL(g.contents)) else { return nil }
        return try? ChangeJournal.decoder.decode(State.self, from: d)
    }

    /// "Stay on this engine": a game that plays well is kept on its engine while others move on.
    static func holdURL(_ c: URL) -> URL { c.appendingPathComponent("SharedSupport/nokcandu/engine-hold") }
    public static func isHeld(_ g: InstalledGame) -> Bool { FileManager.default.fileExists(atPath: holdURL(g.contents).path) }
    public static func setHeld(_ g: InstalledGame, _ on: Bool) throws {
        let u = holdURL(g.contents)
        if on {
            try NokPaths.ensure(u.deletingLastPathComponent())
            try (g.wineVersion ?? "").write(to: u, atomically: true, encoding: .utf8)
        } else if FileManager.default.fileExists(atPath: u.path) { try FileManager.default.removeItem(at: u) }
    }

    public static func current(_ g: InstalledGame) -> EngineVersion? { g.wineVersion.flatMap(EngineVersion.init(versionString:)) }

    /// Apps that have their own engine (games, Battle.net, the shared Steam). Steam games use the shared Steam's.
    public static func hosts(in games: [InstalledGame]) -> [InstalledGame] {
        games.filter { !$0.usesSharedSteam && WineTools.hostContents(for: $0) == $0.contents }
    }

    static func wineEnv(_ c: URL) -> [String: String] {
        var env = WineTools.environment(contents: c)
        // Setup must use the just-installed loader, while the game's identity
        // wrapper still belongs to its previous engine. Keep the audio guard.
        env["NOKCANDU_NO_GAME_APP"] = "1"
        // Engines from other projects may not carry the Wine Mono and Gecko versions their Wine asks for; Wine then
        // stops to offer a download, and the switch waits on a window. The environment keeps the ones it has.
        if EngineLayout(contents: c).isSealed || ExternalEngines.isExternal(contents: c) { env["WINEDLLOVERRIDES"] = "mscoree,mshtml=" }
        return env
    }

    public static func apply(_ g: InstalledGame, runtimeID: String, explicitChoice: Bool = false, log: @escaping @Sendable (String) -> Void) async throws {
        let fm = FileManager.default
        let c = g.contents
        guard WineTools.hostContents(for: g) == c else { throw NokError("Change the engine from this game's launcher app. Its shortcut has no engine of its own.") }
        guard let m = RuntimeManager.manifest(for: runtimeID), RuntimeManager.isCached(id: runtimeID) else { throw NokError("That engine isn't downloaded yet.") }
        if GameLauncher.runState(of: g) != .notRunning { throw NokError("Quit \(g.name) first.") }
        if isHeld(g) && !explicitChoice { throw NokError("\(g.name) is set to stay on its engine. Turn that off in Updates first.") }
        if let target = EngineVersion(versionString: m.wineVersion),
           let reason = WineSelection.incompatibility(host: g, target: target, games: GameLibrary.scan()) { throw NokError(reason) }
        RestorePoints.before(g, "Before engine \(RuntimeManager.manifest(for: runtimeID)?.wineVersion ?? runtimeID)", log: log)
        if state(for: g)?.status == .trying { throw NokError("\(g.name) is already trying an engine. Keep it or roll back first.") }
        let previous = g.wineVersion ?? "unknown"
        let previousID = state(for: g)?.runtimeID ?? (previous == RecipeCatalog.sikarugirWine10.wineVersionString ? RecipeCatalog.sikarugirWine10.id : nil)

        // Include native clients that survived their Wine server.
        try await WineTools.stopAll(for: g)
        // The engine's own Mac driver goes back first, so the copy kept for rolling back is the engine as it came;
        // the resizable window's driver is put into the new engine at the next launch if it supports it.
        WindowedPresentation.prepareForEngineChange(host: c)

        let rb = rollbackDir(c)
        if fm.fileExists(atPath: rb.path) { try fm.removeItem(at: rb) }
        try fm.createDirectory(at: rb, withIntermediateDirectories: true)
        log("Keeping the current engine (\(previous)) so you can roll back…")
        var moved: [String] = []
        do {
            try prepareAudioBaseline(c, rollback: rb)
            for comp in RuntimeManager.components where fm.fileExists(atPath: c.appendingPathComponent(comp).path) {
                let dst = rb.appendingPathComponent("Contents/\(comp)")
                try fm.createDirectory(at: dst.deletingLastPathComponent(), withIntermediateDirectories: true)
                try fm.moveItem(at: c.appendingPathComponent(comp), to: dst)
                moved.append(comp)
            }
            for p in prefixParts where fm.fileExists(atPath: g.prefix.appendingPathComponent(p).path) {
                try fm.cloneItem(at: g.prefix.appendingPathComponent(p), to: rb.appendingPathComponent("prefix/\(p)"))
            }
            log("Installing \(m.engine) + \(m.template)…")
            let src = RuntimeManager.folder(for: runtimeID).appendingPathComponent("Contents")
            for comp in RuntimeManager.components {
                try fm.cloneItem(at: src.appendingPathComponent(comp), to: c.appendingPathComponent(comp))
            }
            let st = State(runtimeID: runtimeID, engine: m.wineVersion, previousEngine: previous, previousRuntimeID: previousID,
                           appliedAt: Date(), status: .trying)
            try fm.createDirectory(at: stateURL(c).deletingLastPathComponent(), withIntermediateDirectories: true)
            try ChangeJournal.encoder.encode(st).write(to: stateURL(c))

            log("Updating the Windows environment for the new engine (usually under a minute)…")
            let wine = c.appendingPathComponent("SharedSupport/wine/bin/wine").path
            let drivesBefore = AutomaticDriveMappings.snapshot(prefix: g.prefix)
            let r = try await Shell.runAsync(wine, ["wineboot", "-u"], env: wineEnv(c), timeout: 600)
            _ = try? await Shell.runAsync(c.appendingPathComponent("SharedSupport/wine/bin/wineserver").path, ["-w"], env: wineEnv(c), timeout: 300)
            let imageMounts = await Task.detached(priority: .utility) { Discs.attached() }.value
            do { try AutomaticDriveMappings.recordNew(contents: c, before: drivesBefore, images: imageMounts) }
            catch { log("Could not record automatic installer drives; leaving those mappings unchanged: \(error.localizedDescription)") }
            if !r.ok { log("wineboot exited \(r.status); checking that Windows programs still run…") }
            // Updating an environment keeps its registry values, so one made by an Intel engine still names Intel
            // Wine's 32-bit layer: under an ARM engine, 32-bit programs then start with no x86 emulator and crash.
            try await setWow64Emulators(c, wine: wine)
            if runtimeID.hasPrefix("ext-") {
                if !FileManager.default.fileExists(atPath: ExternalEngines.systemFilesURL(id: runtimeID).path) {
                    log("Learning which system files this engine gives new Windows environments…")
                    _ = await ExternalEngines.selfTest(id: runtimeID)
                }
                let n = ExternalEngines.addMissingSystemFiles(id: runtimeID, prefix: g.prefix)
                if n > 0 { log("Added \(n) system file\(n == 1 ? "" : "s") the engine gives new Windows environments…") }
            }
            // The real test: can the new engine run a Windows program in this environment?
            log("Checking that Windows programs run with the new engine…")
            let v = try await Shell.runAsync(wine, ["cmd", "/c", "ver"], env: wineEnv(c), timeout: 300)
            _ = try? await Shell.runAsync(c.appendingPathComponent("SharedSupport/wine/bin/wineserver").path, ["-w"], env: wineEnv(c), timeout: 120)
            guard v.stdout.contains("Windows") else {
                throw NokError("The new engine couldn't run Windows programs here (wineboot \(r.status), cmd \(v.status)). \(String((r.stderr + v.stderr).suffix(300)))")
            }
        } catch {
            log("Something went wrong — putting the old engine back…")
            try? restore(c, prefix: g.prefix, log: log)
            throw error
        }
        log("Done. \(g.name) now uses \(m.wineVersion). Play it, then Keep or Roll Back.")
    }

    /// Points Windows' WoW64 layer at the engine's x86 emulators (`EngineLayout.wow64Emulators`).
    static func setWow64Emulators(_ c: URL, wine: String) async throws {
        guard let e = EngineLayout(contents: c).wow64Emulators else { return }
        var keys = [("x86", e.x86)]
        if let amd64 = e.amd64 { keys.append(("amd64", amd64)) }
        for (key, value) in keys {
            _ = try await Shell.runAsync(wine, ["reg", "add", "HKLM\\Software\\Microsoft\\Wow64\\\(key)", "/ve", "/d", value, "/f"], env: wineEnv(c), timeout: 120)
        }
    }

    /// Puts the previous engine and Windows system files back.
    public static func rollBack(_ g: InstalledGame, log: @escaping @Sendable (String) -> Void) async throws {
        if GameLauncher.runState(of: g) != .notRunning { throw NokError("Quit \(g.name) first.") }
        guard FileManager.default.fileExists(atPath: rollbackDir(g.contents).path) else { throw NokError("There's no previous engine kept for \(g.name).") }
        try await WineTools.stopAll(for: g)
        try restore(g.contents, prefix: g.prefix, log: log)
        WindowedPresentation.prepareForEngineChange(host: g.contents)     // the driver goes back in at the next launch
        log("Rolled back to \(g.reload().wineVersion ?? "the previous engine").")
    }

    /// An original audio driver belongs to one engine. Keeping it across an upgrade could
    /// make a later buffer change write the old engine's driver into the new engine.
    static func prepareAudioBaseline(_ contents: URL, rollback: URL) throws {
        let fm = FileManager.default, original = AudioBuffer.original(contents)
        let saved = rollback.appendingPathComponent("audio-original")
        let present = fm.fileExists(atPath: original.path)
        if present { try fm.copyItem(at: original, to: saved) }
        try Data((present ? "present" : "absent").utf8).write(to: rollback.appendingPathComponent("audio-baseline-state"), options: .atomic)
        if present { try fm.removeItem(at: original) }
    }
    static func restoreAudioBaseline(_ contents: URL, rollback: URL) throws {
        let fm = FileManager.default, marker = rollback.appendingPathComponent("audio-baseline-state")
        guard fm.fileExists(atPath: marker.path) else { return } // backups made by earlier Nokcandu versions
        let value = try String(contentsOf: marker, encoding: .utf8)
        guard ["present", "absent"].contains(value) else { throw NokError("The saved audio baseline record is unreadable. Its backup was kept.") }
        let original = AudioBuffer.original(contents), saved = rollback.appendingPathComponent("audio-original")
        if value == "present" {
            // Read first so a damaged backup cannot remove a current baseline.
            let data = try Data(contentsOf: saved)
            try data.write(to: original, options: .atomic)
        } else if fm.fileExists(atPath: original.path) { try fm.removeItem(at: original) }
    }

    static func restore(_ c: URL, prefix: URL, log: (String) -> Void) throws {
        let fm = FileManager.default
        let rb = rollbackDir(c)
        for comp in RuntimeManager.components where fm.fileExists(atPath: rb.appendingPathComponent("Contents/\(comp)").path) {
            let dst = c.appendingPathComponent(comp)
            if fm.fileExists(atPath: dst.path) { try fm.removeItem(at: dst) }
            try fm.moveItem(at: rb.appendingPathComponent("Contents/\(comp)"), to: dst)
        }
        for p in prefixParts where fm.fileExists(atPath: rb.appendingPathComponent("prefix/\(p)").path) {
            let dst = prefix.appendingPathComponent(p)
            if fm.fileExists(atPath: dst.path) { try fm.removeItem(at: dst) }
            try fm.moveItem(at: rb.appendingPathComponent("prefix/\(p)"), to: dst)
        }
        try restoreAudioBaseline(c, rollback: rb)
        // Back to the previous state: none if it was the tested engine, or the previous kept update.
        if let st = try? ChangeJournal.decoder.decode(State.self, from: Data(contentsOf: stateURL(c))),
           let prevID = st.previousRuntimeID, prevID != RecipeCatalog.sikarugirWine10.id,
           let pm = RuntimeManager.manifest(for: prevID) {
            let back = State(runtimeID: prevID, engine: pm.wineVersion, previousEngine: RecipeCatalog.sikarugirWine10.wineVersionString,
                             previousRuntimeID: RecipeCatalog.sikarugirWine10.id, appliedAt: Date(), status: .kept)
            try? ChangeJournal.encoder.encode(back).write(to: stateURL(c))
        } else {
            try? fm.removeItem(at: stateURL(c))
        }
        try? fm.removeItem(at: rb)
    }

    /// Keeps the new engine and frees the space used by the old one.
    public static func keep(_ g: InstalledGame) throws {
        guard var st = state(for: g) else { return }
        st.status = .kept
        try ChangeJournal.encoder.encode(st).write(to: stateURL(g.contents))
        try? FileManager.default.removeItem(at: rollbackDir(g.contents))
    }
}

extension InstalledGame {
    /// Re-reads this app from disk (after its engine changed).
    func reload() -> InstalledGame {
        GameLibrary.inspect(appURL) ?? self
    }
}

/// Remembers which engine builds failed or passed the self-test on this Mac.
public enum EngineSelfTests {
    /// v2: results from before engines got SikarugirAppWine11 (every Wine 11 engine failed) are forgotten.
    static var url: URL { NokPaths.support.appendingPathComponent("engine-selftests-v2.json") }
    static func load() -> [String: Bool] {
        (try? Data(contentsOf: url)).flatMap { try? JSONDecoder().decode([String: Bool].self, from: $0) } ?? [:]
    }
    static func record(_ id: String, passed: Bool) {
        var all = load(); all[id] = passed
        try? NokPaths.ensure(NokPaths.support)
        try? JSONEncoder().encode(all).write(to: url, options: .atomic)
    }
    public static func failed(_ id: String) -> Bool { load()[id] == false }
    public static func passed(_ id: String) -> Bool { load()[id] == true }
    public static func forget(_ id: String) { var all = load(); all[id] = nil; try? JSONEncoder().encode(all).write(to: url, options: .atomic) }
}
