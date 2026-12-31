import XCTest
@testable import NokcanduCore

final class UpdateNoticesTests: XCTestCase {
    let app = UpdateNotice(kind: .app, version: "0.15.0")

    func summary(_ notices: [UpdateNotice], ignored: Set<UpdateNotice> = []) -> UpdateNoticeSummary {
        UpdateNoticeSummary(notices: notices, preferences: UpdateNoticePreferences(ignored: ignored))
    }
    func testIgnoreAppliesOnlyToThisVersion() {
        XCTAssertEqual(summary([app]).count, 1)
        XCTAssertEqual(summary([app], ignored: [app]).count, 0)
        XCTAssertEqual(summary([app, .init(kind: .app, version: "0.16.0")], ignored: [app]).count, 1)
    }
    func testIgnoredNotificationsPersistAndRestoreWithoutChangingFeaturePreferences() throws {
        let suite = "nokcandu-update-notices-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        AppFeatures(enabled: [.streams]).save(to: defaults)
        var prefs = UpdateNoticePreferences(defaults: defaults)
        prefs.setIgnored(app, true); prefs.save(to: defaults)
        var restored = UpdateNoticePreferences(defaults: defaults)
        XCTAssertEqual(restored.ignored, [app])
        restored.reset(); restored.save(to: defaults)
        XCTAssertTrue(UpdateNoticePreferences(defaults: defaults).ignored.isEmpty)
        XCTAssertEqual(AppFeatures(defaults: defaults).visible, [.profiles, .streams])
    }
    func testDuplicateNotificationsOnlyCountOnce() {
        XCTAssertEqual(summary([app, app]).count, 1)
    }
    func testMalformedPreferencesRecover() throws {
        let suite = "nokcandu-update-invalid-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        defaults.set(Data("invalid".utf8), forKey: UpdateNoticePreferences.defaultsKey)
        XCTAssertTrue(UpdateNoticePreferences(defaults: defaults).ignored.isEmpty)
    }
    /// Notices ignored in 0.16 and earlier include Wine engine, fix and store-game kinds: they are skipped, and the
    /// ignored app versions among them are kept.
    func testOlderIgnoredNoticesOfRemovedKindsAreSkipped() throws {
        let suite = "nokcandu-update-legacy-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let saved = #"[{"kind":"engine","target":"game-a","version":"wine-11-template-24"},{"kind":"app","target":"","version":"0.15.0"},{"kind":"store","target":"g","version":"2"}]"#
        defaults.set(Data(saved.utf8), forKey: UpdateNoticePreferences.defaultsKey)
        XCTAssertEqual(UpdateNoticePreferences(defaults: defaults).ignored, [app])
    }
    func testSuccessfulAppCheckSurvivesRelaunchAndInstalledVersionClearsIt() throws {
        let suite = "nokcandu-app-availability-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: suite))
        defer { defaults.removePersistentDomain(forName: suite) }
        let asset = ReleaseAsset(name: "Nokcandu.dmg", size: 1, url: URL(string: "https://example.invalid/app")!)
        let release = AppUpdate.Release(version: "0.15.0", tag: "v0.15.0", notes: "fixture", dmg: asset, page: asset.url)
        AppUpdateAvailability.save(release, defaults: defaults)
        XCTAssertEqual(AppUpdateAvailability.load(defaults: defaults, currentVersion: "0.14.4"), release)
        XCTAssertNil(AppUpdateAvailability.load(defaults: defaults, currentVersion: "0.15.0"))
        XCTAssertNil(AppUpdateAvailability.load(defaults: defaults, currentVersion: "0.16.0"))
        AppUpdateAvailability.save(nil, defaults: defaults)
        XCTAssertNil(AppUpdateAvailability.load(defaults: defaults, currentVersion: "0.14.4"))
    }
}
