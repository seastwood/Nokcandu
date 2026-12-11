import XCTest
import NokcanduPadEngine
@testable import NokcanduCore

/// A stick's directions each on their own: activation, slices, four ways, scrolling directions, and each direction's
/// mouse and scroll speed (GitHub issue 14).
final class StickDirectionTests: XCTestCase {
    private let LX = Int32(PE_AXIS_LX), LY = Int32(PE_AXIS_LY)
    private let binds = "bind 0 lsup press=key:13\nbind 0 lsdown press=key:1\nbind 0 lsleft press=key:0\nbind 0 lsright press=key:2\nstick 1 mode=pad to=1"
    private func push(_ r: PadRecorder, x: Double, y: Double, _ t: Double) {
        pe_axis(r.engine, LX, Int32(x * 32767), t); pe_axis(r.engine, LY, Int32(-y * 32767), t)   // y up
    }
    private func stickLine(_ s: PadProfiles.Stick) -> String {
        var p = PadProfiles.Profile(name: "T"); p.leftStick = s
        return PadProfiles.compile(p, all: [p]).split(separator: "\n").first { $0.hasPrefix("stick 0 ") }.map(String.init) ?? ""
    }
    /// The engine's timer from a to b (it counts at most a tenth of a second at a time).
    private func run(_ r: PadRecorder, _ a: Double, _ b: Double) { var t = a; while t < b - 1e-9 { t += 0.01; r.tick(t) } }
    private func held(_ r: PadRecorder) -> Set<String> {
        Set(["lsup", "lsdown", "lsleft", "lsright"].filter { pe_input_held(r.engine, pe_input_named($0)) })
    }

    func testDefaultsWorkAsBefore() {
        let r = PadRecorder("stick 0 mode=dirs to=0 dz=0.12 outer=0.95\n" + binds)
        push(r, x: 0, y: 0.3, 1); XCTAssertEqual(held(r), [])              // under 40%
        push(r, x: 0, y: 0.6, 1); XCTAssertEqual(held(r), ["lsup"])
        push(r, x: 0.6, y: 0.6, 1); XCTAssertEqual(held(r), ["lsup", "lsright"])   // a diagonal presses both
    }

    func testFourWaysPressesOnlyTheNearest() {
        let r = PadRecorder("stick 0 mode=dirs to=0 dz=0.12 outer=0.95 ways=4\n" + binds)
        push(r, x: 0.6, y: 0.7, 1); XCTAssertEqual(held(r), ["lsup"])
        push(r, x: 0.7, y: 0.6, 1); XCTAssertEqual(held(r), ["lsright"])
    }

    func testEachDirectionsOwnActivationAndSlice() {
        // Up counts from 80%; right covers only 40° (so a 45° diagonal isn't right).
        let r = PadRecorder("stick 0 mode=dirs to=0 dz=0.12 outer=0.95 d0=0.8,0,0,0,0 d3=0,40,0,0,0\n" + binds)
        push(r, x: 0, y: 0.6, 1); XCTAssertEqual(held(r), [])
        push(r, x: 0, y: 0.9, 1); XCTAssertEqual(held(r), ["lsup"])
        push(r, x: 0.6, y: 0.0, 1); XCTAssertEqual(held(r), ["lsright"])
        push(r, x: 0.5, y: 0.5, 1); XCTAssertEqual(held(r), [])
    }

    func testScrollingDirectionsScrollAndPressNothing() {
        // Up and down scroll; left and right keep their keys (the example in the request).
        let r = PadRecorder("stick 0 mode=dirs to=0 dz=0.1 outer=0.95 sens=20 power=1 d0=0,0,1,0,0 d1=0,0,1,40,0 d2=0,0,1,0,0\n" + binds)
        push(r, x: 0, y: 1, 1); run(r, 1, 2)
        XCTAssertEqual(held(r), [])
        let up = r.take().compactMap { $0.hasPrefix("wheel ") ? Int($0.dropFirst(6)) : nil }.reduce(0, +)
        XCTAssertEqual(up, 20, accuracy: 1)                                  // 20 lines a second at full push
        push(r, x: 0, y: -1, 2); run(r, 2, 3)
        let down = r.take().compactMap { $0.hasPrefix("wheel ") ? Int($0.dropFirst(6)) : nil }.reduce(0, +)
        XCTAssertEqual(down, -40, accuracy: 1)                               // down's own speed
        push(r, x: -1, y: 0, 3); run(r, 3, 4)
        XCTAssertTrue(r.take().contains { $0.hasPrefix("hwheel -") })        // left scrolls sideways
        push(r, x: 1, y: 0, 4)
        XCTAssertEqual(held(r), ["lsright"])                                 // right still presses its key
    }

    func testScrollingIsProportional() {
        let r = PadRecorder("stick 0 mode=dirs to=0 dz=0.1 outer=0.95 sens=40 power=1 d0=0,0,1,0,0\n" + binds)
        push(r, x: 0, y: 0.5, 1); run(r, 1, 2)
        let half = r.take().compactMap { $0.hasPrefix("wheel ") ? Int($0.dropFirst(6)) : nil }.reduce(0, +)
        XCTAssertGreaterThan(half, 10); XCTAssertLessThan(half, 30)
    }

    func testMouseDirectionsHaveTheirOwnSpeed() {
        // Up at a quarter of the speed of right.
        let r = PadRecorder("stick 0 mode=mouse to=0 dz=0.1 outer=0.95 sens=1000 power=1 d0=0,0,0,250,0\nstick 1 mode=pad to=1")
        push(r, x: 1, y: 0, 1); run(r, 1, 2)
        let right = r.mouse.x
        r.mouse = (0, 0)
        push(r, x: 0, y: 1, 2); run(r, 2, 3)
        XCTAssertEqual(Double(-r.mouse.y), Double(right) / 4, accuracy: Double(right) * 0.05)
    }

    func testProfilesWriteDirectionsAndKeepOldOnes() throws {
        var s = PadProfiles.Stick(mode: .directions)
        XCTAssertFalse(stickLine(s).contains(" d0="))
        // The earlier up-and-down scrolling reads as scrolling up and down, and writing one direction keeps it.
        s.directionsScroll = true
        XCTAssertEqual(s.direction(0).scrolls, true)
        var right = s.direction(3); right.activation = 0.7
        s.setDirection(3, right)
        XCTAssertNil(s.directionsScroll)
        XCTAssertEqual(s.direction(0).scrolls, true); XCTAssertEqual(s.direction(2).width, 90)
        let line = stickLine(s)
        XCTAssertTrue(line.contains(" d3=0.7,90,0,0,0"), line)
        XCTAssertTrue(line.contains(" d0=0,90,1,0,0"), line)
        let back = try JSONDecoder().decode(PadProfiles.Stick.self, from: JSONEncoder().encode(s))
        XCTAssertEqual(back, s)
        // Nothing set: nothing written, as before.
        XCTAssertNil(try JSONDecoder().decode(PadProfiles.Stick.self, from: JSONEncoder().encode(PadProfiles.Stick())).directionSettings)
    }
}
