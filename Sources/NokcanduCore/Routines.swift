import Foundation

/// Routines (Controls → Routines): a list of timed keyboard, mouse and controller actions that Nokcandu plays back
/// once, a number of times or until stopped. A utility kept apart from controller profiles: a routine runs on its
/// own, started from its page, the menu bar or a key of its own, and Escape always stops it.
public struct Routine: Codable, Hashable, Identifiable, Sendable {
    public struct Step: Codable, Hashable, Identifiable, Sendable {
        public enum Kind: String, Codable, CaseIterable, Sendable {
            case key, keyDown, keyUp, click, mouseDown, mouseUp, moveTo, move, path, scroll, button, buttonDown, buttonUp, stick, type, wait
            public var title: String {
                switch self {
                case .key: "Press a key"; case .keyDown: "Hold a key down"; case .keyUp: "Let go of a key"
                case .click: "Click"; case .mouseDown: "Hold a mouse button"; case .mouseUp: "Let go of a mouse button"
                case .moveTo: "Move the mouse to a spot"; case .move: "Move the mouse"; case .path: "Move the mouse along a path"; case .scroll: "Scroll"
                case .button: "Press a controller button"; case .buttonDown: "Hold a controller button"; case .buttonUp: "Let go of a controller button"
                case .stick: "Push a stick"; case .type: "Type text"; case .wait: "Wait"
                }
            }
            /// Steps that take time of their own (a press held, a movement, a wait): `ms` is how long.
            public var timed: Bool { [.key, .click, .move, .button, .stick, .wait].contains(self) }
            public var usesKey: Bool { [.key, .keyDown, .keyUp].contains(self) }
            public var usesMouse: Bool { [.click, .mouseDown, .mouseUp].contains(self) }
            public var usesButton: Bool { [.button, .buttonDown, .buttonUp].contains(self) }
        }
        public var id = UUID().uuidString
        public var kind: Kind
        /// Mac key code.
        public var key: Int?
        public var mouse: PadProfiles.MouseButton?
        /// A controller button, or a trigger (lt, rt: pulled all the way).
        public var button: PadProfiles.Input?
        /// Move: pixels right and down. Stick: −1…1, right and up.
        public var x: Double?, y: Double?
        /// Stick: 0 left, 1 right.
        public var stick: Int?
        /// How long it takes, in milliseconds: a wait, a press held, a movement spread over time.
        public var ms: Int?
        public var text: String?
        /// Scroll: lines, + up.
        public var amount: Int?
        /// Path: the recorded movement, each point a move (pixels right and down) at a time from the step's start.
        public var path: [PathPoint]?
        public struct PathPoint: Codable, Hashable, Sendable {
            public var dx: Int, dy: Int
            /// Milliseconds from the step's start.
            public var ms: Int
            public init(dx: Int, dy: Int, ms: Int) { self.dx = dx; self.dy = dy; self.ms = ms }
        }
        public static let maxPathPoints = 20_000

        public init(_ kind: Kind, key: Int? = nil, mouse: PadProfiles.MouseButton? = nil, button: PadProfiles.Input? = nil,
                    x: Double? = nil, y: Double? = nil, stick: Int? = nil, ms: Int? = nil, text: String? = nil, amount: Int? = nil) {
            self.kind = kind; self.key = key; self.mouse = mouse; self.button = button; self.x = x; self.y = y
            self.stick = stick; self.ms = ms; self.text = text; self.amount = amount
        }

        /// How long it lasts when `ms` isn't set.
        public static func defaultMS(_ k: Kind) -> Int {
            switch k { case .wait: 500; case .key, .click, .button: 50; case .stick: 500; case .move: 0; default: 0 }
        }
        public var duration: Int {
            if kind == .path { return max(0, min(Routine.maxStepMS, path?.last?.ms ?? 0)) }
            return kind.timed ? max(0, min(Routine.maxStepMS, ms ?? Self.defaultMS(kind))) : 0
        }

        /// A short line for the list ("Press E for 50 ms").
        public var summary: String {
            let held = duration > 0 && kind != .wait ? " for \(duration) ms" : ""
            switch kind {
            case .key, .keyDown, .keyUp: return kind.title.replacingOccurrences(of: "a key", with: PadProfiles.keyTitle(key ?? 49)) + (kind == .key ? held : "")
            case .click: return "\((mouse ?? .left).title)\(held)"
            case .mouseDown: return "Hold \((mouse ?? .left).title.lowercased())"
            case .mouseUp: return "Let go of \((mouse ?? .left).title.lowercased())"
            case .moveTo: return "Move the mouse to \(Int(x ?? 0)), \(Int(y ?? 0)) on the screen"
            case .move: return "Move the mouse \(Int(x ?? 0)), \(Int(y ?? 0))" + (duration > 0 ? " over \(duration) ms" : "")
            case .path:
                let pts = path ?? []
                return "Move the mouse along a path: \(pts.reduce(0) { $0 + $1.dx }), \(pts.reduce(0) { $0 + $1.dy }) over \(duration) ms (\(pts.count) moves)"
            case .scroll: let n = amount ?? 1; return "Scroll \(n >= 0 ? "up" : "down") \(abs(n))"
            case .button: return "Press \((button ?? .a).title())\(held)"
            case .buttonDown: return "Hold \((button ?? .a).title())"
            case .buttonUp: return "Let go of \((button ?? .a).title())"
            case .stick: return "Push the \(stick == 1 ? "right" : "left") stick \(Self.direction(x ?? 0, y ?? 1))\(held)"
            case .type: return "Type “\(text ?? "")”"
            case .wait: return "Wait \(duration) ms"
            }
        }
        static func direction(_ x: Double, _ y: Double) -> String {
            if abs(x) < 0.05 && abs(y) < 0.05 { return "to the centre" }
            let a = atan2(x, y) * 180 / .pi
            let names = ["up", "up right", "right", "down right", "down", "down left", "left", "up left"]
            let i = Int(((a + 360 + 22.5).truncatingRemainder(dividingBy: 360)) / 45) % 8
            let m = min(1, (x * x + y * y).squareRoot())
            return names[i] + (m < 0.95 ? " (\(Int((m * 100).rounded()))%)" : "")
        }
    }

    public enum Repeat: String, Codable, CaseIterable, Sendable {
        case once, count, untilStopped
        public var title: String { switch self { case .once: "Once"; case .count: "A number of times"; case .untilStopped: "Until stopped" } }
    }

    public var id = UUID().uuidString
    public var name: String
    public var steps: [Step]
    public var repeatMode: Repeat = .untilStopped
    public var count = 10
    /// Seconds before it starts, to switch to the game (0…10).
    public var startDelay = 3.0
    /// Stops by itself after this many minutes (nil: no limit).
    public var stopAfterMinutes: Double?
    /// A key (Mac key code) that starts and stops it from anywhere (nil: none).
    public var shortcut: Int?
    /// The app it works in (nil: any app, whatever is in front). With one set, it plays only while that app is in
    /// front, pausing while you're elsewhere, and its key works only there.
    public var appBundleID: String?
    public var appName: String?
    public var appPath: String?

    /// Whether an app (its bundle identifier and location) is the one this routine works in. A Windows game's own
    /// program, inside its Nokcandu app, counts as that app.
    public func worksIn(bundleID: String?, path: String?) -> Bool {
        guard appBundleID != nil || appPath != nil else { return true }
        if let id = appBundleID, id == bundleID { return true }
        if let p = appPath, let path, path == p || path.hasPrefix(p.hasSuffix("/") ? p : p + "/") { return true }
        return false
    }

    public init(id: String = UUID().uuidString, name: String, steps: [Step] = []) { self.id = id; self.name = name; self.steps = steps }

    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        id = (try? c.decode(String.self, forKey: .id)) ?? UUID().uuidString
        name = (try? c.decode(String.self, forKey: .name)) ?? "Routine"
        steps = Array(((try? c.decode([Step].self, forKey: .steps)) ?? []).prefix(Self.maxSteps))
        repeatMode = (try? c.decode(Repeat.self, forKey: .repeatMode)) ?? .untilStopped
        count = min(100_000, max(1, (try? c.decode(Int.self, forKey: .count)) ?? 10))
        startDelay = min(10, max(0, (try? c.decode(Double.self, forKey: .startDelay)) ?? 3))
        stopAfterMinutes = (try? c.decodeIfPresent(Double.self, forKey: .stopAfterMinutes)).flatMap { $0.flatMap { $0 > 0 ? min(24 * 60, $0) : nil } }
        shortcut = try? c.decodeIfPresent(Int.self, forKey: .shortcut)
        appBundleID = (try? c.decodeIfPresent(String.self, forKey: .appBundleID)) ?? nil
        appName = (try? c.decodeIfPresent(String.self, forKey: .appName)) ?? nil
        appPath = (try? c.decodeIfPresent(String.self, forKey: .appPath)) ?? nil
    }

    public static let maxSteps = 1000
    public static let maxStepMS = 600_000
    /// A pass never repeats faster than this, so a routine without waits can't flood the game or the Mac.
    public static let shortestPass = 0.05

    // MARK: Playing back

    /// One thing a routine does, at a moment.
    public enum Action: Equatable, Sendable {
        case key(Int, Bool)
        /// Mouse button: 0 left, 1 right, 2 middle, 3 back, 4 forward (the pad engine's order).
        case mouse(Int, Bool)
        case move(Int, Int)
        /// The pointer to a spot on the screen (points from the top left of the main display), where the pointer is
        /// free to go there (not inside a stream or a game holding the mouse).
        case moveTo(Double, Double)
        case scroll(Int)
        /// A controller button (not a trigger).
        case pad(PadProfiles.Input, Bool)
        /// A controller axis in SDL's order and range (0, 1 left stick, 2, 3 right stick, y down, ±32767; 4, 5
        /// triggers 0…32767).
        case axis(Int, Int)
        case text(String)
    }

    /// One pass: what happens when (seconds from the start), and how long the pass lasts.
    public var timeline: (events: [(at: Double, action: Action)], duration: Double) { Self.timeline(steps) }

    public static func timeline(_ steps: [Step]) -> (events: [(at: Double, action: Action)], duration: Double) {
        var out: [(Double, Action)] = []
        var t = 0.0
        for s in steps.prefix(maxSteps) {
            let d = Double(s.duration) / 1000
            switch s.kind {
            case .key: let k = s.key ?? 49; out += [(t, .key(k, true)), (t + d, .key(k, false))]; t += d
            case .keyDown: out.append((t, .key(s.key ?? 49, true)))
            case .keyUp: out.append((t, .key(s.key ?? 49, false)))
            case .click: let b = mouseIndex(s.mouse); out += [(t, .mouse(b, true)), (t + d, .mouse(b, false))]; t += d
            case .mouseDown: out.append((t, .mouse(mouseIndex(s.mouse), true)))
            case .mouseUp: out.append((t, .mouse(mouseIndex(s.mouse), false)))
            case .move:
                let dx = Int((s.x ?? 0).rounded()), dy = Int((s.y ?? 0).rounded())
                // Spread over its time in steps of about 8 ms (whole pixels, nothing lost to rounding).
                let n = d > 0 ? max(1, Int((d / 0.008).rounded())) : 1
                var sx = 0, sy = 0
                for i in 1...n {
                    let nx = dx * i / n, ny = dy * i / n
                    if nx != sx || ny != sy { out.append((t + d * Double(i - 1) / Double(n), .move(nx - sx, ny - sy))) }
                    sx = nx; sy = ny
                }
                t += d
            case .moveTo: out.append((t, .moveTo(s.x ?? 0, s.y ?? 0)))
            case .path:
                for p in (s.path ?? []).prefix(Step.maxPathPoints) where p.dx != 0 || p.dy != 0 {
                    out.append((t + Double(max(0, p.ms)) / 1000, .move(p.dx, p.dy)))
                }
                t += d
            case .scroll: if let a = s.amount, a != 0 { out.append((t, .scroll(a))) }
            case .button, .buttonDown, .buttonUp:
                let b = s.button ?? .a
                let down = s.kind != .buttonUp, up = s.kind != .buttonDown
                if b == .lt || b == .rt {
                    let a = b == .lt ? 4 : 5
                    if down { out.append((t, .axis(a, 32767))) }
                    if up { out.append((t + (s.kind == .button ? d : 0), .axis(a, 0))) }
                } else {
                    if down { out.append((t, .pad(b, true))) }
                    if up { out.append((t + (s.kind == .button ? d : 0), .pad(b, false))) }
                }
                if s.kind == .button { t += d }
            case .stick:
                let base = s.stick == 1 ? 2 : 0
                let x = Int((min(1, max(-1, s.x ?? 0)) * 32767).rounded()), y = Int((-min(1, max(-1, s.y ?? 1)) * 32767).rounded())
                out += [(t, .axis(base, x)), (t, .axis(base + 1, y)), (t + d, .axis(base, 0)), (t + d, .axis(base + 1, 0))]
                t += d
            case .type: if let text = s.text, !text.isEmpty { out.append((t, .text(text))) }
            case .wait: t += d
            }
        }
        // Stable by time: two things at the same moment keep their order.
        let sorted = out.enumerated().sorted { $0.element.0 != $1.element.0 ? $0.element.0 < $1.element.0 : $0.offset < $1.offset }.map(\.element)
        return (sorted.map { (at: $0.0, action: $0.1) }, t)
    }

    static func mouseIndex(_ m: PadProfiles.MouseButton?) -> Int { PadProfiles.MouseButton.allCases.firstIndex(of: m ?? .left) ?? 0 }

    /// How many passes it makes (nil: until stopped).
    public var passes: Int? { switch repeatMode { case .once: 1; case .count: max(1, count); case .untilStopped: nil } }

    // MARK: Recording

    /// What was recorded, as it happened (seconds from the start).
    public struct Recorded: Equatable, Sendable {
        public var at: Double
        public var action: Action
        public init(at: Double, action: Action) { self.at = at; self.action = action }
    }

    /// Turns a recording into steps: waits between things, a key or button pressed and let go as one press with
    /// how long it was held, and mouse movement gathered into one movement per 50 ms or so.
    public static func steps(from recording: [Recorded]) -> [Step] {
        var steps: [Step] = []
        var last = recording.first?.at ?? 0
        func wait(until t: Double) {
            let ms = Int(((t - last) * 1000).rounded())
            if ms >= 5 {
                if let l = steps.last, l.kind == .wait { steps[steps.count - 1].ms = min(maxStepMS, (l.ms ?? 0) + ms) }
                else { steps.append(Step(.wait, ms: min(maxStepMS, ms))) }
            }
            last = t
        }
        var moveStart = 0.0
        for r in recording.sorted(by: { $0.at < $1.at }) {
            // One continuous movement (no pause over 0.15 s, nothing else in between) is one path step, timed as
            // it was recorded.
            if case .move(let dx, let dy) = r.action, let l = steps.last, l.kind == .path, r.at - last < 0.15,
               (l.path?.count ?? 0) < Step.maxPathPoints {
                steps[steps.count - 1].path?.append(.init(dx: dx, dy: dy, ms: Int(((r.at - moveStart) * 1000).rounded())))
                last = r.at
                continue
            }
            wait(until: r.at)
            switch r.action {
            case .key(let k, let down): steps.append(Step(down ? .keyDown : .keyUp, key: k))
            case .mouse(let b, let down):
                let m = PadProfiles.MouseButton.allCases[min(max(0, b), PadProfiles.MouseButton.allCases.count - 1)]
                steps.append(Step(down ? .mouseDown : .mouseUp, mouse: m))
            case .move(let dx, let dy):
                var s = Step(.path); s.path = [.init(dx: dx, dy: dy, ms: 0)]
                steps.append(s); moveStart = r.at
            case .scroll(let n): steps.append(Step(.scroll, amount: n))
            case .moveTo(let x, let y): steps.append(Step(.moveTo, x: x.rounded(), y: y.rounded()))
            case .pad(let i, let down): steps.append(Step(down ? .buttonDown : .buttonUp, button: i))
            case .axis, .text: break
            }
        }
        return Array(joinPresses(steps).prefix(maxSteps))
    }

    /// Runs of mouse movements with short waits between them (under 0.15 s), as earlier recordings made them, joined
    /// into path steps with the same timing.
    public static func joinMovements(_ steps: [Step]) -> [Step] {
        var out: [Step] = []
        var i = 0
        while i < steps.count {
            guard steps[i].kind == .move || steps[i].kind == .path else { out.append(steps[i]); i += 1; continue }
            var points: [Step.PathPoint] = [], t = 0, j = i, lastEnd = i
            while j < steps.count {
                let s = steps[j]
                if s.kind == .move {
                    // Spread as it plays: in steps of about 8 ms.
                    let dx = Int((s.x ?? 0).rounded()), dy = Int((s.y ?? 0).rounded()), d = s.duration
                    let n = d > 0 ? max(1, Int((Double(d) / 8).rounded())) : 1
                    var sx = 0, sy = 0
                    for k in 1...n {
                        let nx = dx * k / n, ny = dy * k / n
                        if nx != sx || ny != sy { points.append(.init(dx: nx - sx, dy: ny - sy, ms: t + d * (k - 1) / n)) }
                        sx = nx; sy = ny
                    }
                    t += d; lastEnd = j; j += 1
                } else if s.kind == .path {
                    for p in s.path ?? [] { points.append(.init(dx: p.dx, dy: p.dy, ms: t + p.ms)) }
                    t += s.duration; lastEnd = j; j += 1
                } else if s.kind == .wait, s.duration < 150, j + 1 < steps.count, [.move, .path].contains(steps[j + 1].kind) {
                    t += s.duration; j += 1
                } else { break }
            }
            var path = Step(.path); path.path = points
            out.append(path)
            i = lastEnd + 1
        }
        return out
    }

    /// Down, a wait of under five seconds, then up of the same key, mouse button or controller button: one press
    /// held that long.
    static func joinPresses(_ steps: [Step]) -> [Step] {
        var out: [Step] = []
        var i = 0
        while i < steps.count {
            let s = steps[i]
            let downKinds: [Step.Kind: (Step.Kind, Step.Kind)] = [.keyDown: (.keyUp, .key), .mouseDown: (.mouseUp, .click), .buttonDown: (.buttonUp, .button)]
            if let (upKind, joined) = downKinds[s.kind] {
                func same(_ o: Step) -> Bool { o.kind == upKind && o.key == s.key && o.mouse == s.mouse && o.button == s.button }
                if i + 1 < steps.count, same(steps[i + 1]) {
                    // Pressed and let go within a few milliseconds: the usual short press, which every app notices.
                    var j = s; j.kind = joined; j.ms = nil; out.append(j); i += 2; continue
                }
                if i + 2 < steps.count, steps[i + 1].kind == .wait, (steps[i + 1].ms ?? 0) < 5000, same(steps[i + 2]) {
                    var j = s; j.kind = joined; j.ms = max(Step.defaultMS(joined) / 2, steps[i + 1].ms ?? 0); out.append(j); i += 3; continue
                }
            }
            out.append(s); i += 1
        }
        return out
    }

    // MARK: Starting points

    public static func blank() -> Routine { Routine(name: "New Routine", steps: [Step(.key, key: 14), Step(.wait, ms: 1000)]) }
    public static func autoClicker() -> Routine {
        var r = Routine(name: "Auto Clicker", steps: [Step(.click, mouse: .left, ms: 30), Step(.wait, ms: 100)])
        r.repeatMode = .untilStopped
        return r
    }
    public static func holdKey() -> Routine {
        var r = Routine(name: "Hold a Key", steps: [Step(.keyDown, key: 13), Step(.wait, ms: 60_000), Step(.keyUp, key: 13)])
        r.repeatMode = .once
        return r
    }
    public static func buttonMasher() -> Routine {
        Routine(name: "Controller Button", steps: [Step(.button, button: .a, ms: 60), Step(.wait, ms: 250)])
    }
}

/// The routines, in one file in Nokcandu's Application Support folder.
public enum RoutineStore {
    public static let limit = 100
    public static var url: URL { NokPaths.support.appendingPathComponent("routines.json") }

    public static func load(from u: URL = url) -> [Routine] {
        guard let data = try? Data(contentsOf: u), let list = try? JSONDecoder().decode([Routine].self, from: data) else { return [] }
        return Array(list.prefix(limit))
    }
    public static func save(_ list: [Routine], to u: URL = url) throws {
        try FileManager.default.createDirectory(at: u.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(Array(list.prefix(limit))).write(to: u, options: .atomic)
    }

    /// The warning shown on the Routines page and before the first run.
    public static let warning = "Use routines where the game allows them. Many online games and services ban automation, auto clickers, macros and unattended play, and can suspend or ban accounts for it. Check each game's rules; you're responsible for how you use routines."
    public static let acceptedKey = "routinesWarningAccepted"
}
