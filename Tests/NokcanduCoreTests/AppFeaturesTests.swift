import XCTest
@testable import NokcanduCore

final class AppFeaturesTests: XCTestCase {
    func withDefaults(_ body: (UserDefaults) throws -> Void) throws {
        let name = "nokcandu-features-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        defer { defaults.removePersistentDomain(forName: name) }
        try body(defaults)
    }

    func testExistingInstallationKeepsAllFeaturesAndCurrentTab() throws {
        try withDefaults { defaults in
            defaults.set(true, forKey: "welcomeDone")
            defaults.set("streams", forKey: "sidebarTab")
            let features = AppFeatures(defaults: defaults)
            XCTAssertEqual(features.visible, AppFeature.allCases)
            XCTAssertEqual(features.selection(.streams), .streams)
            XCTAssertNil(defaults.object(forKey: AppFeatures.defaultsKey))
        }
    }

    /// Streams is an optional addon: a fresh installation (welcome not completed) starts with the remapper only.
    func testFreshInstallationStartsWithTheRemapperOnly() throws {
        try withDefaults { defaults in
            XCTAssertEqual(AppFeatures(defaults: defaults, hasStreamsData: { false }).visible, [.profiles])
            XCTAssertEqual(AppFeatures.freshInstall, [.profiles])
            XCTAssertEqual(AppFeature.allCases, [.profiles, .streams])
            XCTAssertNil(defaults.object(forKey: AppFeatures.defaultsKey), "reading never writes a choice")
        }
    }

    /// Before 0.14.5 the welcome only appeared for an empty library: an installation with saved streaming hosts but
    /// no completed welcome is an existing one and keeps Streams.
    func testSavedStreamingHostsWithoutWelcomeKeepEveryFeature() throws {
        try withDefaults { defaults in
            XCTAssertEqual(AppFeatures(defaults: defaults, hasStreamsData: { true }).visible, AppFeature.allCases)
            XCTAssertEqual(AppFeatures(defaults: defaults, hasStreamsData: { false }).visible, [.profiles])
            let folder = FileManager.default.temporaryDirectory.appendingPathComponent("nokcandu-features-" + UUID().uuidString)
            defer { try? FileManager.default.removeItem(at: folder) }
            try FileManager.default.createDirectory(at: folder, withIntermediateDirectories: true)
            XCTAssertFalse(AppFeatures.hasStreamsData(support: folder))
            try Data("{}".utf8).write(to: folder.appendingPathComponent("streams.json"))
            XCTAssertTrue(AppFeatures.hasStreamsData(support: folder))
        }
    }

    /// An existing installation's explicit choice always wins over the new default, in both directions.
    func testExplicitChoicesSurviveTheNewDefault() throws {
        try withDefaults { defaults in
            AppFeatures(enabled: [.profiles, .streams]).save(to: defaults)
            XCTAssertEqual(AppFeatures(defaults: defaults).visible, [.profiles, .streams])
            AppFeatures(enabled: [.profiles]).save(to: defaults)
            defaults.set(true, forKey: AppFeatures.welcomeDoneKey)
            XCTAssertEqual(AppFeatures(defaults: defaults).visible, [.profiles])
        }
    }

    /// Existing users who streamed see the notice once; fresh installations, people with Streams off and anyone who
    /// has seen it don't.
    func testStreamsOptionalNoticeOnlyForExistingStreamers() throws {
        try withDefaults { defaults in
            XCTAssertFalse(StreamsOptionalNotice.shouldShow(defaults: defaults), "fresh installation")
            defaults.set(true, forKey: AppFeatures.welcomeDoneKey)
            XCTAssertTrue(StreamsOptionalNotice.shouldShow(defaults: defaults), "existing, never chose: every feature")
            AppFeatures(enabled: [.profiles]).save(to: defaults)
            XCTAssertFalse(StreamsOptionalNotice.shouldShow(defaults: defaults), "Streams already off")
            AppFeatures(enabled: [.streams]).save(to: defaults)
            XCTAssertTrue(StreamsOptionalNotice.shouldShow(defaults: defaults))
            StreamsOptionalNotice.markShown(defaults: defaults)
            XCTAssertFalse(StreamsOptionalNotice.shouldShow(defaults: defaults))
            XCTAssertEqual(AppFeatures(defaults: defaults).visible, [.profiles, .streams], "the notice never changes the choice")
        }
    }

    func testEveryCombinationPersistsAndChoosesOnlyVisibleTabs() throws {
        try withDefaults { defaults in
            for bits in 0..<4 {
                let enabled = Set(AppFeature.allCases.enumerated().compactMap { bits & (1 << $0.offset) != 0 ? $0.element : nil })
                let selection = AppFeatures(enabled: enabled)
                selection.save(to: defaults)
                let restored = AppFeatures(defaults: defaults)
                XCTAssertEqual(restored, selection)
                for feature in AppFeature.allCases {
                    if let tab = restored.selection(feature) { XCTAssertTrue(restored.contains(tab)) }
                    else { XCTFail("Remapping is always visible") }
                    if restored.contains(feature) { XCTAssertEqual(restored.selection(feature), feature) }
                }
            }
        }
    }

    func testHideAndShowPreservesSavedFeatureDataAndExplicitPreferences() throws {
        try withDefaults { defaults in
            let data = Data("saved profile contents".utf8)
            defaults.set(data, forKey: "existingProfiles")
            defaults.set(["host": "paired PC", "certificate": "test fixture"], forKey: "existingHosts")
            defaults.set(["game": "installed", "wine": "10.0"], forKey: "existingGames")
            defaults.set(false, forKey: "steamControllerExclusiveAccess")
            let before = defaults.dictionaryRepresentation()
            AppFeatures(enabled: []).save(to: defaults)
            XCTAssertEqual(AppFeatures(defaults: defaults).enabled, [.profiles])
            AppFeatures().save(to: defaults)
            XCTAssertEqual(AppFeatures(defaults: defaults).visible, AppFeature.allCases)
            for key in ["existingProfiles", "existingHosts", "existingGames", "steamControllerExclusiveAccess"] {
                XCTAssertEqual(defaults.object(forKey: key) as? NSObject, before[key] as? NSObject)
            }
        }
    }

    func testUnknownFeaturesDoNotCreateInvalidNavigation() throws {
        try withDefaults { defaults in
            defaults.set(["futurePlugin", "streams"], forKey: AppFeatures.defaultsKey)
            XCTAssertEqual(AppFeatures(defaults: defaults).visible, [.profiles, .streams])
            defaults.set([String](), forKey: AppFeatures.defaultsKey)
            XCTAssertEqual(AppFeatures(defaults: defaults).visible, [.profiles], "an empty list (all hidden) still keeps Remapping")
            XCTAssertEqual(AppFeatures(defaults: defaults).selection(.streams), .profiles)
        }
    }

    /// Windows games moved to Nokcandu-Launcher: a saved "games" is skipped, and someone who showed only games gets
    /// every remaining feature instead of an empty window.
    func testSavedGamesFeatureFromEarlierVersions() throws {
        try withDefaults { defaults in
            defaults.set(["games", "streams"], forKey: AppFeatures.defaultsKey)
            XCTAssertEqual(AppFeatures(defaults: defaults).visible, [.profiles, .streams])
            defaults.set(["games"], forKey: AppFeatures.defaultsKey)
            XCTAssertEqual(AppFeatures(defaults: defaults).visible, AppFeature.allCases)
            defaults.set(true, forKey: AppFeatures.welcomeDoneKey)
            XCTAssertEqual(AppFeatures(defaults: defaults).visible, AppFeature.allCases)
        }
    }

    /// Remapping is Nokcandu's identity: it can't be left out, in code, in a saved choice or by editing the set.
    func testRemappingIsAlwaysOn() throws {
        XCTAssertTrue(AppFeatures(enabled: [.streams]).contains(.profiles))
        XCTAssertTrue(AppFeatures(enabled: []).allowsProfile(inStream: false))
        var features = AppFeatures(enabled: [.profiles, .streams])
        features.enabled.remove(.profiles)
        XCTAssertTrue(features.contains(.profiles))
        try withDefaults { defaults in
            defaults.set(["streams"], forKey: AppFeatures.defaultsKey)
            XCTAssertTrue(AppFeatures(defaults: defaults).contains(.profiles), "saved by a version that could hide it")
        }
    }

    func testBackgroundOwnershipFollowsOnlyTheExclusivePreference() {
        XCTAssertTrue(AppFeatures(enabled: [.streams]).ownsControllersInBackground(exclusivePreference: true))
        XCTAssertFalse(AppFeatures().ownsControllersInBackground(exclusivePreference: false))
        XCTAssertTrue(AppFeatures().ownsControllersInBackground(exclusivePreference: true))
    }
}
