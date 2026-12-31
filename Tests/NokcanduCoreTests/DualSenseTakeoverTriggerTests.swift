import XCTest
import Metal
@testable import NokcanduCore
@testable import NokcanduStreams

final class DualSenseTakeoverTriggerTests: XCTestCase {
    typealias T = AdaptiveTriggerEffect

    private func roundTrip(_ e: T) -> T? {
        let raw = e.rawEffect
        XCTAssertEqual(raw.count, 11)
        return T.decode(type: raw[0], payload: Array(raw[1...]))
    }

    func testOffIsType5() {
        XCTAssertEqual(T.off.rawEffect, [0x05] + Array(repeating: 0, count: 10))
        XCTAssertEqual(roundTrip(.off), .off)
    }

    func testZonedEffectsRoundTrip() {
        let zones: [Float] = [0, 0.25, 0.5, 0.75, 1, 0, 0.125, 0, 1, 0.5]
        XCTAssertEqual(roundTrip(.feedback(zones)), .feedback(zones))
        XCTAssertEqual(roundTrip(.vibration(zones, frequency: 40.0 / 255)), .vibration(zones, frequency: 40.0 / 255))
        XCTAssertEqual(roundTrip(.weapon(start: 2.0 / 9, end: 6.0 / 9, strength: 1)), .weapon(start: 2.0 / 9, end: 6.0 / 9, strength: 1))
    }

    func testSingleStartFormsBecomeZoned() {
        let raw = T.feedbackFrom(start: 0.5, strength: 1).rawEffect
        XCTAssertEqual(raw[0], 0x21)
        guard case .feedback(let z)? = T.decode(type: raw[0], payload: Array(raw[1...])) else { return XCTFail() }
        XCTAssertEqual(z.prefix(4), [0, 0, 0, 0])
        XCTAssertEqual(z.suffix(5), [1, 1, 1, 1, 1])
        XCTAssertEqual(T.vibrationFrom(start: 0, amplitude: 0.5, frequency: 0.1).rawEffect[0], 0x26)
    }

    func testOutOfRangeAndEmptyAreSafe() {
        XCTAssertEqual(T.feedback([0, 0, 0]).rawEffect, T.off.rawEffect)
        XCTAssertEqual(T.weapon(start: 0.5, end: 0.6, strength: 0).rawEffect, T.off.rawEffect)
        let w = T.weapon(start: -3, end: .nan, strength: 9).rawEffect
        XCTAssertEqual(w[0], 0x25)
        let bits = Int(w[1]) | Int(w[2]) << 8
        XCTAssertEqual(bits, (1 << 2) | (1 << 3))
        XCTAssertEqual(w[3], 7)
        XCTAssertEqual(T.feedback([.infinity] + Array(repeating: 2, count: 12)).rawEffect.count, 11)
    }

    func testUSBReportPlacesEffects() {
        var d = TakeoverPadDecoder(.ps5, bluetooth: false)
        let left = T.feedback(Array(repeating: 1, count: 10)).rawEffect
        let right = T.off.rawEffect
        let r = d.triggers(left: left, right: right)!
        XCTAssertEqual(r.count, 48)
        XCTAssertEqual(r[0], 0x02)
        XCTAssertEqual(r[1], 0x0C)
        XCTAssertEqual(r[2], 0, "rumble enable bits untouched")
        XCTAssertEqual(Array(r[11..<22]), right)
        XCTAssertEqual(Array(r[22..<33]), left)
    }

    func testBluetoothReportIsSignedAndOneSided() {
        var d = TakeoverPadDecoder(.ps5, bluetooth: true)
        let right = T.weapon(start: 0.3, end: 0.6, strength: 0.5).rawEffect
        let r = d.triggers(left: nil, right: right)!
        XCTAssertEqual(r.count, 78)
        XCTAssertEqual(r[0], 0x31)
        XCTAssertEqual(r[2], 0x04)
        XCTAssertEqual(Array(r[12..<23]), right)
        XCTAssertEqual(Array(r[23..<34]), Array(repeating: 0, count: 11))
        XCTAssertEqual(PlayStationPad.signed(Array(r)), r)
    }

    func testOtherControllersAndNothingGiven() {
        var ds4 = TakeoverPadDecoder(.ps4, bluetooth: false)
        XCTAssertNil(ds4.triggers(left: T.off.rawEffect, right: nil))
        var ds = TakeoverPadDecoder(.ps5, bluetooth: false)
        XCTAssertNil(ds.triggers(left: nil, right: nil))
    }
}

final class FrameGenerationRateTests: XCTestCase {
    func testOnlyWhenDoubledFramesFitTheDisplay() {
        XCTAssertTrue(StreamFrameGenerator.helps(interval: 1.0 / 60, displayHz: 120))
        XCTAssertTrue(StreamFrameGenerator.helps(interval: 1.0 / 30, displayHz: 60))
        XCTAssertFalse(StreamFrameGenerator.helps(interval: 1.0 / 120, displayHz: 120))
        XCTAssertFalse(StreamFrameGenerator.helps(interval: 1.0 / 60, displayHz: 60))
        XCTAssertTrue(StreamFrameGenerator.helps(interval: 1.0 / 60, displayHz: nil))
    }

    func testUpscalingIntermediateMatchesScreenPrecision() {
        XCTAssertEqual(StreamMetalRenderer.scalingFormat(for: .bgra8Unorm), .bgra8Unorm)
        XCTAssertEqual(StreamMetalRenderer.scalingFormat(for: .bgr10a2Unorm), .rgba16Float)
    }
}
