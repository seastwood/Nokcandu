import XCTest
import CoreGraphics
@testable import NokcanduCore

/// Edit Layout in the profile editor: correcting which control a region is, renaming, moving, adding and removing
/// regions, and keeping the version an edit replaced.
final class ControllerLayoutEditingTests: XCTestCase {
    /// Home and Capture placed the wrong way round (as in an imported file), in one group with a panel order.
    func swappedLayout() throws -> ControllerLayout {
        let data = try JSONSerialization.data(withJSONObject: ["id": "swap", "name": "Swap", "image": ControllerLayoutTests.png200x100, "controls": [
            ["input": "guide", "x": 0.4, "y": 0.6, "width": 0.05, "height": 0.08, "group": "special", "panel": ["dx": -0.4, "order": ["guide", "misc"]]],
            ["input": "misc", "x": 0.52, "y": 0.6, "width": 0.05, "height": 0.08, "group": "special", "label": "♥", "shape": "pill"],
            ["input": "a", "x": 0.7, "y": 0.4, "width": 0.06, "height": 0.1],
        ]])
        return try ControllerLayout.parse(data).layout
    }

    func testChoosingAControlAlreadyPlacedSwapsTheTwo() throws {
        let l = try swappedLayout()
        let fixed = l.reassigning(.input(.guide), to: .input(.misc))
        XCTAssertEqual(fixed.controls.map(\.input), ["misc", "guide", "a"], "only what each region reads changes")
        XCTAssertEqual(fixed.controls.map(\.x), l.controls.map(\.x))
        XCTAssertEqual(fixed.control(.input(.guide))?.label, "♥", "a region's name on the picture stays with the region")
        XCTAssertEqual(fixed.control(.input(.guide))?.shape, .pill)
        XCTAssertEqual(fixed.controls[0].panel?.order, ["misc", "guide"], "each region keeps its place in the panel")
        XCTAssertEqual(fixed.groups.first?.members, [.input(.misc), .input(.guide)])
        XCTAssertEqual(try ControllerLayout.parse(fixed.encoded()).layout, fixed, "saved and read back unchanged")
        XCTAssertEqual(fixed.reassigning(.input(.misc), to: .input(.guide)), l, "swapping back restores it")
    }

    func testChoosingAControlNotPlacedRenamesTheRegion() throws {
        let l = try swappedLayout().reassigning(.input(.a), to: .stick(1))
        XCTAssertEqual(l.controls.map(\.input), ["guide", "misc", "rstick"])
        XCTAssertTrue(l.unplacedTargets.contains(.input(.a)))
        XCTAssertFalse(l.unplacedTargets.contains(.stick(1)))
        XCTAssertEqual(l.reassigning(.input(.b), to: .input(.x)), l, "a control that isn't placed changes nothing")
    }

    func testPressesNameTheirControl() {
        XCTAssertEqual(ControllerLayout.Target(pressed: .ls), .stick(0))
        XCTAssertEqual(ControllerLayout.Target(pressed: .rs), .stick(1))
        XCTAssertEqual(ControllerLayout.Target(pressed: .misc), .input(.misc))
        XCTAssertNil(ControllerLayout.Target(pressed: .ltfull), "a full pull belongs to the trigger already on the picture")
    }

    func testLabelsShapesAndBoxesStayValid() throws {
        var l = try swappedLayout()
        l = l.relabelling(.input(.a), "A very long button name")
        XCTAssertEqual(l.control(.input(.a))?.label, "A very long ")
        XCTAssertNil(l.relabelling(.input(.a), "   ").control(.input(.a))?.label)
        l = l.reshaping(.input(.a), .rounded)
        XCTAssertEqual(l.shape(.input(.a)), .rounded)
        l = l.moving(.input(.a), to: CGRect(x: 0.98, y: -0.3, width: 0.1, height: 0.0001))
        let c = try XCTUnwrap(l.control(.input(.a)))
        XCTAssertEqual(c.x, 0.9, accuracy: 1e-9, "kept inside the image")
        XCTAssertEqual(c.y, 0)
        XCTAssertEqual(c.height, ControllerLayout.smallestRegion)
        XCTAssertEqual(l.moving(.input(.a), to: CGRect(x: CGFloat.nan, y: 0, width: 0.1, height: 0.1)), l)
        XCTAssertEqual(try ControllerLayout.parse(l.encoded()).layout, l)
    }

    func testAddingAndRemovingControls() throws {
        var l = try swappedLayout().adding(.stick(0))
        let stick = try XCTUnwrap(l.control(.stick(0)))
        XCTAssertEqual(stick.x + stick.width / 2, 0.5, accuracy: 1e-9)
        XCTAssertEqual(l.adding(.stick(0)), l, "a control is placed once")
        // Removing the control that holds its group's panel hands the panel on, and drops it from panel orders.
        l = l.removing(.input(.guide))
        XCTAssertNil(l.control(.input(.guide)))
        XCTAssertEqual(l.control(.input(.misc))?.panel?.dx, -0.4)
        XCTAssertEqual(l.control(.input(.misc))?.panel?.order, ["misc"])
        XCTAssertEqual(try ControllerLayout.parse(l.encoded()).layout, l)
        let one = l.removing(.input(.misc)).removing(.stick(0))
        XCTAssertEqual(one.controls.count, 1)
        XCTAssertEqual(one.removing(.input(.a)), one, "a layout keeps at least one control")
    }

    func testAnEditKeepsTheVersionItReplaces() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("layouts-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let lib = ControllerLayoutLibrary(folder: dir)
        let original = try swappedLayout()
        try lib.save(original, keepingPrevious: true)
        XCTAssertNil(lib.previousVersion(original.id), "nothing to keep for a new layout")
        let fixed = original.reassigning(.input(.guide), to: .input(.misc))
        XCTAssertEqual(try lib.save(fixed, keepingPrevious: true), .replaced(previousName: "Swap"))
        XCTAssertEqual(lib.layout(original.id), fixed)
        XCTAssertEqual(lib.previousVersion(original.id), original)
        XCTAssertEqual(lib.all().map(\.id), [original.id], "the kept version isn't listed as a layout")
        try lib.restorePrevious(original.id)
        XCTAssertEqual(lib.layout(original.id), original)
        XCTAssertEqual(lib.previousVersion(original.id), fixed, "restoring again undoes the restore")
        try lib.delete(original.id)
        XCTAssertNil(lib.previousVersion(original.id), "deleting a layout removes its kept version too")
        XCTAssertThrowsError(try lib.restorePrevious(original.id))
    }

    func testAnEditOfAFileUnderAnotherNameKeepsThatFile() throws {
        let dir = FileManager.default.temporaryDirectory.appendingPathComponent("layouts-\(UUID().uuidString)", isDirectory: true)
        addTeardownBlock { try? FileManager.default.removeItem(at: dir) }
        let lib = ControllerLayoutLibrary(folder: dir)
        let original = try swappedLayout()
        try FileManager.default.createDirectory(at: dir, withIntermediateDirectories: true)
        try original.encoded().write(to: dir.appendingPathComponent("Copied by hand.nokcandu-layout"))
        try lib.save(original.reassigning(.input(.guide), to: .input(.misc)), keepingPrevious: true)
        XCTAssertEqual(lib.previousVersion(original.id), original, "the copy save removes is kept as the previous version")
    }
}
