import XCTest
@testable import NokcanduCore

final class PadLayerReachTests: XCTestCase {
    private func b(_ o: PadProfiles.Output) -> PadProfiles.Binding { .as(o) }

    func testTargetsAndBase() {
        let layers: PadLayerReach.Layers = [("Base", [:]), ("Drive", [:])]
        XCTAssertEqual(PadLayerReach.target(b(.layerToggle("drive")), layers: layers), 1)
        XCTAssertEqual(PadLayerReach.target(b(.layerHold("Drive")), layers: layers), 1)
        XCTAssertEqual(PadLayerReach.target(b(.layersOff), layers: layers), 0)
        XCTAssertNil(PadLayerReach.target(b(.key(1)), layers: layers))
    }

    func testStuckLayers() {
        // Drive is toggled on from the base layer and nothing in it turns it off (back toggles a layer below).
        var layers: PadLayerReach.Layers = [
            ("Base", [.back: b(.layerToggle("Drive")), .lb: b(.layerHold("Menu"))]),
            ("Drive", [.back: b(.key(5))]),
            ("Menu", [:]),
        ]
        XCTAssertEqual(PadLayerReach.stuck(layers), [1], "Menu is only held, so it's never stuck")
        // The base layer's Back reaches Drive where Drive has none of its own: that toggles it off again.
        layers[1].bindings = [:]
        XCTAssertEqual(PadLayerReach.stuck(layers), [])
        // Back to the base layer gets out too.
        layers[1].bindings = [.back: b(.key(5)), .start: b(.layersOff)]
        XCTAssertEqual(PadLayerReach.stuck(layers), [])
    }

    func testAWayOutThroughAHeldLayerCounts() {
        // Base copy is toggled on; nothing in it leaves, but holding layer 2 from it reaches Back to the base layer.
        var layers: PadLayerReach.Layers = [
            ("Base", [.back: b(.layerToggle("Base copy"))]),
            ("layer 2", [.rb: b(.layersOff)]),
            ("Base copy", [.back: b(.key(5)), .rpc1: b(.layerHold("layer 2"))]),
        ]
        XCTAssertEqual(PadLayerReach.stuck(layers), [])
        // Without that button in layer 2, there's no way out.
        layers[1].bindings = [.rb: b(.key(3))]
        XCTAssertEqual(PadLayerReach.stuck(layers), [2])
    }

    func testLinksForTheMap() {
        let layers: PadLayerReach.Layers = [
            ("Base", [.back: b(.layerToggle("Base copy")), .lb: b(.layerHold("layer 1"))]),
            ("layer 1", [:]),
            ("layer 2", [.rb: b(.layersOff)]),
            ("Base copy", [.back: b(.key(5)), .rpc1: b(.layerHold("layer 2"))]),
        ]
        let links = Set(PadLayerReach.links(layers))
        // Base → Base copy by toggle, no way back from Base copy itself (its Back is a key).
        XCTAssertTrue(links.contains(.init(from: 0, to: 3, kind: .toggle, back: false)))
        // Base → layer 1 by hold: back on release. Base copy inherits the base layer's LB, so it holds layer 1 too.
        XCTAssertTrue(links.contains(.init(from: 0, to: 1, kind: .hold, back: true)))
        XCTAssertTrue(links.contains(.init(from: 3, to: 1, kind: .hold, back: true)))
        // Base copy → layer 2 by hold; layer 2 → Base by Back to the base layer.
        XCTAssertTrue(links.contains(.init(from: 3, to: 2, kind: .hold, back: true)))
        XCTAssertTrue(links.contains(.init(from: 2, to: 0, kind: .toggle, back: false)))
    }
}
