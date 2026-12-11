import XCTest
@testable import NokcanduCore

final class OverlayButtonsAndStylesTests: XCTestCase {
    func testOverlayButtonTokensRoundTrip() {
        let outputs: [PadProfiles.Output] = [.overlayMappings, .overlayShowHide, .overlayMappingsHold, .overlayMappingsToggle, .overlayNextStyle, .overlayRecenter]
        XCTAssertEqual(Set(outputs.map(\.token)).count, outputs.count)
        for o in outputs { XCTAssertEqual(PadProfiles.Output(token: o.token), o, o.token) }
        // The original token still reads as the original button.
        XCTAssertEqual(PadProfiles.Output(token: "overlay"), .overlayMappings)
    }

    func testOverlayButtonsSurviveSavingAProfile() throws {
        var b = PadProfiles.Binding.as(.overlayShowHide)
        b.hold = [.overlayMappingsHold]; b.double = [.overlayNextStyle]
        let back = try JSONDecoder().decode(PadProfiles.Binding.self, from: JSONEncoder().encode(b))
        XCTAssertEqual(back, b)
    }

    func testNextStyleGoesRoundDefaultThenSaved() {
        var neon = ControllerOverlaySettings(); neon.bodyColor = "#FF00FF"; neon.bodyGradient = nil
        var slate = ControllerOverlaySettings(); slate.highlightColor = "#FFFFFF"
        let saved = [ControllerOverlaySavedStyle(name: "Neon", style: neon.style), ControllerOverlaySavedStyle(name: "Slate", style: slate.style)]
        let d = ControllerOverlayStyles.defaultStyle
        XCTAssertEqual(ControllerOverlayStyles.next(after: d, in: saved).name, "Neon")
        XCTAssertEqual(ControllerOverlayStyles.next(after: neon.style, in: saved).name, "Slate")
        XCTAssertEqual(ControllerOverlayStyles.next(after: slate.style, in: saved).name, "Default")
        // An unsaved look starts at the first saved style.
        var other = ControllerOverlaySettings(); other.opacity = 0.3
        XCTAssertEqual(ControllerOverlayStyles.next(after: other.style, in: saved).name, "Neon")
        // With nothing saved, Default stays Default.
        XCTAssertEqual(ControllerOverlayStyles.next(after: other.style, in: []).name, "Default")
        XCTAssertEqual(ControllerOverlayStyles.name(of: neon.style, in: saved), "Neon")
        XCTAssertNil(ControllerOverlayStyles.name(of: other.style, in: saved))
    }

    func testApplyingASavedStyleMatchesItAgain() {
        var look = ControllerOverlaySettings(); look.size = 500; look.bodyGradient = .init(colors: ["#112233", "#445566", "#778899"], angle: 30)
        let saved = [ControllerOverlaySavedStyle(name: "Mine", style: look.style)]
        var s = ControllerOverlaySettings()
        s.style = saved[0].style
        XCTAssertEqual(ControllerOverlayStyles.name(of: s.style, in: saved), "Mine")
    }

    func testStylesSaveLoadAndUniqueNames() throws {
        let d = try XCTUnwrap(UserDefaults(suiteName: "OverlayStylesTests"))
        d.removePersistentDomain(forName: "OverlayStylesTests")
        let list = (0..<(ControllerOverlayStyles.limit + 5)).map { ControllerOverlaySavedStyle(name: "S\($0)", style: ControllerOverlaySettings().style) }
        ControllerOverlayStyles.save(list, d)
        XCTAssertEqual(ControllerOverlayStyles.load(d).count, ControllerOverlayStyles.limit)
        XCTAssertEqual(ControllerOverlayStyles.uniqueName("Default", in: []), "Default 2")
        XCTAssertEqual(ControllerOverlayStyles.uniqueName("S1", in: list), "S1 2")
        XCTAssertEqual(ControllerOverlayStyles.uniqueName("  ", in: []), "Style")
        d.removePersistentDomain(forName: "OverlayStylesTests")
    }
}
