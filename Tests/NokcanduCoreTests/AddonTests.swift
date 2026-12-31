import XCTest
@testable import NokcanduCore
import NokcanduAddonKit
@testable import NokcanduStreams

/// The Streams addon's boundary: the version and signer checks the loader applies, and the entry point it looks up.
final class AddonTests: XCTestCase {
    private let app: [String: Any] = ["CFBundleShortVersionString": "0.18.0", "CFBundleVersion": "42"]

    func testManifestMatchesOnlyTheSameVersionAndBuild() {
        XCTAssertNil(AddonManifest.mismatch(addon: ["NokcanduAppVersion": "0.18.0", "NokcanduAppBuild": "42"], app: app, name: "Streams.nokaddon"))
        XCTAssertNotNil(AddonManifest.mismatch(addon: ["NokcanduAppVersion": "0.17.3", "NokcanduAppBuild": "42"], app: app, name: "Streams.nokaddon"))
        XCTAssertNotNil(AddonManifest.mismatch(addon: ["NokcanduAppVersion": "0.18.0", "NokcanduAppBuild": "41"], app: app, name: "Streams.nokaddon"))
        let missing = AddonManifest.mismatch(addon: [:], app: app, name: "Streams.nokaddon")
        XCTAssertEqual(missing, "Streams.nokaddon was made for Nokcandu ? (?), not 0.18.0 (42), so it wasn't loaded. Reinstall Nokcandu.")
        // An app without a version (a development run) doesn't accept an addon without one either.
        XCTAssertNotNil(AddonManifest.mismatch(addon: [:], app: [:], name: "Streams.nokaddon"))
    }

    @MainActor func testStreamsEntryPointIsFoundByName() {
        // The loader finds it by this name (NSPrincipalClass in the bundle, or by name in a development run).
        XCTAssertNotNil(NSClassFromString("NokcanduStreamsAddon") as? StreamsAddon.Type)
    }

    func testAddonSignatureChecks() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("nokcandu-addon-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        defer { try? FileManager.default.removeItem(at: dir) }
        let addon = dir.appendingPathComponent("addon")
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: addon)
        let devApp = dir.appendingPathComponent("Dev.app")   // no signature: a development build
        try FileManager.default.createDirectory(at: devApp, withIntermediateDirectories: true)

        // An intact signature is accepted by a development build, which has no signer to compare with.
        XCTAssertNoThrow(try AppSigner.checkAddon(addon, app: devApp))

        // An addon changed after signing is refused.
        var bytes = [UInt8](try Data(contentsOf: addon)); bytes[bytes.count / 2] ^= 0xFF
        try Data(bytes).write(to: addon)
        XCTAssertThrowsError(try AppSigner.checkAddon(addon, app: devApp))

        // An ad-hoc addon in an app that names a signer is refused.
        try FileManager.default.removeItem(at: addon)
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: addon)
        let sign = Process()
        sign.executableURL = URL(fileURLWithPath: "/usr/bin/codesign")
        sign.arguments = ["--force", "--sign", "-", addon.path]
        sign.standardError = FileHandle.nullDevice
        try sign.run(); sign.waitUntilExit()
        try XCTSkipIf(sign.terminationStatus != 0, "codesign unavailable")
        XCTAssertNoThrow(try AppSigner.checkAddon(addon, app: devApp))
        let signedApp = URL(fileURLWithPath: "/System/Applications/Calculator.app")
        try XCTSkipIf(AppSigner.certificate(of: signedApp) == nil, "no signed app to compare with")
        XCTAssertThrowsError(try AppSigner.checkAddon(addon, app: signedApp))
    }
}

/// Phase 1c: the Streams download. Installs from a local folder (the development source) with the pinned checksum,
/// the manifest and the signer checks, and the clean-up rules.
final class AddonStoreTests: XCTestCase {
    private var dir: URL!
    override func setUpWithError() throws {
        dir = FileManager.default.temporaryDirectory.appendingPathComponent("nokcandu-addonstore-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
    }
    override func tearDown() { try? FileManager.default.removeItem(at: dir) }

    private func run(_ tool: String, _ args: [String]) throws -> Int32 {
        let p = Process(); p.executableURL = URL(fileURLWithPath: tool); p.arguments = args
        p.standardError = FileHandle.nullDevice; p.standardOutput = FileHandle.nullDevice
        try p.run(); p.waitUntilExit(); return p.terminationStatus
    }

    /// A signed Streams.nokaddon made for `version` (`build`), zipped as the release would; returns the zip's pin.
    private func makeZip(version: String = "0.18.0", build: String = "42", in source: URL) throws -> AddonStore.Pin {
        let stage = dir.appendingPathComponent("stage-\(UUID().uuidString)")
        let bundle = stage.appendingPathComponent(AddonStore.streamsBundleName)
        try FileManager.default.createDirectory(at: bundle.appendingPathComponent("Contents/MacOS"), withIntermediateDirectories: true)
        try FileManager.default.copyItem(at: URL(fileURLWithPath: "/usr/bin/true"), to: bundle.appendingPathComponent("Contents/MacOS/Streams"))
        let info: NSDictionary = ["CFBundleExecutable": "Streams", "CFBundleIdentifier": "io.github.seastwood.nokcandu.streams",
                                  "CFBundlePackageType": "BNDL", "NokcanduAppVersion": version, "NokcanduAppBuild": build]
        info.write(to: bundle.appendingPathComponent("Contents/Info.plist"), atomically: true)
        try XCTSkipIf(try run("/usr/bin/codesign", ["--force", "--sign", "-", bundle.path]) != 0, "codesign unavailable")
        try FileManager.default.createDirectory(at: source, withIntermediateDirectories: true)
        let zip = source.appendingPathComponent(AddonStore.streamsAssetName(version: version))
        try? FileManager.default.removeItem(at: zip)
        XCTAssertEqual(try run("/usr/bin/ditto", ["-c", "-k", "--keepParent", bundle.path, zip.path]), 0)
        let size = (try FileManager.default.attributesOfItem(atPath: zip.path)[.size] as? NSNumber)?.int64Value ?? 0
        return AddonStore.Pin(version: version, build: build, sha256: try Hashing.sha256(file: zip), size: size)
    }

    private var devApp: URL {   // unsigned: a development build, which accepts any intact signature
        let u = dir.appendingPathComponent("Dev.app")
        try? FileManager.default.createDirectory(at: u, withIntermediateDirectories: true)
        return u
    }

    func testPinComesFromTheAppInfoPlist() {
        let sha = String(repeating: "ab", count: 32)
        let pin = AddonStore.Pin(info: ["CFBundleShortVersionString": "0.18.0", "CFBundleVersion": "42",
                                        AddonStore.streamsSHA256Key: sha.uppercased(), AddonStore.streamsSizeKey: 1234])
        XCTAssertEqual(pin, AddonStore.Pin(version: "0.18.0", build: "42", sha256: sha, size: 1234))
        XCTAssertEqual(pin?.folderName, "0.18.0-42")
        // No pin (a version that carries Streams inside, a development run) or a malformed one: nothing to download.
        XCTAssertNil(AddonStore.Pin(info: ["CFBundleShortVersionString": "0.17.2", "CFBundleVersion": "500"]))
        XCTAssertNil(AddonStore.Pin(info: ["CFBundleShortVersionString": "0.18.0", "CFBundleVersion": "42", AddonStore.streamsSHA256Key: "abc"]))
    }

    func testDownloadURLIsTheReleaseAsset() {
        let pin = AddonStore.Pin(version: "0.18.0", build: "42", sha256: String(repeating: "0", count: 64), size: 0)
        XCTAssertEqual(AddonStore.streamsURL(for: pin, source: nil).absoluteString,
                       "https://github.com/seastwood/Nokcandu/releases/download/v0.18.0/Nokcandu-Streams-0.18.0.zip")
        XCTAssertEqual(AddonStore.streamsURL(for: pin, source: URL(fileURLWithPath: "/tmp/b", isDirectory: true)).path,
                       "/tmp/b/Nokcandu-Streams-0.18.0.zip")
    }

    func testInstallsTheZipWithThePinnedChecksum() async throws {
        let source = dir.appendingPathComponent("source"), root = dir.appendingPathComponent("Addons")
        let pin = try makeZip(in: source)
        let installed = try await AddonStore.installStreams(pin, app: devApp, source: source, root: root)
        XCTAssertEqual(installed.standardizedFileURL.path, AddonStore.streamsBundle(for: pin, root: root).standardizedFileURL.path)
        XCTAssertEqual(AddonStore.installedStreams(for: pin, root: root)?.standardizedFileURL.path, installed.standardizedFileURL.path)
        XCTAssertTrue(AddonStore.hasInstalledStreams(root: root))
        XCTAssertGreaterThan(AddonStore.installedSize(root: root), 0)
        // Nothing left over from the download.
        let left = try FileManager.default.contentsOfDirectory(atPath: AddonStore.streamsFolder(root: root).path)
        XCTAssertEqual(left, [pin.folderName])
        // Installed already: kept, even with the source gone.
        try FileManager.default.removeItem(at: source)
        let again = try await AddonStore.installStreams(pin, app: devApp, source: source, root: root)
        XCTAssertEqual(again.standardizedFileURL.path, installed.standardizedFileURL.path)
    }

    func testRefusesAZipWithAnotherChecksum() async throws {
        let source = dir.appendingPathComponent("source"), root = dir.appendingPathComponent("Addons")
        var pin = try makeZip(in: source)
        pin.sha256 = String(repeating: "0", count: 64)
        do { try await AddonStore.installStreams(pin, app: devApp, source: source, root: root); XCTFail("installed") }
        catch { XCTAssertTrue(error.localizedDescription.contains("checksum"), error.localizedDescription) }
        XCTAssertFalse(AddonStore.hasInstalledStreams(root: root))
    }

    func testRefusesAnAddonMadeForAnotherBuild() async throws {
        let source = dir.appendingPathComponent("source"), root = dir.appendingPathComponent("Addons")
        var pin = try makeZip(build: "41", in: source)   // the zip's checksum is right, the build inside isn't
        pin.build = "42"
        do { try await AddonStore.installStreams(pin, app: devApp, source: source, root: root); XCTFail("installed") }
        catch { XCTAssertTrue(error.localizedDescription.contains("0.18.0 (41)"), error.localizedDescription) }
        XCTAssertFalse(AddonStore.hasInstalledStreams(root: root))
    }

    func testDamagedInstallIsReplaced() async throws {
        let source = dir.appendingPathComponent("source"), root = dir.appendingPathComponent("Addons")
        let pin = try makeZip(in: source)
        let installed = try await AddonStore.installStreams(pin, app: devApp, source: source, root: root)
        let exe = installed.appendingPathComponent("Contents/MacOS/Streams")
        var bytes = [UInt8](try Data(contentsOf: exe)); bytes[bytes.count / 2] ^= 0xFF
        try Data(bytes).write(to: exe)
        XCTAssertThrowsError(try AddonStore.check(installed, pin: pin, app: devApp))
        try await AddonStore.installStreams(pin, app: devApp, source: source, root: root)
        XCTAssertNoThrow(try AddonStore.check(installed, pin: pin, app: devApp))
    }

    func testPruneKeepsCurrentAndPreviousVersion() async throws {
        let root = dir.appendingPathComponent("Addons")
        var pins: [AddonStore.Pin] = []
        for (i, build) in ["40", "41", "42"].enumerated() {
            let source = dir.appendingPathComponent("source-\(build)")
            let pin = try makeZip(build: build, in: source)
            try await AddonStore.installStreams(pin, app: devApp, source: source, root: root)
            let folder = AddonStore.streamsBundle(for: pin, root: root).deletingLastPathComponent()
            try FileManager.default.setAttributes([.modificationDate: Date(timeIntervalSince1970: 1_000_000 + Double(i) * 100)], ofItemAtPath: folder.path)
            pins.append(pin)
        }
        try FileManager.default.createDirectory(at: AddonStore.streamsFolder(root: root).appendingPathComponent(".incoming-x"), withIntermediateDirectories: true)
        AddonStore.prune(keeping: pins[0], root: root)   // going back to build 40: 42 (newest other) stays, 41 goes
        let left = Set(try FileManager.default.contentsOfDirectory(atPath: AddonStore.streamsFolder(root: root).path))
        XCTAssertEqual(left, [pins[0].folderName, pins[2].folderName])
        try AddonStore.removeStreams(root: root)
        XCTAssertFalse(AddonStore.hasInstalledStreams(root: root))
    }

    func testRemovingDataKeepsTheRest() throws {
        let support = dir.appendingPathComponent("support")
        try FileManager.default.createDirectory(at: support.appendingPathComponent("Streams"), withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: support.appendingPathComponent("Profiles"), withIntermediateDirectories: true)
        try Data("{}".utf8).write(to: support.appendingPathComponent("streams.json"))
        let defaults = UserDefaults(suiteName: "nokcandu-addonstore-\(UUID().uuidString)")!
        defaults.set(Data([1]), forKey: "playStationAccountID")
        AddonStore.removeStreamsData(support: support, defaults: defaults)
        let left = try FileManager.default.contentsOfDirectory(atPath: support.path)
        XCTAssertEqual(left, ["Profiles"])
        XCTAssertNil(defaults.data(forKey: "playStationAccountID"))
    }
}
