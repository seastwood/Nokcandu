import Foundation

/// The live test's recent events (GitHub issue 24): what was pressed on the controller and what the game got, each
/// kept for a few seconds so a quick sequence can be read after it happened. Inputs and outputs are kept in two
/// lanes on one clock; the engine doesn't say which input caused which output, so they only line up by time.
///
/// Continuous things (mouse movement, a stick held over) arrive hundreds of times a second. Recorded with
/// `combining: true`, they extend one entry for as long as they keep coming instead of adding one each time.
public struct PadTestTimeline: Equatable, Sendable {
    public enum Lane: Sendable, Equatable { case input, output }

    public struct Event: Equatable, Sendable, Identifiable {
        public let id: Int
        public let lane: Lane
        /// What happened, as the tester names it ("a", "key:42", "mouse:move", ...).
        public let token: String
        /// When it began (seconds, the tester's clock).
        public let at: Double
        /// When it was last seen: the same as `at`, later for a combined entry that kept coming. The list is in this
        /// order, newest first.
        public var last: Double
        public let combined: Bool
    }

    /// How long an event stays after it was last seen.
    public var lifetime: Double
    /// The most events kept (oldest dropped first), so a flood of presses can't grow the list.
    public var limit: Int
    /// A combined entry is continued while the same thing arrives again within this gap; after it, a new one starts.
    public var combineGap: Double
    /// Newest first.
    public private(set) var events: [Event] = []
    private var nextID = 0

    public init(lifetime: Double = 4, limit: Int = 40, combineGap: Double = 0.3) {
        self.lifetime = lifetime; self.limit = limit; self.combineGap = combineGap
    }

    /// Notes an event at `time`. Returns whether the list changed in a way worth showing (a combined entry that is
    /// only kept alive counts too, since its age decides its fading).
    @discardableResult
    public mutating func record(_ token: String, lane: Lane, at time: Double, combining: Bool = false) -> Bool {
        prune(now: time)
        if combining, let i = events.firstIndex(where: { $0.combined && $0.lane == lane && $0.token == token }),
           time - events[i].last <= combineGap {
            // Still going: it is the newest thing in its lane, so it moves to the front (and is the last to be dropped
            // by the limit).
            var event = events.remove(at: i)
            event.last = max(event.last, time)
            events.insert(event, at: 0)
            return true
        }
        events.insert(Event(id: nextID, lane: lane, token: token, at: time, last: time, combined: combining), at: 0)
        nextID &+= 1
        if events.count > limit { events.removeLast(events.count - limit) }
        return true
    }

    /// Drops what has been gone longer than `lifetime`. Returns whether anything was dropped.
    @discardableResult
    public mutating func prune(now: Double) -> Bool {
        let before = events.count
        events.removeAll { now - $0.last > lifetime }
        return events.count != before
    }

    public mutating func clear() { events = [] }

    /// How far gone an event is at `now`: 0 just seen, 1 about to be dropped. It is both the event's place along the
    /// timeline (0 at the left edge) and how faded it is.
    public func age(_ event: Event, now: Double) -> Double {
        guard lifetime > 0 else { return 1 }
        return min(1, max(0, (now - event.last) / lifetime))
    }

    /// Lays one lane's labels out along a strip `width` wide, newest on the left: each at its time's place, pushed
    /// right just enough not to overlap the newer one before it. `widths` are the labels' widths, in the lane's
    /// order (newest first). Labels that end up past the strip are left out.
    public static func layout(positions: [Double], widths: [Double], width: Double, gap: Double = 4) -> [Double?] {
        var result: [Double?] = []
        var nextFree = 0.0
        for (p, w) in zip(positions, widths) {
            let x = max(p * width, nextFree)
            if x >= width { result.append(nil); continue }
            result.append(x)
            nextFree = x + w + gap
        }
        return result
    }
}
