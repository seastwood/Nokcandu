import XCTest
@testable import NokcanduCore

final class PadProfileFoldersTests: XCTestCase {
    struct P: Identifiable { let id: String }

    func testNestedFoldersPlacementAndPaths() {
        var f = PadProfileFolders()
        let fps = f.add("FPS"), tactical = f.add("Tactical", in: fps.id), rpg = f.add("RPG")
        f.place("a", in: tactical.id); f.place("b", in: fps.id)
        let all = [P(id: "a"), P(id: "b"), P(id: "c")]
        XCTAssertEqual(f.profiles(in: nil, of: all).map(\.id), ["c"])
        XCTAssertEqual(f.profiles(in: fps.id, of: all).map(\.id), ["b"])
        XCTAssertEqual(f.profiles(in: tactical.id, of: all).map(\.id), ["a"])
        XCTAssertEqual(f.children(of: nil).map(\.name), ["FPS", "RPG"])
        XCTAssertEqual(f.paths().map(\.path), ["FPS", "FPS / Tactical", "RPG"])
        XCTAssertTrue(f.isInside(tactical.id, fps.id)); XCTAssertFalse(f.isInside(rpg.id, fps.id))
    }

    func testFolderCantGoInsideItselfAndRemovingKeepsContents() {
        var f = PadProfileFolders()
        let a = f.add("A"), b = f.add("B", in: a.id), c = f.add("C", in: b.id)
        XCTAssertFalse(f.move(a.id, into: c.id)); XCTAssertFalse(f.move(a.id, into: a.id))
        XCTAssertTrue(f.move(c.id, into: nil))
        f.place("p", in: b.id)
        f.remove(b.id)
        XCTAssertEqual(f.placement["p"], a.id)
        XCTAssertNil(f.folder(b.id))
    }

    func testMissingFolderShowsAtTopAndRepairBreaksLoops() throws {
        var f = PadProfileFolders()
        f.folders = [.init(id: "x", name: "X", parent: "y"), .init(id: "y", name: "Y", parent: "x")]
        f.placement = ["p": "gone", "q": "x"]
        XCTAssertEqual(f.profiles(in: nil, of: [P(id: "p")]).map(\.id), ["p"])
        let url = FileManager.default.temporaryDirectory.appendingPathComponent(UUID().uuidString + ".json")
        defer { try? FileManager.default.removeItem(at: url) }
        try f.save(to: url)
        let back = PadProfileFolders.load(from: url)
        XCTAssertTrue(back.folders.contains { $0.parent == nil })
        XCTAssertNil(back.placement["p"]); XCTAssertEqual(back.placement["q"], "x")
    }
}
