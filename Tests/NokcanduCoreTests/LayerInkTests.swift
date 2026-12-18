import XCTest
@testable import NokcanduCore

final class LayerInkTests: XCTestCase {
    let palette = ["#3478F6", "#FF8C1A", "#34C759", "#AF52DE", "#FF375F", "#30B0C7", "#FFCC00", "#A2845E"]

    func c(_ hex: String) -> LayerInk.RGB { let v = ControllerOverlaySettings.rgb(hex)!; return (v.r, v.g, v.b) }

    func testBlackBecomesVisibleOnDark() {
        let r = LayerInk.readable(c("#000000"), dark: true)
        XCTAssertGreaterThanOrEqual(LayerInk.contrast(r, LayerInk.darkBackground), LayerInk.minimumContrast - 0.01)
        XCTAssertEqual(r.r, r.g, accuracy: 0.001); XCTAssertEqual(r.g, r.b, accuracy: 0.001)  // still a grey
        XCTAssertLessThan(r.r, 0.7)  // only as light as it needs to be
    }

    func testBlackUnchangedOnLight() {
        let r = LayerInk.readable(c("#000000"), dark: false)
        XCTAssertEqual(r.r, 0); XCTAssertEqual(r.g, 0); XCTAssertEqual(r.b, 0)
    }

    func testWhiteAndYellowBecomeVisibleOnLight() {
        for hex in ["#FFFFFF", "#FFCC00", "#F0F0F0"] {
            let r = LayerInk.readable(c(hex), dark: false)
            XCTAssertGreaterThanOrEqual(LayerInk.contrast(r, LayerInk.lightBackground), LayerInk.minimumContrast - 0.01, hex)
        }
    }

    func testDarkColoursKeepTheirHue() {
        let navy = c("#0A0A40")
        let r = LayerInk.readable(navy, dark: true)
        XCTAssertGreaterThanOrEqual(LayerInk.contrast(r, LayerInk.darkBackground), LayerInk.minimumContrast - 0.01)
        XCTAssertEqual(LayerInk.hsl(r).h, LayerInk.hsl(navy).h, accuracy: 0.01)
        XCTAssertGreaterThan(r.b, r.r)
    }

    func testDefaultPaletteUnchangedOnDark() {
        for hex in palette {
            let o = c(hex), r = LayerInk.readable(o, dark: true)
            XCTAssertEqual(r.r, o.r, accuracy: 0.0001, hex); XCTAssertEqual(r.g, o.g, accuracy: 0.0001, hex); XCTAssertEqual(r.b, o.b, accuracy: 0.0001, hex)
        }
    }

    func testEveryColourReadsInBothAppearances() {
        for v in stride(from: 0.0, through: 1.0, by: 0.125) {
            for hex in ["#000000", "#FFFFFF"] + palette {
                let o = c(hex), mixed: LayerInk.RGB = (o.r * v, o.g * v, o.b * v)
                for dark in [true, false] {
                    let r = LayerInk.readable(mixed, dark: dark)
                    XCTAssertGreaterThanOrEqual(LayerInk.contrast(r, dark ? LayerInk.darkBackground : LayerInk.lightBackground),
                                                LayerInk.minimumContrast - 0.01, "\(hex)×\(v) dark=\(dark)")
                }
            }
        }
    }

    func testInkOnFills() {
        XCTAssertTrue(LayerInk.inkIsBlack(on: c("#FFCC00")))
        XCTAssertFalse(LayerInk.inkIsBlack(on: c("#000000")))
    }

    func testEdgeOnlyWhereTheColourWouldNotShow() {
        // Black keeps being drawn black; on dark it gets a readable edge, on light it needs none.
        let e = LayerInk.edge(c("#000000"), dark: true)
        XCTAssertNotNil(e)
        if let e { XCTAssertGreaterThanOrEqual(LayerInk.contrast(e, LayerInk.darkBackground), LayerInk.minimumContrast - 0.01) }
        XCTAssertNil(LayerInk.edge(c("#000000"), dark: false))
        // White and yellow get one on light.
        for hex in ["#FFFFFF", "#FFCC00"] { XCTAssertNotNil(LayerInk.edge(c(hex), dark: false), hex) }
        // The default palette shows by itself in Dark Mode.
        for hex in palette { XCTAssertNil(LayerInk.edge(c(hex), dark: true), hex) }
    }
}
