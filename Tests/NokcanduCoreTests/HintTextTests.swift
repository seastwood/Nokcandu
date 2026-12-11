import XCTest
@testable import NokcanduCore

final class HintTextTests: XCTestCase {
    func testSegments() {
        XCTAssertEqual(HintText.segments("Reload {sf:arrow.clockwise}"), [.text("Reload "), .symbol("arrow.clockwise")])
        XCTAssertEqual(HintText.segments("{img:0a1b2c3d4e5f6789} Knife 🔪"), [.image("0a1b2c3d4e5f6789"), .text(" Knife 🔪")])
        XCTAssertEqual(HintText.segments("🔫"), [.text("🔫")])
        XCTAssertEqual(HintText.segments(""), [])
    }
    func testNotCodesStayText() {
        XCTAssertEqual(HintText.segments("{nope} {sf:Bad Name} {img:xyz} {sf:"), [.text("{nope} {sf:Bad Name} {img:xyz} {sf:")])
        XCTAssertEqual(HintText.segments("{sf:}"), [.text("{sf:}")])
    }
    func testPlain() {
        XCTAssertEqual(HintText.plain("{sf:scope} Aim"), "Aim")
    }
    func testIconValidityAndID() {
        let png = Data([0x89, 0x50, 0x4E, 0x47, 1, 2, 3])
        let icon = HintIcon(png: png, tinted: true)
        XCTAssertTrue(icon.isValid)
        XCTAssertEqual(icon.id.count, 16)
        XCTAssertFalse(HintIcon(png: Data([1, 2, 3]), tinted: false).isValid)
        XCTAssertFalse(HintIcon(png: png + Data(count: HintIcon.maxBytes), tinted: false).isValid)
    }
    func testUnusedIconsDropAndStoreRejectsMismatchedIDs() {
        let icon = HintIcon(png: Data([0x89, 0x50, 0x4E, 0x47, 9]), tinted: false)
        var p = PadProfiles.Profile(name: "Icons")
        p.hintIcons = [icon.id: icon]
        XCTAssertNil(p.usedHintIcons())
        var b = PadProfiles.Binding(); b.setHint(.press, "Fire " + HintText.image(icon.id))
        p.layers[0][.a] = b
        XCTAssertEqual(p.usedHintIcons()?.keys.sorted(), [icon.id])
        HintIconStore.shared.register(icons: [["ffffffffffffffff": icon]])
        XCTAssertNil(HintIconStore.shared.icon("ffffffffffffffff"))
        HintIconStore.shared.register([p])
        XCTAssertEqual(HintIconStore.shared.icon(icon.id), icon)
        let back = try! JSONDecoder().decode(PadProfiles.Profile.self, from: JSONEncoder().encode(p))
        XCTAssertEqual(back.hintIcons, p.hintIcons)
    }
}
