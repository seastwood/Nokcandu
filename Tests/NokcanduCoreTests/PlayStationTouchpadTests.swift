import XCTest
@testable import NokcanduCore

final class PlayStationTouchpadTests: XCTestCase {
    typealias I = PadProfiles.Input

    /// A DualShock 4 / DualSense report with one finger down at (x, y) in touchpad units, finger 2 up.
    private func report(_ first: UInt8, length: Int, offset: Int, x: Int, y: Int, down: Bool = true) -> [UInt8] {
        var r = [UInt8](repeating: 0, count: length)
        r[0] = first
        let d = offset   // r index of the decoder's d[0]
        r[d + 33] = down ? 0x01 : 0x81
        r[d + 34] = UInt8(x & 0xFF); r[d + 35] = UInt8((x >> 8) & 0x0F) | UInt8((y & 0x0F) << 4); r[d + 36] = UInt8(y >> 4)
        r[d + 37] = 0x80
        return r
    }

    func testDualShock4TouchByUSBAndBluetooth() throws {
        let usb = try XCTUnwrap(PlayStationPad.ps4Report(report(0x01, length: 64, offset: 0, x: 1919, y: 0)))
        let t = try XCTUnwrap(usb.touches)
        XCTAssertTrue(t[0].down); XCTAssertFalse(t[1].down)
        XCTAssertEqual(t[0].x, 1, accuracy: 0.001); XCTAssertEqual(t[0].y, 0, accuracy: 0.001)
        let bt = try XCTUnwrap(PlayStationPad.ps4Report(report(0x11, length: 78, offset: 2, x: 0, y: 941)))
        XCTAssertEqual(bt.touches?[0].x ?? -1, 0, accuracy: 0.001); XCTAssertEqual(bt.touches?[0].y ?? -1, 1, accuracy: 0.001)
    }

    func testDualSenseTouchAndLift() throws {
        let s = try XCTUnwrap(PlayStationPad.ps5Report(report(0x31, length: 78, offset: 1, x: 960, y: 540)))
        XCTAssertEqual(s.touches?[0].x ?? 0, 0.5, accuracy: 0.002); XCTAssertEqual(s.touches?[0].y ?? 0, 0.5, accuracy: 0.002)
        let up = try XCTUnwrap(PlayStationPad.ps5Report(report(0x01, length: 64, offset: 0, x: 960, y: 540, down: false)))
        XCTAssertEqual(up.touches?[0].down, false)
        // The short Bluetooth report has no touchpad.
        XCTAssertNil(PlayStationPad.ps5Report([0x01] + [UInt8](repeating: 0, count: 10))?.touches)
    }

    func testZoneClickTakesTheClick() {
        var pad = PadTouchpadSurface()
        var s = PadSteamTrackpadSettings(mode: .existing); s.zoneLayout = .quadrants
        XCTAssertTrue(PadTouchpadSurface.isUsed(s))
        let bound: (I) -> Bool = { $0 == .padZoneClick(0, 1) }
        _ = pad.touch(down: true, x: 0.9, y: 0.1, at: 1, settings: s, bound: bound)         // top right
        let press = pad.click(true, settings: s, bound: bound)
        XCTAssertTrue(press.suppress)
        XCTAssertEqual(press.inputs.map(\.0), [.padZoneClick(0, 1)])
        let release = pad.click(false, settings: s, bound: bound)
        XCTAssertEqual(release.inputs.first?.1, false)
        // A zone with nothing set leaves the touchpad's own click.
        _ = pad.touch(down: true, x: 0.1, y: 0.9, at: 2, settings: s, bound: bound)
        XCTAssertFalse(pad.click(true, settings: s, bound: bound).suppress)
    }

    func testButtonsHoldTheZoneUnderTheFinger() {
        var pad = PadTouchpadSurface()
        var s = PadSteamTrackpadSettings(mode: .buttons); s.zoneLayout = .leftRight
        let out = pad.touch(down: true, x: 0.2, y: 0.5, at: 1, settings: s) { _ in true }
        XCTAssertTrue(out.inputs.contains { $0.0 == .padZoneTap(0, 0) && $0.1 })
        let moved = pad.touch(down: true, x: 0.8, y: 0.5, at: 1.01, settings: s) { _ in true }
        XCTAssertTrue(moved.inputs.contains { $0.0 == .padZoneTap(0, 0) && !$0.1 })
        XCTAssertTrue(moved.inputs.contains { $0.0 == .padZoneTap(0, 1) && $0.1 })
    }

    func testEdgeIsABandAlongTheSides() {
        var s = PadTouchpadSurface.shaped(PadSteamTrackpadSettings(mode: .mouse)); s.edge = 0.15
        var zones = PadSteamPadZones()
        // Near the top side (y close to the aspect), but nowhere near a round rim.
        let top = PadTouchpadSurface.padPoint(x: 0.5, y: 0.02)
        XCTAssertTrue(zones.update(side: 0, down: true, x: top.x, y: top.y, settings: s).contains(.lpedge))
        let middle = PadTouchpadSurface.padPoint(x: 0.75, y: 0.3)
        XCTAssertFalse(zones.update(side: 0, down: true, x: middle.x, y: middle.y, settings: s).contains(.lpedge))
    }

    func testStickReachesFullOnEveryAxis() {
        let s = PadTouchpadSurface.shaped(PadSteamTrackpadSettings(mode: .stick))
        let up = PadTouchpadSurface.padPoint(x: 0.5, y: 0)
        XCTAssertEqual(PadSteamPadStick.vector(x: up.x, y: up.y, settings: s).y, 1, accuracy: 0.001)
        let right = PadTouchpadSurface.padPoint(x: 1, y: 0.5)
        XCTAssertEqual(PadSteamPadStick.vector(x: right.x, y: right.y, settings: s).x, 1, accuracy: 0.001)
        var drive = PadTouchpadSurface()
        let out = drive.touch(down: true, x: 0.5, y: 0, at: 1, settings: PadSteamTrackpadSettings(mode: .stick)) { _ in false }
        XCTAssertEqual(out.stick?.y ?? 0, 1, accuracy: 0.001)
    }

    func testMouseMovesTheSameAcrossAndUpAndDown() {
        var pad = PadTouchpadSurface()
        var s = PadSteamTrackpadSettings(mode: .mouse); s.sensitivity = 1000; s.smoothing = 0
        _ = pad.touch(down: true, x: 0.5, y: 0.5, at: 1, settings: s) { _ in false }
        let across = pad.touch(down: true, x: 0.6, y: 0.5, at: 1.01, settings: s) { _ in false }
        var pad2 = PadTouchpadSurface()
        _ = pad2.touch(down: true, x: 0.5, y: 0.5, at: 1, settings: s) { _ in false }
        // The same distance on the touchpad: a tenth of its width is about a fifth of its height.
        let down = pad2.touch(down: true, x: 0.5, y: Float(0.5 + 0.1 / PadTouchpadSurface.aspect), at: 1.01, settings: s) { _ in false }
        XCTAssertEqual(abs(across.motion.fx), abs(down.motion.fy), accuracy: max(1, abs(across.motion.fx) * 0.05))
    }

    func testTouchpadTitlesOnPlayStation() {
        XCTAssertEqual(I.lpedge.title(.playstation), "Touchpad edge")
        XCTAssertEqual(I.padZoneClick(0, 1).title(.playstation), I.padZoneClick(0, 1).title(.valve).replacingOccurrences(of: "Left pad", with: "Touchpad"))
    }
}
