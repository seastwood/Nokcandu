import CoreGraphics

/// The controller profile editor's schematic view, laid out like a wiring diagram: every control's mapping sits
/// in a column beside the controller, joined to its control by a line that only runs straight, at 45° or at 90°.
///
/// What it guarantees, and `problems` checks (the tests and `Nokcandu --ui-check` run it on every controller):
/// labels never overlap each other, the controls or the picture's edges; a line never crosses another line or
/// runs over a control other than its own; and a line only turns at 45° or 90°. Mirror-image controls get
/// mirror-image lines, so a symmetric controller gives a symmetric drawing.
///
/// How: each line first leaves its control across the controller to the picture's edge, along a "channel" (a
/// horizontal run, reached from the control straight or by one 45° step when something is in the way). The
/// channels are chosen so no two touch. Beyond the edge the labels stack in the channels' order, each as near its
/// channel as the others allow, and every line keeps to its own vertical track there, with 45° corners (PCB style):
/// the lines that go down turn in order from the lowest, those that go up from the highest, so none cross.
public enum MappingSchematic {
    public enum Side: Sendable, Hashable { case left, right }

    /// One label and its line.
    public struct Callout: Sendable {
        public var id: String
        /// Where its line starts: the control's centre (the line runs under the control, so it shows from its rim).
        public var anchor: CGPoint
        public var side: Side
        /// The label's height (its rows).
        public var height: CGFloat
        /// The obstacles its line may start under: its own control, or every control of its group (the D-pad).
        public var own: Set<String>
        /// Where its label's middle should be, if not level with its line's channel (a custom layout's panel
        /// offset). Labels still stack in their lines' order, so lines never cross; this only moves them.
        public var preferredY: CGFloat?
        public init(id: String, anchor: CGPoint, side: Side, height: CGFloat, own: Set<String>, preferredY: CGFloat? = nil) {
            self.id = id; self.anchor = anchor; self.side = side; self.height = height; self.own = own; self.preferredY = preferredY
        }
    }

    /// A control drawn on the picture: lines go round it, labels keep off it.
    public struct Obstacle: Sendable {
        public var id: String
        public var rect: CGRect
        /// Drawn as a circle or capsule (sticks, round buttons): lines may pass its rectangle's corners.
        public var round: Bool
        public init(id: String, rect: CGRect, round: Bool = false) { self.id = id; self.rect = rect; self.round = round }
    }

    public struct Metrics: Sendable {
        /// Space kept between a line and a control it passes.
        public var clearance: CGFloat = 3
        /// The least distance between two lines' channels across the controller.
        public var channelGap: CGFloat = 6
        /// Space between labels in a column.
        public var labelGap: CGFloat = 4
        /// Distance between neighbouring vertical tracks beside the controller.
        public var track: CGFloat = 6
        /// The 45° corners' size.
        public var chamfer: CGFloat = 4
        /// How far a channel may move up or down from its control.
        public var maxJog: CGFloat = 160
        public init() {}
    }

    /// A placed label and its line, from the control to the label.
    public struct Placed: Sendable, Equatable {
        public var id: String
        public var side: Side
        public var label: CGRect
        public var path: [CGPoint]
        /// Where the line meets the label.
        public var terminal: CGPoint { path.last ?? .zero }
    }

    public struct Result: Sendable {
        public var placed: [Placed]
        /// Anything the guarantees above don't hold for (empty when the drawing is clean).
        public var problems: [String]
    }

    /// The tallest column's height, for sizing the canvas before laying it out.
    public static func columnHeight(_ callouts: [Callout], side: Side, metrics: Metrics = Metrics()) -> CGFloat {
        let h = callouts.filter { $0.side == side }.map(\.height)
        return h.reduce(0, +) + CGFloat(max(0, h.count - 1)) * metrics.labelGap
    }

    /// Lays the labels out in two columns, `labelWidth` wide, at the canvas's left and right edges; `inner` is
    /// the picture's extent (its controls and outline), which the lines cross to reach the columns.
    public static func layout(_ callouts: [Callout], obstacles: [Obstacle], inner: CGRect, canvas: CGSize,
                              labelWidth: CGFloat, metrics m: Metrics = Metrics()) -> Result {
        var problems: [String] = []
        let all = obstacles.reduce(inner) { $0.union($1.rect) }
        let edge: [Side: CGFloat] = [.left: all.minX - m.clearance, .right: all.maxX + m.clearance]
        let labelX: [Side: CGFloat] = [.left: labelWidth, .right: canvas.width - labelWidth]
        var placedInner: [(id: String, side: Side, segments: [CGPoint], channel: CGFloat)] = []

        // 1. Across the controller: the outermost controls first (short, straight lines), then the ones inside
        // them, which step round what is in their way. A line that finds no way goes first in the next try (up
        // to four tries per side); the try with the fewest blocked lines is kept.
        for side in [Side.left, .right] {
            let x0 = edge[side]!
            var order = callouts.filter { $0.side == side }.sorted {
                let a = abs($0.anchor.x - x0), b = abs($1.anchor.x - x0)
                return a != b ? a < b : $0.anchor.y < $1.anchor.y
            }
            var best: (routes: [(id: String, side: Side, segments: [CGPoint], channel: CGFloat)], blocked: [String])?
            for _ in 0..<4 {
                let r = route(order, side: side, edge: x0, obstacles: obstacles, canvas: canvas, metrics: m)
                if best == nil || r.blocked.count < best!.blocked.count { best = r }
                if r.blocked.isEmpty { break }
                order = order.filter { r.blocked.contains($0.id) } + order.filter { !r.blocked.contains($0.id) }
            }
            placedInner += best!.routes
            problems += best!.blocked.map { "\($0): no clear way across the controller" }
        }

        // 2. Beside the controller: labels stacked in channel order, near their channels; tracks; terminals.
        var placed: [Placed] = []
        for side in [Side.left, .right] {
            let dir: CGFloat = side == .left ? -1 : 1
            let rows = placedInner.filter { $0.side == side }.sorted { $0.channel < $1.channel }
            let heights = rows.map { r in callouts.first { $0.id == r.id }!.height }
            let desired = rows.map { r in callouts.first { $0.id == r.id }!.preferredY ?? r.channel }
            let tops = stack(desired: desired, heights: heights, gap: m.labelGap, within: 0...canvas.height)
            if let last = tops.last, last + heights.last! > canvas.height + 0.5 { problems.append("\(side) column: taller than the canvas") }
            let lx = labelX[side]!, x0 = edge[side]!
            // Where each line meets its label: level with its channel where the label reaches it.
            let terminals = rows.indices.map { i in min(max(rows[i].channel, tops[i] + min(6, heights[i] / 2)), tops[i] + heights[i] - min(6, heights[i] / 2)) }
            // Tracks: lines going down turn in order from the lowest, lines going up from the highest.
            var track: [Int: Int] = [:]
            let down = rows.indices.filter { terminals[$0] > rows[$0].channel + 0.5 }.sorted { rows[$0].channel > rows[$1].channel }
            let up = rows.indices.filter { terminals[$0] < rows[$0].channel - 0.5 }.sorted { rows[$0].channel < rows[$1].channel }
            for (n, i) in down.enumerated() { track[i] = n }
            for (n, i) in up.enumerated() { track[i] = n }
            let tracks = max(down.count, up.count)
            let room = (lx - x0) * dir - 2 * m.chamfer - 2
            let spacing = tracks > 1 ? min(m.track, room / CGFloat(tracks)) : m.track
            if tracks > 0, spacing < 3 { problems.append("\(side) column: too little room beside the controller for \(tracks) tracks") }
            for (i, r) in rows.enumerated() {
                var path = r.segments
                let t = terminals[i], y = r.channel
                if let n = track[i] {
                    let e = x0 + dir * (m.chamfer + 1 + CGFloat(n) * spacing)
                    let c = min(m.chamfer, abs(t - y) / 2)
                    let v: CGFloat = t > y ? 1 : -1
                    path.append(contentsOf: [CGPoint(x: e - dir * c, y: y), CGPoint(x: e, y: y + v * c),
                                             CGPoint(x: e, y: t - v * c), CGPoint(x: e + dir * c, y: t), CGPoint(x: lx, y: t)])
                } else {
                    path.append(CGPoint(x: lx, y: y))
                }
                let frame = CGRect(x: side == .left ? 0 : lx, y: tops[i], width: labelWidth, height: heights[i])
                placed.append(Placed(id: r.id, side: side, label: frame, path: simplify(path)))
            }
        }
        problems += self.problems(placed, obstacles: obstacles, owners: Dictionary(uniqueKeysWithValues: callouts.map { ($0.id, $0.own) }),
                                  canvas: canvas, clearance: m.clearance)
        return Result(placed: placed, problems: problems)
    }

    /// Each callout's line across the controller to `x0`, in order, each clear of the controls and of the lines
    /// before it.
    static func route(_ callouts: [Callout], side: Side, edge x0: CGFloat, obstacles: [Obstacle], canvas: CGSize, metrics m: Metrics)
        -> (routes: [(id: String, side: Side, segments: [CGPoint], channel: CGFloat)], blocked: [String]) {
        let dir: CGFloat = side == .left ? -1 : 1
        var routes: [(id: String, side: Side, segments: [CGPoint], channel: CGFloat)] = []
        var blocked: [String] = []
        for c in callouts {
            var found: [CGPoint]?
            var channel = c.anchor.y
            search: for step in 0...Int(m.maxJog) {
                for d in step == 0 ? [CGFloat(0)] : [CGFloat(step), CGFloat(-step)] {
                    let y = c.anchor.y + d
                    guard y > m.clearance, y < canvas.height - m.clearance else { continue }
                    var shapes: [[CGPoint]] = []
                    if d == 0 {
                        shapes = [[c.anchor, CGPoint(x: x0, y: y)]]
                    } else {
                        // Straight out, one 45° step to the channel, then on to the edge (PCB style): the step
                        // right at the control first, then further out, then straight up or down.
                        var run: CGFloat = 0
                        while (c.anchor.x + dir * (run + abs(d)) - x0) * dir < 0 {
                            let a = CGPoint(x: c.anchor.x + dir * run, y: c.anchor.y)
                            shapes.append([c.anchor, a, CGPoint(x: a.x + dir * abs(d), y: y), CGPoint(x: x0, y: y)])
                            run += 4
                        }
                        shapes.append([c.anchor, CGPoint(x: c.anchor.x, y: y), CGPoint(x: x0, y: y)])
                    }
                    for s in shapes.map(simplify) where clear(visible(s, of: c, in: obstacles), of: obstacles, except: c.own, by: m.clearance)
                        && routes.allSatisfy({ other in
                            abs(other.channel - y) >= m.channelGap && distance(s, other.segments) >= m.channelGap }) {
                        found = s; channel = y
                        break search
                    }
                }
            }
            if found == nil { blocked.append(c.id) }
            routes.append((c.id, side, found ?? [c.anchor, CGPoint(x: x0, y: c.anchor.y)], channel))
        }
        return (routes, blocked)
    }

    /// Everything that breaks the drawing's rules (see the type's description).
    public static func problems(_ placed: [Placed], obstacles: [Obstacle], owners: [String: Set<String>], canvas: CGSize, clearance: CGFloat) -> [String] {
        var out: [String] = []
        let bounds = CGRect(origin: .zero, size: canvas).insetBy(dx: -0.5, dy: -0.5)
        for (i, p) in placed.enumerated() {
            if !bounds.contains(p.label) { out.append("\(p.id): label outside the picture") }
            for o in obstacles where o.rect.intersects(p.label) { out.append("\(p.id): label over \(o.id)") }
            for q in placed[(i + 1)...] where p.label.intersects(q.label) { out.append("\(p.id): label over \(q.id)'s label") }
            for (a, b) in zip(p.path, p.path.dropFirst()) {
                let dx = abs(b.x - a.x), dy = abs(b.y - a.y)
                if dx > 0.01, dy > 0.01, abs(dx - dy) > 0.01 { out.append("\(p.id): a line turns at an angle other than 45° or 90°") }
            }
            let own = owners[p.id] ?? []
            let start = obstacles.first { own.contains($0.id) && $0.rect.contains(p.path.first ?? .zero) }
            if !clear(start.map { exit(p.path, from: $0.rect) } ?? p.path, of: obstacles, except: own, by: clearance - 0.01) { out.append("\(p.id): line runs over another control") }
            for q in placed[(i + 1)...] where distance(p.path, q.path) < 2 { out.append("\(p.id): line meets \(q.id)'s line") }
            for q in placed where q.id != p.id && crosses(p.path, q.label) { out.append("\(p.id): line runs through \(q.id)'s label") }
        }
        return out
    }

    // MARK: Pieces

    /// The part of a line that shows: from where it leaves the control it starts in (drawn over the rest).
    static func visible(_ path: [CGPoint], of c: Callout, in obstacles: [Obstacle]) -> [CGPoint] {
        guard let start = obstacles.first(where: { c.own.contains($0.id) && $0.rect.contains(c.anchor) }) else { return path }
        return exit(path, from: start.rect)
    }

    /// A path from where it first leaves `r` (the whole path when it starts outside).
    public static func exit(_ path: [CGPoint], from r: CGRect) -> [CGPoint] {
        guard let first = path.first, r.contains(first) else { return path }
        for (i, (a, b)) in zip(path, path.dropFirst()).enumerated() where !r.contains(b) || i == path.count - 2 {
            var lo: CGFloat = 0, hi: CGFloat = 1
            for _ in 0..<24 {
                let m = (lo + hi) / 2
                if r.contains(CGPoint(x: a.x + (b.x - a.x) * m, y: a.y + (b.y - a.y) * m)) { lo = m } else { hi = m }
            }
            return [CGPoint(x: a.x + (b.x - a.x) * hi, y: a.y + (b.y - a.y) * hi)] + path[(i + 1)...]
        }
        return path
    }

    /// Label tops: as near each desired centre as possible, in order, never overlapping, inside `within`.
    /// (Pool adjacent violators: neighbours that would overlap move as one block, centred on their average.)
    static func stack(desired: [CGFloat], heights: [CGFloat], gap: CGFloat, within: ClosedRange<CGFloat>) -> [CGFloat] {
        guard !desired.isEmpty else { return [] }
        // Offsets of each label's top inside a block, and blocks of [first, last] with their top.
        var blocks: [(first: Int, last: Int, top: CGFloat)] = []
        func offset(_ i: Int, in b: (first: Int, last: Int, top: CGFloat)) -> CGFloat {
            (b.first..<i).reduce(0) { $0 + heights[$1] + gap }
        }
        func best(_ first: Int, _ last: Int) -> CGFloat {
            let b = (first: first, last: last, top: CGFloat(0))
            return (first...last).reduce(0) { $0 + desired[$1] - heights[$1] / 2 - offset($1, in: b) } / CGFloat(last - first + 1)
        }
        func bottom(_ b: (first: Int, last: Int, top: CGFloat)) -> CGFloat { b.top + offset(b.last, in: b) + heights[b.last] }
        for i in desired.indices {
            blocks.append((i, i, desired[i] - heights[i] / 2))
            while blocks.count > 1, bottom(blocks[blocks.count - 2]) + gap > blocks[blocks.count - 1].top {
                let b = blocks.removeLast(), a = blocks.removeLast()
                blocks.append((a.first, b.last, best(a.first, b.last)))
            }
        }
        var tops = [CGFloat](repeating: 0, count: desired.count)
        for b in blocks { for i in b.first...b.last { tops[i] = b.top + offset(i, in: b) } }
        // Inside the canvas: pushed down from the top, then up from the bottom.
        var floor = within.lowerBound
        for i in tops.indices { tops[i] = max(tops[i], floor); floor = tops[i] + heights[i] + gap }
        var ceiling = within.upperBound
        for i in tops.indices.reversed() { tops[i] = min(tops[i], ceiling - heights[i]); ceiling = tops[i] - gap }
        return tops.map { $0.rounded() }
    }

    /// Drops points that don't turn (and repeated points).
    static func simplify(_ p: [CGPoint]) -> [CGPoint] {
        var out: [CGPoint] = []
        for q in p {
            if let l = out.last, abs(l.x - q.x) < 0.01, abs(l.y - q.y) < 0.01 { continue }
            if out.count >= 2 {
                let a = out[out.count - 2], b = out[out.count - 1]
                if abs((b.x - a.x) * (q.y - b.y) - (b.y - a.y) * (q.x - b.x)) < 0.01 { out[out.count - 1] = q; continue }
            }
            out.append(q)
        }
        return out
    }

    static func clear(_ path: [CGPoint], of obstacles: [Obstacle], except own: Set<String>, by clearance: CGFloat) -> Bool {
        for o in obstacles where !own.contains(o.id) {
            let r = o.rect.insetBy(dx: -clearance, dy: -clearance)
            for (a, b) in zip(path, path.dropFirst()) where segment(a, b, hits: r) {
                guard o.round else { return false }
                // A capsule: the segment between its end circles' centres, widened by its radius and the clearance.
                let radius = min(o.rect.width, o.rect.height) / 2
                let inset = radius
                let core: (CGPoint, CGPoint) = o.rect.width >= o.rect.height
                    ? (CGPoint(x: o.rect.minX + inset, y: o.rect.midY), CGPoint(x: o.rect.maxX - inset, y: o.rect.midY))
                    : (CGPoint(x: o.rect.midX, y: o.rect.minY + inset), CGPoint(x: o.rect.midX, y: o.rect.maxY - inset))
                if segmentDistance(a, b, core.0, core.1) < radius + clearance - 0.01 { return false }
            }
        }
        return true
    }

    static func crosses(_ path: [CGPoint], _ r: CGRect) -> Bool {
        zip(path, path.dropFirst()).contains { segment($0, $1, hits: r.insetBy(dx: 0.5, dy: 0.5)) }
    }

    /// Whether segment a–b passes through the rectangle's inside (Liang–Barsky).
    static func segment(_ a: CGPoint, _ b: CGPoint, hits r: CGRect) -> Bool {
        var t0: CGFloat = 0, t1: CGFloat = 1
        let dx = b.x - a.x, dy = b.y - a.y
        for (p, q) in [(-dx, a.x - r.minX), (dx, r.maxX - a.x), (-dy, a.y - r.minY), (dy, r.maxY - a.y)] {
            if abs(p) < 1e-9 { if q <= 0 { return false }; continue }
            let t = q / p
            if p < 0 { if t > t1 { return false }; t0 = max(t0, t) } else { if t < t0 { return false }; t1 = min(t1, t) }
        }
        return t1 - t0 > 1e-6
    }

    /// The least distance between two polylines.
    static func distance(_ p: [CGPoint], _ q: [CGPoint]) -> CGFloat {
        var d = CGFloat.greatestFiniteMagnitude
        for (a, b) in zip(p, p.dropFirst()) { for (c, e) in zip(q, q.dropFirst()) { d = min(d, segmentDistance(a, b, c, e)) } }
        return d
    }

    static func segmentDistance(_ a: CGPoint, _ b: CGPoint, _ c: CGPoint, _ d: CGPoint) -> CGFloat {
        func cross(_ o: CGPoint, _ p: CGPoint, _ q: CGPoint) -> CGFloat { (p.x - o.x) * (q.y - o.y) - (p.y - o.y) * (q.x - o.x) }
        let d1 = cross(c, d, a), d2 = cross(c, d, b), d3 = cross(a, b, c), d4 = cross(a, b, d)
        if ((d1 > 0 && d2 < 0) || (d1 < 0 && d2 > 0)) && ((d3 > 0 && d4 < 0) || (d3 < 0 && d4 > 0)) { return 0 }
        return min(pointDistance(a, c, d), pointDistance(b, c, d), pointDistance(c, a, b), pointDistance(d, a, b))
    }

    public static func pointDistance(_ p: CGPoint, _ a: CGPoint, _ b: CGPoint) -> CGFloat {
        let dx = b.x - a.x, dy = b.y - a.y, l = dx * dx + dy * dy
        let t = l == 0 ? 0 : max(0, min(1, ((p.x - a.x) * dx + (p.y - a.y) * dy) / l))
        return hypot(p.x - (a.x + t * dx), p.y - (a.y + t * dy))
    }
}
