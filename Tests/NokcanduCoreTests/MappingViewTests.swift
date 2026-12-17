import XCTest
import CoreGraphics
@testable import NokcanduCore

/// The profile editor's mapping labels (both views), the compact view's captions and the schematic's routing.
final class MappingViewTests: XCTestCase {
    // MARK: Labels

    func testModifiersAreTheirSymbolsWithTheirSide() {
        XCTAssertEqual(PadEditorLabel.key(55), "L⌘")
        XCTAssertEqual(PadEditorLabel.key(54), "R⌘")
        XCTAssertEqual(PadEditorLabel.key(58), "L⌥")
        XCTAssertEqual(PadEditorLabel.key(59), "L⌃")
        XCTAssertEqual(PadEditorLabel.key(60), "R⇧")
        XCTAssertEqual(PadEditorLabel.key(126), "↑")
    }

    func testAKeyCombinationIsWrittenInFull() {
        let title: (PadProfiles.Output) -> String? = { o in
            if case .key(let k) = o { return PadEditorLabel.key(k) }
            return o.title(nil)
        }
        // Command + Option + E (issue 20's example), however many modifiers.
        XCTAssertEqual(PadEditorLabel.join([.key(55), .key(58), .key(14)], title: title), "L⌘+L⌥+E")
        XCTAssertEqual(PadEditorLabel.join([.key(59), .key(56), .key(53)], title: title), "L⌃+L⇧+Esc")
        // Not a combination: the first two and how many more.
        XCTAssertEqual(PadEditorLabel.join([.key(14), .key(15), .key(17)], title: title), "E + R +1")
        XCTAssertNil(PadEditorLabel.join([], title: title))
    }

    // MARK: Compact captions

    func testCaptionsNeverCoverAControlOrEachOther() {
        // Three buttons in a tight row: below is taken by the middle one's neighbours, so they must spread out.
        let a = CGRect(x: 100, y: 100, width: 28, height: 28), b = a.offsetBy(dx: 34, dy: 0), c = b.offsetBy(dx: 34, dy: 0)
        let blocker = CGRect(x: 90, y: 131, width: 130, height: 20)     // right below all three
        let items = [a, b, c].enumerated().map { CompactCaptions.Item(id: "\($0.offset)", control: $0.element, places: [.below, .above, .left, .right]) }
        let placed = CompactCaptions.fit(items, obstacles: [a, b, c, blocker], bounds: CGRect(x: 0, y: 0, width: 400, height: 300))
        let rects = placed.values.filter { !$0.crowded }.map(\.rect)
        XCTAssertEqual(rects.count, 3)
        for (i, r) in rects.enumerated() {
            for o in [a, b, c, blocker] { XCTAssertFalse(r.intersects(o.insetBy(dx: 0.5, dy: 0.5)), "\(r) covers \(o)") }
            for q in rects[(i + 1)...] { XCTAssertFalse(r.intersects(q), "\(r) covers \(q)") }
        }
    }

    func testACaptionWithNoRoomIsLeftOutRatherThanDrawnOverSomething() {
        let control = CGRect(x: 10, y: 10, width: 20, height: 20)
        let walls = [CGRect(x: 0, y: 0, width: 40, height: 9), CGRect(x: 0, y: 31, width: 40, height: 9),
                     CGRect(x: 0, y: 0, width: 9, height: 40), CGRect(x: 31, y: 0, width: 9, height: 40)]
        let placed = CompactCaptions.fit([.init(id: "x", control: control, places: [.below, .above, .left, .right])],
                                         obstacles: [control] + walls, bounds: CGRect(x: 0, y: 0, width: 40, height: 40))
        XCTAssertEqual(placed["x"]?.crowded, true)
        XCTAssertEqual(placed["x"]?.rect.isNull, true)
    }

    // MARK: Schematic

    /// A symmetric controller: two columns of buttons, each a mirror of the other, and a block in the middle.
    func symmetricLayout() -> ([MappingSchematic.Callout], [MappingSchematic.Obstacle]) {
        var callouts: [MappingSchematic.Callout] = [], obstacles: [MappingSchematic.Obstacle] = []
        for (n, y) in [120.0, 150, 180, 210].enumerated() {
            for (side, x) in [(MappingSchematic.Side.left, 330.0), (.right, 470.0)] {
                for dx in [0.0, 30] {
                    let id = "\(side)-\(n)-\(Int(dx))"
                    let cx = side == .left ? x + dx : x - dx
                    obstacles.append(.init(id: id, rect: CGRect(x: cx - 10, y: y - 10, width: 20, height: 20), round: true))
                    callouts.append(.init(id: id, anchor: CGPoint(x: cx, y: y), side: side, height: 17, own: [id]))
                }
            }
        }
        obstacles.append(.init(id: "middle", rect: CGRect(x: 380, y: 100, width: 40, height: 140)))
        return (callouts, obstacles)
    }

    func testTheSchematicKeepsItsRules() {
        let (callouts, obstacles) = symmetricLayout()
        let result = MappingSchematic.layout(callouts, obstacles: obstacles, inner: CGRect(x: 300, y: 90, width: 200, height: 160),
                                             canvas: CGSize(width: 800, height: 340), labelWidth: 120)
        XCTAssertEqual(result.problems, [])
        XCTAssertEqual(result.placed.count, callouts.count)
        for p in result.placed {
            // Straight, 45° or 90° only.
            for (a, b) in zip(p.path, p.path.dropFirst()) {
                let dx = abs(b.x - a.x), dy = abs(b.y - a.y)
                XCTAssertTrue(dx < 0.01 || dy < 0.01 || abs(dx - dy) < 0.01, "\(p.id) turns at another angle")
            }
            XCTAssertEqual(p.terminal.x, p.side == .left ? 120 : 680, accuracy: 0.01, "\(p.id) ends at its column")
        }
    }

    func testMirrorImageControlsGetMirrorImageLines() {
        let (callouts, obstacles) = symmetricLayout()
        let result = MappingSchematic.layout(callouts, obstacles: obstacles, inner: CGRect(x: 300, y: 90, width: 200, height: 160),
                                             canvas: CGSize(width: 800, height: 340), labelWidth: 120)
        let byID = Dictionary(uniqueKeysWithValues: result.placed.map { ($0.id, $0) })
        for p in result.placed where p.side == .left {
            guard let twin = byID[p.id.replacingOccurrences(of: "left", with: "right")] else { return XCTFail("no twin for \(p.id)") }
            XCTAssertEqual(p.label.minY, twin.label.minY, accuracy: 0.5)
            XCTAssertEqual(p.path.count, twin.path.count)
            for (a, b) in zip(p.path, twin.path) {
                XCTAssertEqual(a.x, 800 - b.x, accuracy: 0.5); XCTAssertEqual(a.y, b.y, accuracy: 0.5)
            }
        }
    }

    func testProblemsAreFound() {
        let label = CGRect(x: 0, y: 0, width: 50, height: 20)
        let crossing = [MappingSchematic.Placed(id: "a", side: .left, label: label, path: [CGPoint(x: 100, y: 0), CGPoint(x: 200, y: 37)]),
                        MappingSchematic.Placed(id: "b", side: .left, label: label.offsetBy(dx: 0, dy: 10), path: [CGPoint(x: 150, y: -20), CGPoint(x: 150, y: 80)])]
        let problems = MappingSchematic.problems(crossing, obstacles: [], owners: [:], canvas: CGSize(width: 300, height: 100), clearance: 3)
        XCTAssertTrue(problems.contains { $0.contains("other than 45° or 90°") })
        XCTAssertTrue(problems.contains { $0.contains("meets b's line") })
        XCTAssertTrue(problems.contains { $0.contains("over b's label") })
    }
}
