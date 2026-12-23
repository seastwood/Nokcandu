import XCTest
@testable import NokcanduCore

/// The live test's timeline (GitHub issue 24): events kept a few seconds, newest first, combined when continuous.
final class PadTestTimelineTests: XCTestCase {
    func testNewestFirstAndBothLanes() {
        var t = PadTestTimeline()
        t.record("a", lane: .input, at: 1)
        t.record("key:4", lane: .output, at: 1.01)
        t.record("b", lane: .input, at: 1.5)
        XCTAssertEqual(t.events.map(\.token), ["b", "key:4", "a"])
        XCTAssertEqual(t.events.map(\.lane), [.input, .output, .input])
        XCTAssertEqual(Set(t.events.map(\.id)).count, 3)
    }

    func testEventsAgeOutAfterTheirLifetime() {
        var t = PadTestTimeline(lifetime: 4)
        t.record("a", lane: .input, at: 10)
        XCTAssertFalse(t.prune(now: 13.9))
        XCTAssertEqual(t.events.count, 1)
        XCTAssertEqual(t.age(t.events[0], now: 12), 0.5, accuracy: 1e-9)
        XCTAssertTrue(t.prune(now: 14.1))
        XCTAssertTrue(t.events.isEmpty)
        // Recording prunes too.
        t.record("a", lane: .input, at: 20)
        t.record("b", lane: .input, at: 25)
        XCTAssertEqual(t.events.map(\.token), ["b"])
    }

    func testTheListIsCapped() {
        var t = PadTestTimeline(limit: 5)
        for i in 0..<12 { t.record("k\(i)", lane: .output, at: Double(i) * 0.01) }
        XCTAssertEqual(t.events.map(\.token), ["k11", "k10", "k9", "k8", "k7"])
    }

    func testContinuousMovementIsOneEntry() {
        var t = PadTestTimeline(lifetime: 4, combineGap: 0.3)
        for i in 0..<500 { t.record("mouse:move", lane: .output, at: 1 + Double(i) * 0.002, combining: true) }
        XCTAssertEqual(t.events.count, 1)
        XCTAssertEqual(t.events[0].at, 1)
        XCTAssertEqual(t.events[0].last, 1 + 499 * 0.002, accuracy: 1e-9)
        // Kept while it keeps coming, though it began more than a lifetime ago.
        for i in 0..<30 { t.record("mouse:move", lane: .output, at: 2 + Double(i) * 0.2, combining: true) }
        XCTAssertEqual(t.events.count, 1)
        // After a pause it is a new entry; the old one stays until it ages out.
        t.record("mouse:move", lane: .output, at: 9, combining: true)
        XCTAssertEqual(t.events.count, 2)
        // Presses between movements don't split it, and the same token in the other lane is its own entry.
        t.record("a", lane: .input, at: 9.1)
        t.record("mouse:move", lane: .output, at: 9.2, combining: true)
        t.record("mouse:move", lane: .input, at: 9.2, combining: true)
        XCTAssertEqual(t.events.map(\.token), ["mouse:move", "mouse:move", "a", "mouse:move"])
        XCTAssertEqual(t.events.map(\.lane), [.input, .output, .input, .output])
        XCTAssertEqual(t.events.map(\.last), t.events.map(\.last).sorted(by: >), "newest first by when last seen")
    }

    func testAnOngoingEntryMovesToTheFrontAndOutlivesTheLimit() {
        var t = PadTestTimeline(limit: 3, combineGap: 0.3)
        t.record("Mouse movement", lane: .output, at: 1, combining: true)
        t.record("key:4", lane: .output, at: 1.1)
        t.record("Mouse movement", lane: .output, at: 1.2, combining: true)
        XCTAssertEqual(t.events.map(\.token), ["Mouse movement", "key:4"])
        XCTAssertEqual(t.events[0].at, 1)
        for i in 0..<5 {
            t.record("key:\(i)", lane: .output, at: 1.25 + Double(i) * 0.01)
            t.record("Mouse movement", lane: .output, at: 1.26 + Double(i) * 0.01, combining: true)
        }
        XCTAssertEqual(t.events.first?.token, "Mouse movement")
        XCTAssertEqual(t.events.count, 3)
        XCTAssertEqual(t.events.filter { $0.token == "Mouse movement" }.count, 1)
    }

    func testPressesAreNeverCombined() {
        var t = PadTestTimeline()
        t.record("a", lane: .input, at: 1)
        t.record("a", lane: .input, at: 1.05)
        XCTAssertEqual(t.events.count, 2)
    }

    func testLayoutKeepsOrderWithoutOverlapping() {
        // Two presses at the same moment: the older is pushed right of the newer.
        let x = PadTestTimeline.layout(positions: [0, 0, 0.5, 0.99], widths: [30, 20, 40, 40], width: 200, gap: 4)
        XCTAssertEqual(x[0], 0)
        XCTAssertEqual(x[1], 34)
        XCTAssertEqual(x[2], 100)
        XCTAssertEqual(x[3], 198)
        // Pushed past the end: left out.
        let y = PadTestTimeline.layout(positions: [0.9, 0.9], widths: [30, 30], width: 200, gap: 4)
        XCTAssertEqual(y[0], 180)
        XCTAssertNil(y[1])
    }
}
