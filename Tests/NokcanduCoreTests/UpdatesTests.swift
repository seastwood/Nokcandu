import XCTest
@testable import NokcanduCore

final class UpdatesTests: XCTestCase {
    func testEngineVersions() {
        let a = EngineVersion(assetName: "WS12WineSikarugir11.0_1.tar.xz")
        XCTAssertEqual(a, EngineVersion(major: 11, minor: 0, revision: 1))
        XCTAssertEqual(EngineVersion(assetName: "WS12WineSikarugir10.0.tar.xz")?.revision, 0)
        XCTAssertNil(EngineVersion(assetName: "WS12WineSikarugir10.0-battle.net.tar.xz"))
        XCTAssertNil(EngineVersion(assetName: "WS12WineCX24.0.7_7.tar.xz"))
        XCTAssertEqual(EngineVersion.tested, EngineVersion(major: 10, minor: 0, revision: 8))
        XCTAssertEqual(EngineVersion(versionString: "wine sikarugir 11.0 (revision 1)"), a)
        XCTAssertEqual(a?.versionString, "wine sikarugir 11.0 (revision 1)")
        XCTAssertEqual(a?.engineName, "WS12WineSikarugir11.0_1")
        XCTAssertTrue(EngineVersion.tested < a!)
        XCTAssertTrue(EngineVersion(major: 10, minor: 0, revision: 10) > EngineVersion(major: 10, minor: 0, revision: 8))
    }

    func testTemplateVersions() {
        XCTAssertEqual(TemplateVersion(assetName: Setup.testedTemplate.name), TemplateVersion.tested)
        XCTAssertTrue(TemplateVersion([1, 0, 9]) < TemplateVersion([1, 0, 24]))
        XCTAssertEqual(RuntimeManager.runtimeID(engine: .tested, template: .tested), RecipeCatalog.sikarugirWine10.id)
    }

    func testValidatedTemplateOnlyWhereCached() throws {
        let fm = FileManager.default
        let root = fm.temporaryDirectory.appendingPathComponent("rt-\(UUID().uuidString)")
        defer { try? fm.removeItem(at: root) }
        XCTAssertFalse(RecipeCatalog.hasValidatedTemplate(in: root))
        let id = root.appendingPathComponent("sikarugir-1.0.24-wine-10.0_8")
        for c in RuntimeManager.components { try fm.createDirectory(at: id.appendingPathComponent("Contents/\(c)"), withIntermediateDirectories: true) }
        XCTAssertFalse(RecipeCatalog.hasValidatedTemplate(in: root), "no manifest yet")
        try Data("{}".utf8).write(to: id.appendingPathComponent("manifest.json"))
        XCTAssertTrue(RecipeCatalog.hasValidatedTemplate(in: root))
        // The existing runtime keeps its exact id.
        XCTAssertEqual(RecipeCatalog.spec(template: "1.0.24").id, "sikarugir-1.0.24-wine-10.0_8")
        XCTAssertEqual(RuntimeManager.runtimeID(engine: .tested, template: TemplateVersion(string: "1.0.30")!), RecipeCatalog.spec(template: "1.0.30").id)
    }

    func testEveryTemplateHasZeroHourPinsAndADownload() {
        for t in [RecipeCatalog.validatedTemplate, RecipeCatalog.currentTemplate] {
            XCTAssertEqual(RecipeCatalog.zeroHourTemplatePins[t]?.count, 3, t)
        }
        XCTAssertEqual(TemplateVersion(assetName: Setup.currentTemplate.name), TemplateVersion(string: RecipeCatalog.currentTemplate))
        XCTAssertEqual(RuntimeManager.runtimePins(RecipeCatalog.zeroHour).count, 4)
    }

    func testLatestPicksVerifiedNewest() {
        func asset(_ n: String, _ sha: String?) -> ReleaseAsset { ReleaseAsset(name: n, size: 1, url: URL(string: "https://x/\(n)")!, sha256: sha, updated: nil) }
        let cat = UpdateCatalog(checkedAt: Date(), engines: [asset("WS12WineSikarugir10.0_8.tar.xz", "a"), asset("WS12WineSikarugir11.0_1.tar.xz", "b"),
                                                            asset("WS12WineSikarugir12.0.tar.xz", nil), asset("WS12WineCX99.0.tar.xz", "c")],
                                templates: [], lav: nil, nativeEngines: [])
        XCTAssertEqual(cat.latestEngine?.version, EngineVersion(major: 11, minor: 0, revision: 1))
    }
}

final class AppUpdateTests: XCTestCase {
    func testVersionOrdering() {
        XCTAssertTrue(AppUpdate.isNewer("0.10.0", than: "0.9.3"))
        XCTAssertTrue(AppUpdate.isNewer("1.0.0", than: "1.0.0-beta.2"))
        XCTAssertFalse(AppUpdate.isNewer("1.0.0-beta", than: "1.0.0"))
        XCTAssertFalse(AppUpdate.isNewer("0.9.0", than: "0.9.0"))
        XCTAssertTrue(AppUpdate.isNewer("0.9.1", than: "0.9"))
    }

    func testTestedDownloadsArePinned() {
        XCTAssertEqual(Setup.testedEngine.sha256?.count, 64)
        XCTAssertEqual(EngineVersion(assetName: Setup.testedEngine.name), .tested)
        XCTAssertEqual(TemplateVersion(assetName: Setup.testedTemplate.name), .tested)
    }
}
