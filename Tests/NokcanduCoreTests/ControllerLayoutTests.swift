import XCTest
import CoreGraphics
@testable import NokcanduCore

/// Custom controller layouts (GitHub issue 23): reading Nokcandu's and ControllerKeys's files, checking them,
/// panels and groups, the library on disk, and which layout a profile's picture uses.
final class ControllerLayoutTests: XCTestCase {
    /// The first bytes of a PNG 200 × 100 (all `ImageKind` reads).
    static let png200x100: String = {
        var b: [UInt8] = [0x89, 0x50, 0x4E, 0x47, 0x0D, 0x0A, 0x1A, 0x0A, 0, 0, 0, 13, 0x49, 0x48, 0x44, 0x52]
        b += [0, 0, 0, 200, 0, 0, 0, 100, 8, 6, 0, 0, 0]
        return Data(b).base64EncodedString()
    }()

    func json(_ object: [String: Any]) -> Data { try! JSONSerialization.data(withJSONObject: object) }

    /// A file in ControllerKeys's shape: its input names, a panel with a cross on the D-pad.
    var controllerKeysFile: Data {
        json(["version": 1, "id": "TEST-1", "name": "Test pad", "buttonStyle": "nintendo", "image": Self.png200x100, "controls": [
            ["input": "leftBumper", "x": 0.1, "y": 0.1, "width": 0.1, "height": 0.05, "group": "leftShoulder", "panel": ["dx": -0.4, "dy": -0.02]],
            ["input": "leftTrigger", "x": 0.25, "y": 0.08, "width": 0.1, "height": 0.06, "group": "leftShoulder", "label": "L2"],
            ["input": "dpadUp", "x": 0.2, "y": 0.4, "width": 0.06, "height": 0.1, "group": "dpad", "panel": ["dx": -0.4, "dy": 0.1, "arrangement": "cross"]],
            ["input": "dpadLeft", "x": 0.13, "y": 0.5, "width": 0.07, "height": 0.08, "group": "dpad"],
            ["input": "dpadRight", "x": 0.26, "y": 0.5, "width": 0.07, "height": 0.08, "group": "dpad"],
            ["input": "dpadDown", "x": 0.2, "y": 0.58, "width": 0.06, "height": 0.1, "group": "dpad"],
            ["input": "view", "x": 0.4, "y": 0.6, "width": 0.06, "height": 0.05],
            ["input": "xbox", "x": 0.47, "y": 0.6, "width": 0.05, "height": 0.07],
            ["input": "menu", "x": 0.54, "y": 0.6, "width": 0.06, "height": 0.05],
            ["input": "leftThumbstick", "x": 0.3, "y": 0.7, "width": 0.12, "height": 0.2],
        ]])
    }

    func testControllerKeysFilesAreReadWithNokcanduNames() throws {
        let parsed = try ControllerLayout.parse(controllerKeysFile)
        let l = parsed.layout
        XCTAssertEqual(l.id, "TEST-1")
        XCTAssertEqual(l.buttonStyle, .nintendo)
        XCTAssertEqual(l.controls.map(\.input), ["lb", "lt", "up", "left", "right", "down", "back", "guide", "start", "lstick"])
        XCTAssertEqual(l.aspect ?? 0, 2, accuracy: 0.001, "read from the PNG's header")
        XCTAssertEqual(l.control(.input(.lt))?.label, "L2")
        XCTAssertTrue(parsed.warnings.isEmpty, "\(parsed.warnings)")
        // Written back in Nokcandu's own names, and read again unchanged.
        let again = try ControllerLayout.parse(l.encoded()).layout
        XCTAssertEqual(again, l)
    }

    func testGroupsShareAPanelInClockwiseOrder() throws {
        let l = try ControllerLayout.parse(controllerKeysFile).layout
        let groups = l.groups
        XCTAssertEqual(groups.map(\.id), ["group:leftShoulder", "group:dpad", "back", "guide", "start", "lstick"])
        let dpad = groups[1]
        XCTAssertEqual(dpad.members, [.input(.up), .input(.right), .input(.down), .input(.left)], "clockwise from the top")
        XCTAssertEqual(dpad.arrangement, .cross)
        XCTAssertEqual(dpad.panel?.dx, -0.4)
        XCTAssertEqual(groups[0].panel?.dy, -0.02, "the group's panel comes from whichever member has one")
    }

    func testPanelOrderIsKept() throws {
        let data = json(["id": "o", "image": Self.png200x100, "controls": [
            ["input": "a", "x": 0.5, "y": 0.5, "width": 0.05, "height": 0.05, "group": "face", "panel": ["order": ["x", "a"]]],
            ["input": "x", "x": 0.4, "y": 0.4, "width": 0.05, "height": 0.05, "group": "face"],
        ]])
        XCTAssertEqual(try ControllerLayout.parse(data).layout.groups.first?.members, [.input(.x), .input(.a)])
    }

    func testUnusableControlsAreLeftOutWithAWarning() throws {
        let data = json(["id": "w", "image": Self.png200x100, "controls": [
            ["input": "a", "x": 0.5, "y": 0.5, "width": 0.05, "height": 0.05],
            ["input": "a", "x": 0.6, "y": 0.5, "width": 0.05, "height": 0.05],            // twice
            ["input": "warpDrive", "x": 0.1, "y": 0.1, "width": 0.05, "height": 0.05],     // unknown
            ["input": "tz1", "x": 0.1, "y": 0.1, "width": 0.05, "height": 0.05],           // a touch zone: not a control on the picture
            ["input": "b", "x": 1.2, "y": 0.5, "width": 0.05, "height": 0.05],             // outside the image
            ["input": "y", "x": 0.2, "y": 0.5, "width": 0, "height": 0.05],                // no size
            ["input": "x", "x": 0.3, "y": 0.5, "width": 0.05, "height": 0.05, "shape": "hexagon"],
        ]])
        let parsed = try ControllerLayout.parse(data)
        XCTAssertEqual(parsed.layout.controls.map(\.input), ["a", "x"])
        XCTAssertNil(parsed.layout.controls[1].shape, "an unknown shape falls back to the usual one")
        XCTAssertEqual(parsed.warnings.count, 6, "\(parsed.warnings)")
    }

    func testBrokenFilesAreRefusedWithAReason() {
        func problem(_ d: Data) -> String? {
            do { _ = try ControllerLayout.parse(d); return nil } catch { return (error as? ControllerLayout.Problem)?.message }
        }
        XCTAssertNotNil(problem(Data("not json".utf8))?.range(of: "isn't valid JSON"))
        XCTAssertNotNil(problem(json(["controls": []]))?.range(of: "no “image”"))
        XCTAssertNotNil(problem(json(["image": "@@@", "controls": []]))?.range(of: "Base64"))
        XCTAssertNotNil(problem(json(["image": Data("hello".utf8).base64EncodedString(), "controls": []]))?.range(of: "PNG, JPEG or SVG"))
        XCTAssertNotNil(problem(json(["image": Self.png200x100, "controls": []]))?.range(of: "no “controls”"))
        XCTAssertNotNil(problem(json(["version": 2, "image": Self.png200x100, "controls": [["input": "a"]]]))?.range(of: "newer Nokcandu"))
        XCTAssertNotNil(problem(json(["image": Self.png200x100, "controls": [["input": "nothing", "x": 0, "y": 0, "width": 0.1, "height": 0.1]]]))?.range(of: "None of the layout's controls"))
    }

    func testImageSizesAreRead() {
        let svg = Data(#"<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 300 150"><rect/></svg>"#.utf8)
        XCTAssertEqual(ControllerLayout.ImageKind(svg), .svg)
        XCTAssertEqual(ControllerLayout.ImageKind.svg.size(of: svg), CGSize(width: 300, height: 150))
        let sized = Data(#"<svg width="64px" height="32px" xmlns="http://www.w3.org/2000/svg"/>"#.utf8)
        XCTAssertEqual(ControllerLayout.ImageKind.svg.size(of: sized), CGSize(width: 64, height: 32))
        // JPEG: SOI, an APP0 segment, then SOF0 with height 120 and width 160.
        let jpeg = Data([0xFF, 0xD8, 0xFF, 0xE0, 0x00, 0x04, 0x00, 0x00, 0xFF, 0xC0, 0x00, 0x11, 0x08, 0x00, 0x78, 0x00, 0xA0, 0x03, 0, 0, 0, 0, 0, 0])
        XCTAssertEqual(ControllerLayout.ImageKind(jpeg), .jpeg)
        XCTAssertEqual(ControllerLayout.ImageKind.jpeg.size(of: jpeg), CGSize(width: 160, height: 120))
        // A data: URL prefix is allowed.
        let prefixed = json(["id": "d", "image": "data:image/png;base64," + Self.png200x100, "controls": [["input": "a", "x": 0.5, "y": 0.5, "width": 0.05, "height": 0.05]]])
        XCTAssertNoThrow(try ControllerLayout.parse(prefixed))
    }

    func testControllerIDsAreNormalised() {
        XCTAssertEqual(ControllerLayout.normalisedControllerID("2dc8:6006"), "2DC8:6006")
        XCTAssertEqual(ControllerLayout.normalisedControllerID("0x2DC8:0x6006"), "2DC8:6006")
        XCTAssertEqual(ControllerLayout.normalisedControllerID("45e-b13"), "045E:0B13")
        XCTAssertNil(ControllerLayout.normalisedControllerID("xbox"))
        XCTAssertNil(ControllerLayout.normalisedControllerID("12345:1"))
    }

    func testGeometryFollowsTheImage() throws {
        let l = try ControllerLayout.parse(controllerKeysFile).layout
        let img = l.imageRect(in: CGSize(width: 400, height: 400))
        XCTAssertEqual(img, CGRect(x: 0, y: 100, width: 400, height: 200), "a 2:1 image, as large as fits, centred")
        let up = ControllerLayout.rect(l.control(.input(.up))!, in: img)
        XCTAssertEqual(up.minX, 80, accuracy: 0.001); XCTAssertEqual(up.minY, 180, accuracy: 0.001)
        XCTAssertEqual(up.width, 24, accuracy: 0.001); XCTAssertEqual(up.height, 20, accuracy: 0.001)
    }

    func testExampleLayoutIsValidAndMatchesTheDocs() throws {
        let example = ControllerLayout.example
        let parsed = try ControllerLayout.parse(example.encoded())
        XCTAssertTrue(parsed.warnings.isEmpty, "\(parsed.warnings)")
        XCTAssertEqual(parsed.layout, example)
        XCTAssertEqual(Set(example.targets.map(\.target)).count, 17)
        XCTAssertEqual(example.imageKind, .svg)
        // The documented example file is this layout (regenerate with NOKCANDU_WRITE_LAYOUT_EXAMPLE=1).
        let docs = URL(fileURLWithPath: #filePath).deletingLastPathComponent().deletingLastPathComponent().deletingLastPathComponent()
            .appendingPathComponent("docs/examples/example-controller.nokcandu-layout")
        if ProcessInfo.processInfo.environment["NOKCANDU_WRITE_LAYOUT_EXAMPLE"] != nil {
            try FileManager.default.createDirectory(at: docs.deletingLastPathComponent(), withIntermediateDirectories: true)
            try example.encoded().write(to: docs)
        }
        XCTAssertEqual(try ControllerLayout.parse(Data(contentsOf: docs)).layout, example)
    }

    // MARK: Library

    func tempLibrary() -> ControllerLayoutLibrary {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("layouts-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        return ControllerLayoutLibrary(folder: dir)
    }

    func testImportReplaceAndDelete() throws {
        let lib = tempLibrary()
        var l = try ControllerLayout.parse(controllerKeysFile).layout
        l.controllers = ["2DC8:6006"]
        XCTAssertEqual(try lib.save(l), .added)
        XCTAssertEqual(lib.all().map(\.id), ["TEST-1"])
        XCTAssertEqual(lib.assignments(), ["2DC8:6006": "TEST-1"], "a listed controller without a layout gets it")
        // A revised file with the same id replaces it, and the controller keeps it.
        var revised = l; revised.name = "Test pad v2"
        XCTAssertEqual(try lib.save(revised), .replaced(previousName: "Test pad"))
        XCTAssertEqual(lib.all().map(\.name), ["Test pad v2"])
        XCTAssertEqual(lib.assignments()["2DC8:6006"], "TEST-1")
        // Who uses it, then deleting it: controllers forget it; profiles keep their choice and fall back.
        var p = PadProfiles.Profile(name: "Racing"); p.controllerLayout = "TEST-1"
        let users = lib.users(of: "TEST-1", profiles: [p, PadProfiles.Profile(name: "Other")])
        XCTAssertEqual(users.controllers, ["2DC8:6006"]); XCTAssertEqual(users.profiles, ["Racing"])
        try lib.delete("TEST-1")
        XCTAssertTrue(lib.all().isEmpty)
        XCTAssertTrue(lib.assignments().isEmpty)
        XCTAssertNil(ControllerLayout.resolve(profileChoice: p.controllerLayout, connected: ["2DC8:6006"], assignments: lib.assignments(), available: []))
    }

    func testReplacingKeepsOnlyTheRevisedFile() throws {
        let lib = tempLibrary()
        try lib.save(ControllerLayout.example)
        // An older copy of the same layout put in the folder by hand under another name, sorting before the new one.
        var old = ControllerLayout.example; old.name = "A old copy"
        try old.encoded().write(to: lib.folder.appendingPathComponent("aaa-copy.nokcandu-layout"))
        var revised = ControllerLayout.example; revised.name = "Revised"; revised.aspect = 2
        XCTAssertEqual(lib.all().map(\.name), [ControllerLayout.example.name], "the file save writes wins over a copy")
        try lib.save(revised)
        XCTAssertEqual(lib.all().map(\.name), ["Revised"])
        XCTAssertEqual(try FileManager.default.contentsOfDirectory(atPath: lib.folder.path).filter { $0.hasSuffix(ControllerLayout.fileExtension) },
                       [lib.url(for: revised.id).lastPathComponent], "older copies with the same id are removed")
        // Files with other ids are left alone.
        var other = ControllerLayout.example; other.id = "other"; other.name = "Other"
        try other.encoded().write(to: lib.folder.appendingPathComponent("zzz.nokcandu-layout"))
        try lib.save(revised)
        XCTAssertEqual(Set(lib.all().map(\.id)), [revised.id, "other"])
        // Delete removes every file with the id.
        try old.encoded().write(to: lib.folder.appendingPathComponent("aaa-copy.nokcandu-layout"))
        try lib.delete(revised.id)
        XCTAssertEqual(lib.all().map(\.id), ["other"])
    }

    func testSavingAnIDThatDiffersOnlyInCaseKeepsTheFile() throws {
        let lib = tempLibrary()
        var lower = ControllerLayout.example; lower.id = "pad"; lower.name = "Lower"
        try lib.save(lower)
        var upper = lower; upper.id = "Pad"; upper.name = "Upper"
        try lib.save(upper)
        XCTAssertTrue(lib.all().contains { $0.id == "Pad" }, "the file just written is never removed as an old copy")
    }

    func testAReplacedImageIsDecodedAgain() {
        var cache = ControllerLayoutImageCache<Int>()
        var decodes = 0
        let decode: (Data) -> Int? = { decodes += 1; return $0.count }
        let l = ControllerLayout.example
        let first = cache.image(for: l, decode: decode)
        XCTAssertEqual(cache.image(for: l, decode: decode), first); XCTAssertEqual(decodes, 1, "the same image is decoded once")
        var revised = l; revised.image = Data("<svg xmlns='http://www.w3.org/2000/svg' width='4' height='2'/>".utf8).base64EncodedString()
        XCTAssertEqual(cache.image(for: revised, decode: decode), Data(base64Encoded: revised.image)!.count, "same id, new image: decoded again")
        XCTAssertEqual(decodes, 2)
        cache.keep(only: [l]); XCTAssertEqual(cache.count, 0, "an entry for a changed image is dropped")
        _ = cache.image(for: l, decode: decode); cache.keep(only: [l]); XCTAssertEqual(cache.count, 1)
        cache.keep(only: []); XCTAssertEqual(cache.count, 0, "a deleted layout's image is dropped")
    }

    func testUnreadableFilesAreListedNotFatal() throws {
        let lib = tempLibrary()
        try lib.save(ControllerLayout.example)
        try Data("{".utf8).write(to: lib.folder.appendingPathComponent("broken.nokcandu-layout"))
        XCTAssertEqual(lib.all().map(\.id), [ControllerLayout.example.id])
        XCTAssertEqual(lib.unreadable().map(\.file), ["broken.nokcandu-layout"])
    }

    func testFileNamesAreSafe() {
        let lib = ControllerLayoutLibrary(folder: URL(fileURLWithPath: "/tmp/x"))
        XCTAssertEqual(lib.url(for: "../../etc/passwd").deletingLastPathComponent().path, "/tmp/x")
        XCTAssertEqual(lib.url(for: "ok-id_1").lastPathComponent, "ok-id_1.nokcandu-layout")
    }

    // MARK: Which layout a picture uses

    func testTheProfilesChoiceComesFirstThenTheControllers() {
        let a: [String: String] = ["054C:0CE6": "dualsense-photo", "2DC8:6006": "shanwan"]
        let all: Set<String> = ["dualsense-photo", "shanwan", "other"]
        XCTAssertEqual(ControllerLayout.resolve(profileChoice: nil, connected: ["2DC8:6006"], assignments: a, available: all), "shanwan")
        XCTAssertEqual(ControllerLayout.resolve(profileChoice: "other", connected: ["2DC8:6006"], assignments: a, available: all), "other")
        XCTAssertNil(ControllerLayout.resolve(profileChoice: PadProfiles.Profile.builtInLayout, connected: ["2DC8:6006"], assignments: a, available: all))
        XCTAssertNil(ControllerLayout.resolve(profileChoice: nil, connected: ["045E:0B13"], assignments: a, available: all), "no layout: the built-in picture")
        XCTAssertEqual(ControllerLayout.resolve(profileChoice: "deleted", connected: ["2DC8:6006"], assignments: a, available: all), "shanwan",
                       "a deleted choice falls back to the automatic picture")
    }

    func testProfilesWithoutAChoiceDecodeUnchanged() throws {
        let p = try JSONDecoder().decode(PadProfiles.Profile.self, from: Data(#"{"id":"p","name":"P","buildsOn":[],"layers":[{"id":"base","name":"Base","bindings":{}}]}"#.utf8))
        XCTAssertNil(p.controllerLayout)
    }

    // MARK: Control list

    func testControlListNamesEveryControl() throws {
        let data = ControllerLayout.controlList(name: "Pad", ids: "054C:0CE6", family: .playstation, extras: [.touchpad, .misc])
        let root = try XCTUnwrap(JSONSerialization.jsonObject(with: data) as? [String: Any])
        let controls = try XCTUnwrap(root["controls"] as? [[String: String]])
        XCTAssertEqual(root["buttonStyle"] as? String, "playstation")
        XCTAssertEqual(root["controllers"] as? [String], ["054C:0CE6"])
        XCTAssertEqual(controls.map { $0["input"]! }, ["lt", "rt", "lb", "rb", "lstick", "rstick", "up", "down", "left", "right", "a", "b", "x", "y", "back", "start", "guide", "misc", "touchpad"])
        XCTAssertEqual(controls.first { $0["input"] == "a" }?["name"], "Cross")
        // Every name in it reads back as a control a layout can place.
        for c in controls { XCTAssertNotNil(ControllerLayout.Target(name: c["input"]!), c["input"]!) }
    }

    // MARK: Schematic panels

    func testPanelOffsetsMoveLabelsWithoutBreakingTheRules() {
        // Two controls on the left; the lower one's panel is asked to sit at the top. Labels keep their lines'
        // order (so nothing crosses) but move towards where they're asked to be, and the drawing stays clean.
        let obstacles = [MappingSchematic.Obstacle(id: "a", rect: CGRect(x: 200, y: 100, width: 20, height: 20), round: true),
                         MappingSchematic.Obstacle(id: "b", rect: CGRect(x: 200, y: 200, width: 20, height: 20), round: true)]
        let plain = [MappingSchematic.Callout(id: "a", anchor: CGPoint(x: 210, y: 110), side: .left, height: 20, own: ["a"]),
                     MappingSchematic.Callout(id: "b", anchor: CGPoint(x: 210, y: 210), side: .left, height: 20, own: ["b"])]
        var moved = plain
        moved[1].preferredY = 250
        let inner = CGRect(x: 180, y: 80, width: 200, height: 200)
        let r1 = MappingSchematic.layout(plain, obstacles: obstacles, inner: inner, canvas: CGSize(width: 600, height: 320), labelWidth: 100)
        let r2 = MappingSchematic.layout(moved, obstacles: obstacles, inner: inner, canvas: CGSize(width: 600, height: 320), labelWidth: 100)
        XCTAssertTrue(r1.problems.isEmpty, "\(r1.problems)"); XCTAssertTrue(r2.problems.isEmpty, "\(r2.problems)")
        let b1 = r1.placed.first { $0.id == "b" }!.label, b2 = r2.placed.first { $0.id == "b" }!.label
        XCTAssertEqual(b2.midY, 250, accuracy: 0.5)
        XCTAssertGreaterThan(b2.midY, b1.midY)
    }
}
