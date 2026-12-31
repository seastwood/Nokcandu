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
