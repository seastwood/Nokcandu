// SPDX-License-Identifier: GPL-3.0-only
import XCTest
import NokcanduPadEngine

/// Hammers the controller engine with random presses, layer switches, profile swaps (as editing a profile live does)
/// and releases (as an app switch or a controller taken from macOS does), and checks what a game would feel:
/// nothing is pressed twice without a release, nothing is released that wasn't pressed, and once the controller is
/// let go and time passes, nothing is left held. Seeded, so a failure repeats exactly.
final class PadStuckOutputStressTests: XCTestCase {
    /// Profiles with every kind of binding that can hold something down (toggles aside: those stay on by design).
    static let profiles = [
        """
        bind 0 lb press=layer:hold:1
        bind 0 back press=layer:toggle:2
        bind 0 a press=key:12
        bind 0 b tap=key:8 hold=key:59 holdtime=0.2
        bind 0 y tap=key:1 double=key:2 doubletime=0.2
        bind 0 rb press=mouse:left turbo=100
        bind 0 start press=key:56,key:15
        bind 0 x sim=y simout=key:48
        bind 1 a press=key:13
        bind 1 b press=mouse:right
        bind 1 x press=key:14
        bind 2 a press=key:16
        bind 2 rb press=mouse:middle
        bind 2 dpup press=key:17
        bind 2 b press=layer:base
        """,
        """
        bind 0 rb press=layer:hold:1
        bind 0 a press=key:20
        bind 0 b press=key:21
        bind 0 x tap=key:22 hold=key:23 holdtime=0.15
        bind 0 lb press=mouse:left
        bind 1 a press=key:24
        bind 1 lb press=mouse:right turbo=80
        """,
        "bind 0 a press=key:12\nbind 0 lb press=layer:hold:1\nbind 1 a press=key:13",
        "",
    ]
    static let buttons = ["a", "b", "x", "y", "lb", "rb", "back", "start", "dpup", "dpdown", "ls", "rs"]

    func testRandomPlayNeverDoublesDropsOrStrandsAnOutput() {
        for seed in UInt64(1)...UInt64(60) { run(seed: seed, steps: 600) }
    }

    private func run(seed: UInt64, steps: Int) {
        var rng = SplitMix(seed)
        let r = StateRecorder(Self.profiles[Int(rng.next() % UInt64(Self.profiles.count))])
        var physical: Set<String> = []
        var t = 1.0
        for step in 0..<steps {
            t += Double(rng.next() % 120) / 1000
            switch rng.next() % 100 {
            case 0..<70:
                let b = Self.buttons[Int(rng.next() % UInt64(Self.buttons.count))]
                let down = !physical.contains(b)
                if down { physical.insert(b) } else { physical.remove(b) }
                pe_button(r.engine, pe_input_named(b), down, t)
            case 70..<85: pe_tick(r.engine, t)
            case 85..<91:
                let text = "nokpad 1\n" + Self.profiles[Int(rng.next() % UInt64(Self.profiles.count))]
                if !text.withCString({ pe_update_profile(r.engine, $0) }) { r.replace(text, at: t, held: physical) }
            case 91..<95: pe_release_outputs(r.engine, t)
            case 95..<98: pe_release_all(r.engine, t)
            default: pe_release_main(r.engine, t)
            }
            if let problem = r.problem { XCTFail("seed \(seed) step \(step): \(problem)"); return }
        }
        // The player lets go of everything, and time passes (taps, holds, turbo and double-taps all settle).
        for b in physical { t += 0.01; pe_button(r.engine, pe_input_named(b), false, t) }
        for _ in 0..<40 { t += 0.05; pe_tick(r.engine, t) }
        if let problem = r.problem { XCTFail("seed \(seed) after letting go: \(problem)"); return }
        XCTAssertEqual(r.held, [], "seed \(seed): still held after letting go of everything")
    }
}

/// Keeps what the engine holds down now, and the first thing it did that no real device could.
private final class StateRecorder {
    var engine: OpaquePointer?
    var held: Set<String> = []
    var problem: String?
    private var sink = pe_sink()

    init(_ profile: String) {
        sink.ctx = Unmanaged.passUnretained(self).toOpaque()
        sink.pad_button = { c, b, d in StateRecorder.of(c).change("pad \(String(cString: pe_input_name(b)))", d) }
        sink.key = { c, k, d in StateRecorder.of(c).change("key \(k)", d) }
        sink.mouse_button = { c, b, d in StateRecorder.of(c).change("mouse \(b)", d) }
        engine = pe_create("nokpad 1\n" + profile, sink)
    }
    deinit { pe_destroy(engine) }
    static func of(_ c: UnsafeMutableRawPointer?) -> StateRecorder { Unmanaged<StateRecorder>.fromOpaque(c!).takeUnretainedValue() }

    func change(_ output: String, _ down: Bool) {
        guard problem == nil else { return }
        if down {
            if held.contains(output) { problem = "\(output) pressed again while held" }
            held.insert(output)
        } else {
            if !held.contains(output) { problem = "\(output) released while not held" }
            held.remove(output)
        }
    }

    /// What the app does when a profile can't be updated in place: everything let go, then a new engine.
    func replace(_ text: String, at t: Double, held physical: Set<String>) {
        pe_release_all(engine, t)
        pe_destroy(engine)
        engine = text.withCString { pe_create($0, sink) }
        // The new engine starts with no buttons down; ones still held send their release later, which it ignores.
        _ = physical
    }
}

private struct SplitMix {
    var state: UInt64
    init(_ seed: UInt64) { state = seed }
    mutating func next() -> UInt64 {
        state &+= 0x9E3779B97F4A7C15
        var z = state
        z = (z ^ (z >> 30)) &* 0xBF58476D1CE4E5B9
        z = (z ^ (z >> 27)) &* 0x94D049BB133CEB4F
        return z ^ (z >> 31)
    }
}
