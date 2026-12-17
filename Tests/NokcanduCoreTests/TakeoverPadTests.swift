import XCTest
import NokcanduPadEngine
@testable import NokcanduCore

/// Reading controllers taken from macOS: their reports, checked against the virtual controller's own (the same
/// layouts, built by NokcanduPadEngine/virtualpad.c), plus start-up and rumble.
final class TakeoverPadTests: XCTestCase {
    private func state(_ buttons: [Int32], axes: [Int: Int16] = [:]) -> vp_state {
        var s = vp_state()
        for b in buttons { s.buttons |= 1 << UInt32(b) }
        withUnsafeMutableBytes(of: &s.axes) { raw in
            let a = raw.bindMemory(to: Int16.self)
            for (i, v) in axes { a[i] = v }
        }
        s.accel.1 = 9.80665
        return s
    }
    private func report(_ kind: Int32, _ s: vp_state, pro: Bool = false) -> [UInt8] {
        var d = vp_device(); vp_init(&d, kind, 0)
        if pro { d.pro_full = true; d.pro_imu = true }
        var out = [UInt8](repeating: 0, count: 64), st = s
        let n = vp_input_report(&d, &st, &out, 64)
        return Array(out.prefix(n))
    }

    func testIdentities() {
        XCTAssertEqual(TakeoverPad.find(vendor: 0x054C, product: 0x05C4), .ps4)
        XCTAssertEqual(TakeoverPad.find(vendor: 0x054C, product: 0x0CE6), .ps5)
        XCTAssertEqual(TakeoverPad.find(vendor: 0x045E, product: 0x0B13), .xbox)
        XCTAssertNil(TakeoverPad.find(vendor: 0x045E, product: 0x02FD), "older Xbox firmware stays with macOS")
        XCTAssertEqual(TakeoverPad.find(vendor: 0x057E, product: 0x2009), .switchPro)
        XCTAssertNil(TakeoverPad.find(vendor: 0x28DE, product: 0x1102), "Steam Controllers have their own reader")
        XCTAssertEqual(TakeoverPad.matching.count, 9)
    }

    func testXboxBluetoothReport() throws {
        let r = report(Int32(VP_XBOX), state([Int32(PE_A), Int32(PE_Y), Int32(PE_LB), Int32(PE_GUIDE), Int32(PE_RS), Int32(PE_UP), Int32(PE_RIGHT), Int32(PE_MISC)],
                                             axes: [0: 32767, 1: -32768, 5: 32767]))
        let s = try XCTUnwrap(XboxBluetoothPad.decode(r))
        XCTAssertEqual(s.buttons, [.a, .y, .lb, .guide, .rs, .up, .right, .misc])
        XCTAssertEqual(s.axes[0], 32767); XCTAssertEqual(s.axes[1], -32767); XCTAssertEqual(s.axes[2], 0)
        XCTAssertEqual(s.axes[5], 32767); XCTAssertEqual(s.axes[4], 0)
        XCTAssertNil(XboxBluetoothPad.decode([0x02, 0x01]))
    }

    func testSwitchProReportByPrintedLetters() throws {
        let r = report(Int32(VP_SWITCH_PRO), state([Int32(PE_A), Int32(PE_X), Int32(PE_BACK), Int32(PE_GUIDE), Int32(PE_DOWN), Int32(PE_LB)],
                                                   axes: [0: 32767, 1: 16384, 4: 32767]), pro: true)
        let s = try XCTUnwrap(SwitchProPad.decode(r, calibration: .init(centre: [2048, 2048, 2048, 2048], below: [1792, 1792, 1792, 1792], above: [1792, 1792, 1792, 1792])))
        // The virtual Pro is positional (south = its B, west = its Y); read back by the letters, as macOS reads a Pro.
        XCTAssertEqual(s.buttons, [.b, .y, .back, .guide, .down, .lb])
        XCTAssertEqual(Double(s.axes[0]!), 32767, accuracy: 40); XCTAssertEqual(Double(s.axes[1]!), 16384, accuracy: 40, "y down, as the engine's")
        XCTAssertEqual(s.axes[4], 32767, "ZL"); XCTAssertEqual(s.axes[5], 0)
        let a = try XCTUnwrap(s.acceleration)
        XCTAssertEqual(a[2], 1, accuracy: 0.01, "1 g on SDL's y, which is Nokcandu's third axis")
        XCTAssertEqual(a[0], 0, accuracy: 0.01); XCTAssertEqual(a[1], 0, accuracy: 0.01)
    }

    func testSwitchProCalibrationReply() throws {
        func pack(_ a: Int, _ b: Int) -> [UInt8] { [UInt8(a & 0xFF), UInt8((a >> 8) & 0x0F | (b & 0x0F) << 4), UInt8(b >> 4)] }
        var r = [UInt8](repeating: 0, count: 49)
        r[0] = 0x21; r[14] = 0x10; r[15] = 0x3D; r[16] = 0x60; r[19] = 18
        let flash = pack(1500, 1400) + pack(2000, 2100) + pack(1300, 1350) + pack(2050, 1990) + pack(1450, 1500) + pack(1550, 1600)
        r.replaceSubrange(20..<38, with: flash)
        let c = try XCTUnwrap(SwitchProPad.calibration(fromReply: r))
        XCTAssertEqual(c.centre, [2000, 2100, 2050, 1990]); XCTAssertEqual(c.above, [1500, 1400, 1550, 1600]); XCTAssertEqual(c.below, [1300, 1350, 1450, 1500])
        var erased = r; erased.replaceSubrange(20..<38, with: [UInt8](repeating: 0xFF, count: 18))
        XCTAssertNil(SwitchProPad.calibration(fromReply: erased))
        var decoder = TakeoverPadDecoder(.switchPro, bluetooth: true)
        _ = decoder.decode(r); XCTAssertEqual(decoder.proSticks, c)
    }

    func testSwitchProMotionCalibration() throws {
        func le(_ v: Int) -> [UInt8] { [UInt8(UInt16(bitPattern: Int16(v)) & 0xFF), UInt8(UInt16(bitPattern: Int16(v)) >> 8)] }
        func reply(_ address: UInt16, _ data: [UInt8]) -> [UInt8] {
            var r = [UInt8](repeating: 0, count: 64); r[0] = 0x21; r[14] = 0x10
            r[15] = UInt8(address & 0xFF); r[16] = UInt8(address >> 8); r[19] = UInt8(data.count)
            r.replaceSubrange(20..<(20 + data.count), with: data); return r
        }
        let cal = [10, -20, 30, 16394, 16364, 16414, 50, -40, 25, 13421, 13331, 13396].flatMap(le)
        let factory = try XCTUnwrap(SwitchProPad.motionCalibration(fromReply: reply(0x6020, cal)))
        XCTAssertFalse(factory.user); XCTAssertEqual(factory.0.gyroOrigin, [50, -40, 25])
        let user = try XCTUnwrap(SwitchProPad.motionCalibration(fromReply: reply(0x8026, [0xB2, 0xA1] + cal)))
        XCTAssertTrue(user.user)
        XCTAssertNil(SwitchProPad.motionCalibration(fromReply: reply(0x8026, [0xFF, 0xFF] + cal)), "no user calibration")
        XCTAssertNil(SwitchProPad.motionCalibration(fromReply: reply(0x6020, [UInt8](repeating: 0xFF, count: 24))), "erased")
        // A controller lying still reads its gyro origin: with the calibration, no rotation.
        var still = [UInt8](repeating: 0, count: 49); still[0] = 0x30
        let sample = [10, -20, 30 + 4096, 50, -40, 25].flatMap(le)
        still.replaceSubrange(37..<49, with: sample)
        let s = try XCTUnwrap(SwitchProPad.decode(still, motion: factory.0))
        XCTAssertEqual(try XCTUnwrap(s.gyro), [0, 0, 0])
        XCTAssertEqual(Double(try XCTUnwrap(s.acceleration)[2]), 1, accuracy: 0.01)
        var d = TakeoverPadDecoder(.switchPro, bluetooth: false)
        _ = d.decode(reply(0x8026, [0xB2, 0xA1] + cal)); _ = d.decode(reply(0x6020, [UInt8](repeating: 0, count: 0) + [10, -20, 30, 16394, 16364, 16414, 0, 0, 0, 13421, 13331, 13396].flatMap(le)))
        XCTAssertEqual(d.proMotion.gyroOrigin, [50, -40, 25], "the user's calibration wins over the factory one")
    }

    func testSwitchProStartUp() {
        var bt = TakeoverPadDecoder(.switchPro, bluetooth: true), usb = TakeoverPadDecoder(.switchPro, bluetooth: false)
        let b = bt.start(), u = usb.start()
        XCTAssertEqual(b.map { $0[10] }, [0x03, 0x40, 0x48, 0x10, 0x10, 0x10]); XCTAssertEqual(b[0][11], 0x30)
        XCTAssertEqual(b[4].prefix(16).suffix(5), [0x20, 0x60, 0, 0, 24]); XCTAssertEqual(b[5].prefix(16).suffix(5), [0x26, 0x80, 0, 0, 26])
        XCTAssertTrue(b.allSatisfy { $0.count == 49 && $0[0] == 0x01 })
        XCTAssertEqual(Array(u.prefix(5)), [[0x80, 0x01], [0x80, 0x02], [0x80, 0x03], [0x80, 0x02], [0x80, 0x04]])
        XCTAssertTrue(u.dropFirst(5).allSatisfy { $0.count == 64 })
        XCTAssertEqual(Set(b.map { $0[1] }).count, 6, "each command its own counter")
    }

    func testSwitchProMotionTurnedBackOnWhenSomethingElseTurnsItOff() {
        var d = TakeoverPadDecoder(.switchPro, bluetooth: true)
        var moving = [UInt8](repeating: 0, count: 64); moving[0] = 0x30; moving[17] = 0x10
        var still = [UInt8](repeating: 0, count: 64); still[0] = 0x30
        XCTAssertTrue(d.repairs(after: moving, at: 0).isEmpty)
        XCTAssertTrue(d.repairs(after: still, at: 0.3).isEmpty, "a moment of zeros isn't enough")
        let fix = d.repairs(after: still, at: 0.6)
        XCTAssertEqual(fix.map { [$0[10], $0[11]] }, [[0x40, 0x01]])
        XCTAssertTrue(d.repairs(after: still, at: 1.0).isEmpty, "at most once a second")
        XCTAssertEqual(d.repairs(after: still, at: 1.7).count, 1)
        XCTAssertTrue(d.repairs(after: moving, at: 1.8).isEmpty)
        var simple = [UInt8](repeating: 0, count: 12); simple[0] = 0x3F
        XCTAssertEqual(d.repairs(after: simple, at: 3).map { $0[10] }, [0x03, 0x40], "simple reports: full reports and motion again")
        var ps4 = TakeoverPadDecoder(.ps4, bluetooth: true)
        XCTAssertTrue(ps4.repairs(after: still, at: 10).isEmpty)
    }

    func testRumbleReports() {
        var ps4u = TakeoverPadDecoder(.ps4, bluetooth: false), ps4b = TakeoverPadDecoder(.ps4, bluetooth: true)
        XCTAssertEqual(ps4u.rumble(low: 1, high: 0.5).prefix(6), [0x05, 0x01, 0, 0, 128, 255])
        let b = ps4b.rumble(low: 1, high: 0)
        XCTAssertEqual(b.count, 78); XCTAssertEqual(b[0], 0x11); XCTAssertEqual(b[7], 255)
        let crc = PlayStationPad.crc32([0xA2] + b[0..<74])
        XCTAssertEqual(UInt32(b[74]) | UInt32(b[75]) << 8 | UInt32(b[76]) << 16 | UInt32(b[77]) << 24, crc)
        XCTAssertEqual(PlayStationPad.crc32(Array("123456789".utf8)), 0xCBF4_3926, "standard CRC-32")
        var ps5 = TakeoverPadDecoder(.ps5, bluetooth: true)
        let p = ps5.rumble(low: 0.5, high: 1); XCTAssertEqual(p[0], 0x31); XCTAssertEqual(p[4], 255); XCTAssertEqual(p[5], 128)
        var xbox = TakeoverPadDecoder(.xbox, bluetooth: true)
        XCTAssertEqual(xbox.rumble(low: 1, high: 0.5), [0x03, 0x0F, 0, 0, 100, 50, 0xFF, 0, 0xEB])
        var pro = TakeoverPadDecoder(.switchPro, bluetooth: true)
        XCTAssertEqual(pro.rumble(low: 1, high: 1).suffix(8), [0x74, 0xBE, 0xBD, 0x6F, 0x74, 0xBE, 0xBD, 0x6F])
        XCTAssertEqual(pro.rumble(low: 0, high: 0).suffix(4), [0x00, 0x01, 0x40, 0x40])
    }

    /// DualShock 4 light bar only (GitHub issue 21): the light flag alone, so rumble is left as it is.
    func testDualShock4LightbarReports() {
        let u = PlayStationPad.ds4Lightbar(red: 255, green: 16, blue: 1, bluetooth: false)
        XCTAssertEqual(u.count, 32)
        XCTAssertEqual(Array(u.prefix(9)), [0x05, 0x02, 0, 0, 0, 0, 255, 16, 1])
        let b = PlayStationPad.ds4Lightbar(red: 1, green: 2, blue: 3, bluetooth: true)
        XCTAssertEqual(b.count, 78)
        XCTAssertEqual(Array(b.prefix(11)), [0x11, 0xC4, 0, 0x02, 0, 0, 0, 0, 1, 2, 3])
        let crc = PlayStationPad.crc32([0xA2] + b[0..<74])
        XCTAssertEqual(UInt32(b[74]) | UInt32(b[75]) << 8 | UInt32(b[76]) << 16 | UInt32(b[77]) << 24, crc)
    }
}

final class SteamInputSupportTests: XCTestCase {
    func testSettingsAndDefaults() {
        let set = "\"InstallConfigStore\"\n{\n\t\"SteamController_SwitchSupport\"\t\t\"1\"\n\t\"SteamController_PSSupport\"\t\t\"0\"\n\t\"SteamController_XBoxSupport\"\t\t\"1\"\n}"
        XCTAssertEqual(SteamInputSupport.readsItself(configVDF: set), [.switchPro, .xbox])
        XCTAssertEqual(SteamInputSupport.readsItself(configVDF: "{}"), [.ps4, .ps5, .switchPro], "Steam's defaults")
        XCTAssertEqual(SteamInputSupport.readsItself(configVDF: "\"SteamController_PSSupport\" \"2\"\n\"SteamController_SwitchSupport\" \"0\""), [.ps4, .ps5])
    }

    func testSwitchProHomeLightIsSubcommand38AndOnlyForPro() {
        var d = TakeoverPadDecoder(.switchPro, bluetooth: true)
        let on = d.homeLight(1)!
        XCTAssertEqual(on.count, 49)
        XCTAssertEqual(on[0], 0x01)
        XCTAssertEqual(Array(on[10...14]), [0x38, 0x01, 0xF0, 0xF0, 0x00])
        let off = d.homeLight(0)!
        XCTAssertEqual(Array(off[10...14]), [0x38, 0x01, 0x00, 0x00, 0x00])
        XCTAssertNotEqual(on[1], off[1], "the packet counter moves on")
        XCTAssertEqual(d.homeLight(.nan)![12], 0x00, "a bad value turns it off, not on")
        XCTAssertEqual(d.homeLight(0.01)![12] >> 4, 1, "any brightness above 0 lights it")
        for kind in [TakeoverPad.ps4, .ps5, .xbox] {
            var other = TakeoverPadDecoder(kind, bluetooth: true)
            XCTAssertNil(other.homeLight(1))
        }
    }

    func testLayerLightColourFallsBackToTabOnlyWhenAsked() {
        let palette = ["#A", "#B", "#C"]
        XCTAssertEqual(LayerLightColour.colour(layer: 1, colours: ["#base", nil], palette: palette, tabColours: false), "#base")
        XCTAssertEqual(LayerLightColour.colour(layer: 1, colours: ["#base", nil], palette: palette, tabColours: true), "#B")
        XCTAssertEqual(LayerLightColour.colour(layer: 1, colours: [nil, "#own"], palette: palette, tabColours: true), "#own")
        XCTAssertEqual(LayerLightColour.colour(layer: 4, colours: [nil, nil, nil, nil, nil], palette: palette, tabColours: true), "#B")
        XCTAssertNil(LayerLightColour.colour(layer: 0, colours: [nil], palette: palette, tabColours: true), "one layer: nothing to show")
        XCTAssertEqual(LayerLightColour.colour(layer: 7, colours: ["#base", nil], palette: palette, tabColours: false), "#base")
    }

    func testSwitchProPlayerLightsAndSimpleReports() {
        var d = TakeoverPadDecoder(.switchPro, bluetooth: false)
        XCTAssertEqual(d.playerLights(1)!.count, 64)
        XCTAssertEqual(Array(d.playerLights(1)![10...11]), [0x30, 0x01])
        XCTAssertEqual(d.playerLights(4)![11], 0x0F)
        XCTAssertEqual(d.playerLights(5)![11], 0x09)
        XCTAssertEqual(d.playerLights(0)![11], 0x01, "no player: player 1, never the sweep")
        XCTAssertEqual(d.playerLights(99)![11], 0x06)
        XCTAssertEqual(Array(d.simpleReports()![10...11]), [0x03, 0x3F])
        var ps = TakeoverPadDecoder(.ps5, bluetooth: true)
        XCTAssertNil(ps.playerLights(1)); XCTAssertNil(ps.simpleReports())
    }

    func testUSBSwitchProStartAsksAddressAndSkipsHandshakeWhenAskedAndReadsAddress() {
        var d = TakeoverPadDecoder(.switchPro, bluetooth: false)
        let full = d.start(), again = d.start(handshake: false)
        XCTAssertEqual(Array(full.prefix(5)), [[0x80, 0x01], [0x80, 0x02], [0x80, 0x03], [0x80, 0x02], [0x80, 0x04]])
        XCTAssertEqual(Array(again.prefix(2)), [[0x80, 0x01], [0x80, 0x04]])
        XCTAssertEqual(full.count - again.count, 3)
        var reply = [UInt8](repeating: 0, count: 64)
        reply[0] = 0x81; reply[1] = 0x01; reply[3] = 0x03
        reply[4...9] = [0x56, 0x34, 0x12, 0xE9, 0xB6, 0x98]
        XCTAssertNil(d.decode(reply))
        XCTAssertEqual(d.address, "98b6e9123456")
        XCTAssertEqual(TakeoverPadDecoder.normalizedAddress("98-B6-E9-12-34-56"), "98b6e9123456")
        XCTAssertNil(TakeoverPadDecoder.normalizedAddress("Pro Controller"))
        var bt = TakeoverPadDecoder(.switchPro, bluetooth: true)
        XCTAssertFalse(bt.start().contains { $0.first == 0x80 }, "no USB link commands by Bluetooth")
    }

    func testHandBackPutsOnlyTheSwitchProBack() {
        var pro = TakeoverPadDecoder(.switchPro, bluetooth: false)
        XCTAssertEqual(pro.handBack().map { Array($0[10...11]) }, [[0x03, 0x3F]])
        for kind in [TakeoverPad.ps4, .ps5, .xbox] {
            var d = TakeoverPadDecoder(kind, bluetooth: true)
            XCTAssertTrue(d.handBack().isEmpty)
        }
    }

    func testUSBSwitchProIsKeptOnUSBEveryTwoSecondsAndOnRepair() {
        var usb = TakeoverPadDecoder(.switchPro, bluetooth: false)
        XCTAssertEqual(usb.keepUSB(at: 10), [0x80, 0x04])
        XCTAssertNil(usb.keepUSB(at: 11))
        XCTAssertEqual(usb.keepUSB(at: 12), [0x80, 0x04])
        var bt = TakeoverPadDecoder(.switchPro, bluetooth: true)
        XCTAssertNil(bt.keepUSB(at: 10))
        var simple = [UInt8](repeating: 0, count: 64); simple[0] = 0x3F
        XCTAssertEqual(usb.repairs(after: simple, at: 20).first, [0x80, 0x04])
        XCTAssertNotEqual(bt.repairs(after: simple, at: 20).first?.first, 0x80)
    }

    func testSwitchProMotionWaitsForItsCalibration() {
        let d = TakeoverPadDecoder(.switchPro, bluetooth: true)
        XCTAssertFalse(d.motionReady(now: 10.5, since: 10))
        XCTAssertTrue(d.motionReady(now: 11.6, since: 10), "never sent: passed on after 1.5 s anyway")
        XCTAssertTrue(TakeoverPadDecoder(.ps5, bluetooth: true).motionReady(now: 10, since: 10))
    }
}
