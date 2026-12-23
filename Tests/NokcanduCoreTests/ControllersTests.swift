import XCTest
@testable import NokcanduCore

final class ControllersTests: XCTestCase {
    func testSteamControllerReceiverIsToldApartFromControllers() {
        let pro = Controllers.Connected(name: "Pro Controller", vendorID: 0x057E, productID: 0x2009, location: 1, bluetooth: true, isGamepad: true)
        let steamController = Controllers.Connected(name: "Steam Controller", vendorID: 0x28DE, productID: 0x1142, location: 2, bluetooth: false, isGamepad: false)
        XCTAssertEqual(steamController.displayName, "Steam Controller receiver")
        XCTAssertFalse(steamController.hasMotion, "Receiver inventory is not controller motion capability")
        XCTAssertTrue(steamController.isSteamControllerReceiver)
        var wired = steamController; wired.productID = 0x1102
        XCTAssertFalse(wired.isSteamControllerReceiver)
        XCTAssertEqual(wired.displayName, "Steam Controller (2015 · USB)")
        var other = steamController; other.vendorID = 0x1234
        XCTAssertFalse(other.isSteamControllerReceiver)
        var bluetooth = steamController; bluetooth.bluetooth = true
        XCTAssertFalse(bluetooth.isSteamControllerReceiver)
        XCTAssertEqual(pro.ids, "057E:2009")
    }
}

final class KeyRemapTests: XCTestCase {
    func testMappingsBecomeMacKeyboardRemapsAndBack() {
        let m = [KeyRemap.Mapping(from: 63, to: 59), KeyRemap.Mapping(from: 59, to: 63), KeyRemap.Mapping(from: 61, to: 62), KeyRemap.Mapping(from: 0, to: nil)]
        let text = KeyRemap.text(m)
        XCTAssertEqual(text, "0xff00000003 0x7000000e0\n0x7000000e0 0xff00000003\n0x7000000e6 0x7000000e4\n0x700000004 0x700000000\n")
        XCTAssertEqual(KeyRemap.parse(text), m)
        XCTAssertEqual(Set(KeyRemap.keys.map(\.code)).count, KeyRemap.keys.count, "no key listed twice")
        XCTAssertTrue(KeyRemap.keys.allSatisfy { KeyRemap.hidUsages[$0.code] != nil }, "every listed key can be remapped")
        XCTAssertEqual(KeyRemap.hidUsages[16], 0x7_0000_001C, "Y")
        XCTAssertEqual(KeyRemap.hidUsages[29], 0x7_0000_0027, "0")
    }

    func testKarabinerSimpleModificationsAreCopied() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("nok-kb-\(UUID().uuidString).json")
        defer { try? FileManager.default.removeItem(at: root) }
        try #"""
        {"profiles":[{"name":"Default profile","simple_modifications":[{"from":{"key_code":"right_option"},"to":[{"key_code":"right_control"}]}]},
         {"name":"Voidlink","selected":true,"simple_modifications":[{"from":{"apple_vendor_top_case_key_code":"keyboard_fn"},"to":[{"key_code":"left_control"}]},
          {"from":{"key_code":"left_control"},"to":[{"apple_vendor_top_case_key_code":"keyboard_fn"}]},{"from":{"key_code":"caps_lock"},"to":[{"key_code":"vk_none"}]},
          {"from":{"consumer_key_code":"mute"},"to":[{"key_code":"f1"}]}],
          "complex_modifications":{"rules":[{"description":"x"}]}}]}
        """#.write(to: root, atomically: true, encoding: .utf8)
        let p = KeyRemap.karabinerProfiles(root)
        XCTAssertEqual(p.map(\.name), ["Default profile", "Voidlink"])
        XCTAssertEqual(p[0].mappings, [KeyRemap.Mapping(from: 61, to: 62)])
        XCTAssertEqual(p[1].mappings, [KeyRemap.Mapping(from: 63, to: 59), KeyRemap.Mapping(from: 59, to: 63), KeyRemap.Mapping(from: 57, to: nil)])
        XCTAssertEqual(p[1].skipped, 2)
        XCTAssertTrue(p[1].selected)
    }
}

final class ControllerKindTests: XCTestCase {
    func testWheelsPedalsAndFlightGearAreRecognized() {
        XCTAssertEqual(Controllers.kind(vendorID: 0x046D, productID: 0xC24F, usagePage: 1, usage: 4), .wheel, "Logitech G29")
        XCTAssertEqual(Controllers.kind(vendorID: 0x044F, productID: 0xB66E, usagePage: 1, usage: 4), .wheel, "Thrustmaster T300")
        XCTAssertEqual(Controllers.kind(vendorID: 0x044F, productID: 0xB679, usagePage: 1, usage: 4), .flight, "Thrustmaster rudder pedals")
        XCTAssertEqual(Controllers.kind(vendorID: 0x0EB7, productID: 0x0001, usagePage: 1, usage: 4), .wheel, "Fanatec")
        XCTAssertEqual(Controllers.kind(vendorID: 0x231D, productID: 0x0200, usagePage: 1, usage: 4), .flight, "VKB")
        XCTAssertEqual(Controllers.kind(vendorID: 0x1234, productID: 0x1, usagePage: 2, usage: 0x02), .wheel, "simulation: automobile")
        XCTAssertEqual(Controllers.kind(vendorID: 0x045E, productID: 0x0B13, usagePage: 1, usage: 5), .gamepad, "Xbox")
    }
}

final class KeyLayoutTests: XCTestCase {
    func testLayoutsAndTheDefaultForStreams() throws {
        let root = FileManager.default.temporaryDirectory.appendingPathComponent("nok-layout-\(UUID().uuidString)")
        defer { try? FileManager.default.removeItem(at: root) }
        let lf = root.appendingPathComponent("key-layouts.json"), df = root.appendingPathComponent("key-layout-default")
        let voidlink = KeyRemap.Layout(name: "Voidlink", mappings: [KeyRemap.Mapping(from: 63, to: 59)])
        var racing = KeyRemap.Layout(name: "Racing", mappings: [KeyRemap.Mapping(from: 61, to: 62)])
        try KeyRemap.store(voidlink, file: lf)
        try KeyRemap.store(racing, file: lf)
        XCTAssertEqual(KeyRemap.layouts(file: lf).map(\.name), ["Racing", "Voidlink"])
        XCTAssertNil(KeyRemap.defaultLayout(file: df, layoutsFile: lf))

        try KeyRemap.setDefault(voidlink, file: df)
        XCTAssertEqual(KeyRemap.defaultLayout(file: df, layoutsFile: lf), voidlink)

        racing.mappings.append(KeyRemap.Mapping(from: 58, to: 59))
        try KeyRemap.store(racing, file: lf)
        XCTAssertEqual(KeyRemap.layouts(file: lf).count, 2, "editing replaces the layout")
        XCTAssertEqual(KeyRemap.layouts(file: lf).first { $0.id == racing.id }?.mappings, racing.mappings)

        try KeyRemap.delete(racing, file: lf, defaultFile: df)
        XCTAssertEqual(KeyRemap.defaultLayoutID(file: df), voidlink.id, "deleting another layout keeps the default")
        try KeyRemap.delete(voidlink, file: lf, defaultFile: df)
        XCTAssertNil(KeyRemap.defaultLayoutID(file: df), "deleting the default leaves none")
        XCTAssertTrue(KeyRemap.layouts(file: lf).isEmpty)
    }
}
