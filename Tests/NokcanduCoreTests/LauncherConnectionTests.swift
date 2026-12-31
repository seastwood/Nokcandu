import XCTest
@testable import NokcanduCore

/// Nokcandu recognises a game launcher's games (Nokcandu-Launcher, and game apps made by Nokcandu 0.16 and earlier) only by
/// the helper inside them, and never changes them.
final class LauncherConnectionTests: XCTestCase {
    var root: URL!
    override func setUpWithError() throws {
        root = FileManager.default.temporaryDirectory.appendingPathComponent("launcher-\(UUID().uuidString)")
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
    }
    override func tearDownWithError() throws { try? FileManager.default.removeItem(at: root) }

    func makeGameApp(_ name: String, helper: Bool = true) throws -> URL {
        let app = root.appendingPathComponent("\(name).app")
        let nok = app.appendingPathComponent("Contents/SharedSupport/nokcandu")
        try FileManager.default.createDirectory(at: nok, withIntermediateDirectories: true)
        try FileManager.default.createDirectory(at: app.appendingPathComponent("Contents/SharedSupport/GameApp/\(name).app/Contents"),
                                                withIntermediateDirectories: true)
        if helper { try Data().write(to: nok.appendingPathComponent(LauncherConnection.helperName)) }
        return app
    }

    func testGameAppsAndTheProgramsInsideThemAreRecognisedByTheirHelper() throws {
        let app = try makeGameApp("Noita")
        let wrapper = try XCTUnwrap(LauncherConnection.game(appURL: app))
        XCTAssertEqual(wrapper.name, "Noita")
        XCTAssertEqual(wrapper.contents.resolvingSymlinksInPath().path, app.appendingPathComponent("Contents").resolvingSymlinksInPath().path)
        let inner = try XCTUnwrap(LauncherConnection.game(appURL: app.appendingPathComponent("Contents/SharedSupport/GameApp/Noita.app")))
        XCTAssertEqual(inner.contents.resolvingSymlinksInPath().path, wrapper.contents.resolvingSymlinksInPath().path, "the program uses its game app's helper")

        XCTAssertNil(LauncherConnection.game(appURL: try makeGameApp("Plain", helper: false)), "no helper: an ordinary app")
        XCTAssertNil(LauncherConnection.game(appURL: nil))
        XCTAssertNil(LauncherConnection.game(appURL: root.appendingPathComponent("Folder")))
    }

    func testOwnProfileOnlyForTheProcessThatWroteIt() throws {
        let game = try XCTUnwrap(LauncherConnection.game(appURL: try makeGameApp("Game")))
        XCTAssertFalse(LauncherConnection.runsOwnProfile(game, pid: 42))
        try Data("42\n".utf8).write(to: game.helperFolder.appendingPathComponent("pad-active"))
        XCTAssertTrue(LauncherConnection.runsOwnProfile(game, pid: 42))
        XCTAssertFalse(LauncherConnection.runsOwnProfile(game, pid: 43), "a stale file from an earlier run is ignored")
        try Data("0\n".utf8).write(to: game.helperFolder.appendingPathComponent("pad-active"))
        XCTAssertFalse(LauncherConnection.runsOwnProfile(game, pid: 0))
    }

    func testPlayersSeenNeedTheReportingProcessAlive() throws {
        let game = try XCTUnwrap(LauncherConnection.game(appURL: try makeGameApp("Game")))
        let file = game.helperFolder.appendingPathComponent("pad-players-seen")
        try Data("pid \(getpid())\nabc 1\ndef 2\n".utf8).write(to: file)
        XCTAssertEqual(LauncherConnection.playersSeen(game), ["abc": 1, "def": 2])
        try Data("pid 999999\nabc 1\n".utf8).write(to: file)
        XCTAssertEqual(LauncherConnection.playersSeen(game), [:], "a finished game's report is ignored")
    }

    func testRecognisingAGameChangesNothingInIt() throws {
        let app = try makeGameApp("Saved")
        let save = app.appendingPathComponent("Contents/SharedSupport/save.dat"); try Data("save".utf8).write(to: save)
        let before = try FileManager.default.subpathsOfDirectory(atPath: app.path).sorted()
        let game = try XCTUnwrap(LauncherConnection.game(appURL: app))
        _ = LauncherConnection.runsOwnProfile(game, pid: 1); _ = LauncherConnection.playersSeen(game)
        XCTAssertEqual(try FileManager.default.subpathsOfDirectory(atPath: app.path).sorted(), before)
        XCTAssertEqual(try String(contentsOf: save), "save")
    }
}

final class GamesMovedNoticeTests: XCTestCase {
    func withDefaults(_ body: (UserDefaults, URL) throws -> Void) throws {
        let name = "nokcandu-games-moved-test-" + UUID().uuidString
        let defaults = try XCTUnwrap(UserDefaults(suiteName: name))
        let root = FileManager.default.temporaryDirectory.appendingPathComponent(name)
        try FileManager.default.createDirectory(at: root, withIntermediateDirectories: true)
        defer { defaults.removePersistentDomain(forName: name); try? FileManager.default.removeItem(at: root) }
        try body(defaults, root)
    }

    func testNotShownToPeopleWhoNeverHadGames() throws {
        try withDefaults { d, root in
            let folders = [root.appendingPathComponent("Nokcandu Games")], support = root.appendingPathComponent("Support")
            XCTAssertFalse(GamesMovedNotice.shouldShow(defaults: d, folders: folders, support: support))
            try FileManager.default.createDirectory(at: folders[0], withIntermediateDirectories: true)
            try Data().write(to: folders[0].appendingPathComponent("notes.txt"))
            XCTAssertFalse(GamesMovedNotice.shouldShow(defaults: d, folders: folders, support: support), "no game apps")
            d.set(["profiles", "streams"], forKey: AppFeatures.defaultsKey)
            XCTAssertFalse(GamesMovedNotice.shouldShow(defaults: d, folders: folders, support: support))
        }
    }

    func testShownOnceForGameAppsLibraryRecordsOrTheGamesFeature() throws {
        try withDefaults { d, root in
            let folders = [root.appendingPathComponent("Nokcandu Games")], support = root.appendingPathComponent("Support")
            try FileManager.default.createDirectory(at: folders[0].appendingPathComponent("Game.app"), withIntermediateDirectories: true)
            XCTAssertTrue(GamesMovedNotice.shouldShow(defaults: d, folders: folders, support: support))
            GamesMovedNotice.markShown(defaults: d)
            XCTAssertFalse(GamesMovedNotice.shouldShow(defaults: d, folders: folders, support: support), "only once")
            XCTAssertTrue(FileManager.default.fileExists(atPath: folders[0].appendingPathComponent("Game.app").path), "nothing is moved or removed")
        }
        try withDefaults { d, root in
            let support = root.appendingPathComponent("Support")
            try FileManager.default.createDirectory(at: support.appendingPathComponent("Runtimes"), withIntermediateDirectories: true)
            XCTAssertTrue(GamesMovedNotice.shouldShow(defaults: d, folders: [], support: support))
        }
        try withDefaults { d, root in
            d.set(["games"], forKey: AppFeatures.defaultsKey)
            XCTAssertTrue(GamesMovedNotice.shouldShow(defaults: d, folders: [], support: root))
        }
    }
}
