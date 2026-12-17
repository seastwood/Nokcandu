import CoreGraphics

/// The profile editor's compact view: each control's mapping written right beside it. Every caption tries its
/// places in order (below, above, outward…) at its full width, then narrower, and takes the first spot that
/// touches no control and no other caption, inside the picture. So captions never sit on a button or on each
/// other, whatever the controller's layout; the text shrinks to its box and the full mapping is in the
/// caption's tooltip.
public enum CompactCaptions {
    public enum Place: Sendable, Hashable {
        case below, above, left, right
        /// Below or above, reaching out to one side from the control's middle (for crowded clusters).
        case belowLeft, belowRight, aboveLeft, aboveRight
        /// Which way its text lines up: -1 to its right edge (towards the control), 1 to its left, 0 centred.
        public var alignment: Int {
            switch self { case .left, .belowLeft, .aboveLeft: -1; case .right, .belowRight, .aboveRight: 1; default: 0 }
        }
    }

    public struct Item: Sendable {
        public var id: String
        /// The control it belongs to.
        public var control: CGRect
        /// Where it may go, best first.
        public var places: [Place]
        /// Its height, and the widths to try, widest first (nil: the defaults given to `fit`).
        public var height: CGFloat?
        public var widths: [CGFloat]?
        public init(id: String, control: CGRect, places: [Place], height: CGFloat? = nil, widths: [CGFloat]? = nil) {
            self.id = id; self.control = control; self.places = places; self.height = height; self.widths = widths
        }
    }

    public struct Placed: Sendable, Equatable {
        public var rect: CGRect
        public var place: Place
        /// Nowhere was free: left out (its rect is null); the mapping is still in the control's tooltip.
        public var crowded: Bool
    }

    /// Places every caption (in the items' order: put the most constrained first). `obstacles` are the picture's
    /// controls and anything else captions must keep off; an item's own control is never in its way.
    ///
    /// Each caption takes the first of its places that is free, widest first; when one finds none, the search
    /// goes back and moves the captions before it (a bounded search). A caption with no free place at all is
    /// left out (`crowded`, with no rect): it is never drawn over anything.
    public static func fit(_ items: [Item], obstacles: [CGRect], bounds: CGRect, height: CGFloat = 12,
                           widths: [CGFloat] = [64, 56, 48, 42, 36, 30], gap: CGFloat = 1.5) -> [String: Placed] {
        // Every caption's free spots on its own (inside the picture, clear of every other control), best first.
        let options: [[Placed]] = items.map { item in
            let h = item.height ?? height
            var out: [Placed] = []
            for w in item.widths ?? widths {
                for p in item.places {
                    let r = rect(p, of: item.control, width: w, height: h, gap: gap)
                    guard bounds.contains(r) else { continue }
                    let inflated = r.insetBy(dx: -0.5, dy: -0.5)
                    if obstacles.contains(where: { $0 != item.control && $0.intersects(inflated) }) { continue }
                    out.append(Placed(rect: r, place: p, crowded: false))
                }
            }
            return out
        }
        // Depth first: the captions in `order`, each in its best spot clear of those before it.
        func search(_ order: [Int]) -> [Int: Int] {
            var chosen: [Int: Int] = [:], best: [Int: Int] = [:], bestCount = -1, steps = 0
            func place(_ k: Int, _ count: Int) -> Bool {
                steps += 1
                if count + (order.count - k) <= bestCount { return false }
                if k == order.count {
                    if count > bestCount { best = chosen; bestCount = count }
                    return count == order.count
                }
                if steps > 5_000 { return false }
                let item = order[k]
                for (n, o) in options[item].enumerated() {
                    let inflated = o.rect.insetBy(dx: -0.5, dy: -0.5)
                    if chosen.contains(where: { options[$0.key][$0.value].rect.intersects(inflated) }) { continue }
                    chosen[item] = n
                    if place(k + 1, count + 1) { return true }
                    chosen[item] = nil
                }
                // No free spot (or none that lets the rest fit): leave this one out and go on.
                return place(k + 1, count)
            }
            _ = place(0, 0)
            return best
        }
        // A caption left out goes first in the next try (up to four tries); the try placing the most wins.
        var order = Array(items.indices), best: [Int: Int] = [:]
        for _ in 0..<4 {
            let found = search(order)
            if found.count > best.count { best = found }
            if best.count == items.count { break }
            let missing = order.filter { found[$0] == nil }
            order = missing + order.filter { found[$0] != nil }
        }
        var out: [String: Placed] = [:]
        for (k, item) in items.enumerated() {
            if let n = best[k] { out[item.id] = options[k][n] }
            else { out[item.id] = Placed(rect: .null, place: item.places.first ?? .below, crowded: true) }
        }
        return out
    }

    public static func rect(_ p: Place, of c: CGRect, width w: CGFloat, height h: CGFloat, gap: CGFloat) -> CGRect {
        switch p {
        case .below: CGRect(x: c.midX - w / 2, y: c.maxY + gap, width: w, height: h)
        case .above: CGRect(x: c.midX - w / 2, y: c.minY - gap - h, width: w, height: h)
        case .left: CGRect(x: c.minX - gap - w, y: c.midY - h / 2, width: w, height: h)
        case .right: CGRect(x: c.maxX + gap, y: c.midY - h / 2, width: w, height: h)
        case .belowLeft: CGRect(x: c.midX + 4 - w, y: c.maxY + gap, width: w, height: h)
        case .belowRight: CGRect(x: c.midX - 4, y: c.maxY + gap, width: w, height: h)
        case .aboveLeft: CGRect(x: c.midX + 4 - w, y: c.minY - gap - h, width: w, height: h)
        case .aboveRight: CGRect(x: c.midX - 4, y: c.minY - gap - h, width: w, height: h)
        }
    }
}
