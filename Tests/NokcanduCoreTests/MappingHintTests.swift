import XCTest
@testable import NokcanduCore

/// Hints of your own for what a button does, and what the picture and overlay write (GitHub issue 15).
final class MappingHintTests: XCTestCase {
    typealias B = PadProfiles.Binding

    func testSettingAndClearingHints() {
        var b = B.as(.key(15))
        b.setHint(.press, "  Reload  ")
        XCTAssertEqual(b.hint(.press), "Reload")
        b.setHint(.hold, String(repeating: "x", count: 100))
        XCTAssertEqual(b.hint(.hold)?.count, B.maxHintLength)
        b.setHint(.hold, "   ")
        XCTAssertNil(b.hint(.hold))
        b.setHint(.press, nil)
        XCTAssertNil(b.hints)
    }

    func testLabelModes() {
        var b = B(tap: [.key(15)], hold: [.key(14)])
        b.setHint(.tap, "Reload"); b.setHint(.hold, "Inspect")
        XCTAssertEqual(PadLabel.text(b, mode: .mapped)?.main, "R")
        XCTAssertEqual(PadLabel.text(b, mode: .hints)?.main, "Reload")
        XCTAssertEqual(PadLabel.text(b, mode: .hints)?.second, "⏱Inspect")
        let both = PadLabel.text(b, mode: .both)
        XCTAssertEqual(both?.main, "Reload"); XCTAssertEqual(both?.second, "R")
        // No hint: the keys, whatever the mode.
        XCTAssertEqual(PadLabel.text(B.as(.key(15)), mode: .hints)?.main, "R")
    }

    func testAButtonLeftAsItselfKeepsItsHint() throws {
        var layer = PadProfiles.Layer(id: "base", name: "Base")
        var b = B(); b.setHint(.press, "Jump")
        layer[.a] = b
        XCTAssertEqual(layer[.a]?.hint(.press), "Jump")
        layer[.b] = B()
        XCTAssertNil(layer[.b])
        // It changes nothing the controller does: no binding is compiled for it.
        var p = PadProfiles.Profile(name: "H"); p.layers[0][.a] = b
        XCTAssertFalse(PadProfiles.compile(p, all: [p]).contains("bind 0 a "))
        let back = try JSONDecoder().decode(PadProfiles.Profile.self, from: JSONEncoder().encode(p))
        XCTAssertEqual(back.layers[0][.a]?.hint(.press), "Jump")
    }
}
