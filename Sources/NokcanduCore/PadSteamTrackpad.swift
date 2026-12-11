import Foundation

public struct PadSteamTrackpadSettings: Codable, Hashable, Sendable {
    public enum Mode: String, Codable, CaseIterable, Sendable {
        case existing, mouse, trackball, directions, stick, velocityStick, dial, absolute, gestures, buttons
        /// The pad moves the pointer itself (rather than acting as mappings or directions).
        public var movesPointer: Bool { self == .mouse || self == .trackball }
        public var title: String { switch self {
        case .directions: "Four directions"
        case .buttons: "Buttons (zones you set)"
        case .stick: "Analog stick"
        case .velocityStick: "Mouse-like stick"
        case .absolute: "Absolute mouse region"
        case .gestures: "Drawn gestures"
        case .dial: "Scroll wheel (circle)"
        case .existing: "Existing mappings"
        case .mouse: "Trackpad mouse"
        case .trackball: "Trackball mouse"
        } }
    }
    public var region: PadMouseRegion?
    /// Mouse-like stick: finger speed (pad widths a second) for full tilt, and whether a flick keeps going
    /// after the finger lifts (eased off by `halfLife`).
    public var velocityFullSpeed: Double?
    public var velocityInertia: Bool?
    /// Directions and edge: a haptic pulse as the finger moves onto a key and as it moves off one (0 none … 1).
    public var keyEnterHaptic: Double?
    public var keyLeaveHaptic: Double?
    /// Mouse-like stick tuning: left/right and up/down sensitivity (1 = as set), the response curve (1 straight;
    /// higher is finer for slow movement), the least tilt once moving (to step past a game's own dead zone), how
    /// long the speed reading is averaged (ms), and how quickly the stick returns to centre when the finger stops (ms).
    public var velocityXScale: Double?
    public var velocityYScale: Double?
    public var velocityCurve: Double?
    /// Mouse-like stick: while the finger is on the pad's edge (Edge size), the stick is held all the way over,
    /// pointing from the pad's centre to the finger, so a camera keeps turning at the rim (nil: off).
    /// The earlier, mouse-like-stick-only form of `edgeMove`: still read when `edgeMove` is unset.
    public var velocityEdgeHold: Bool?
    /// Keep moving at the edge, in every behavior that moves something (trackpad and trackball mouse, mouse-like
    /// stick): while the finger is on the pad's edge, movement keeps going from the pad's centre towards the finger
    /// (nil: as `velocityEdgeHold` says for the mouse-like stick, otherwise off).
    public var edgeMove: Bool?
    /// Trackpad and trackball mouse: how fast the pointer keeps moving at the edge, in pixels a second.
    public var edgeMoveSpeed: Double?
    public static let defaultEdgeMoveSpeed = 1200.0
    /// The edge a pad is given when Keep moving at the edge is turned on with none set.
    public static let defaultEdgeForMoving = 0.15
    /// The behaviors that can keep moving at the edge (the analog stick and four directions already do by nature).
    public var canMoveAtEdge: Bool { mode.movesPointer || mode == .velocityStick }
    /// Whether movement keeps going while the finger is on the edge (an Edge size is needed too).
    public var keepsMovingAtEdge: Bool {
        get { edgeMove ?? (mode == .velocityStick && velocityEdgeHold == true) }
        set { edgeMove = newValue ? true : nil; velocityEdgeHold = nil }
    }
    public var edgeSpeed: Double { edgeMoveSpeed.map { $0.isFinite ? min(20000, max(20, $0)) : Self.defaultEdgeMoveSpeed } ?? Self.defaultEdgeMoveSpeed }
    /// How far the stick is held over at the edge, 0.1…1 (nil: all the way).
    public var velocityEdgeTilt: Double?
    public var edgeTilt: Double { velocityEdgeTilt.map { $0.isFinite ? min(1, max(0.1, $0)) : 1 } ?? 1 }
    public var velocityMinimum: Double?
    public var velocityResponseMS: Double?
    public var velocityReturnMS: Double?
    public var gesturePatterns: [String]?
    public var gestureTolerance: Double?
    public var gestureStroke: Double?
    public var mode: Mode = .existing
    public var sensitivity: Double = 1500
    public var halfLife: Double = 0.16
    public var invertY: Bool = false
    public var sensitivityX: Double?
    public var sensitivityY: Double?
    public var steadiness: Double?
    public var gyroWhileTouched: Bool?
    public var touchFeedback: Double?
    public var movementFeedback: Double?
    public var hapticRate: Double?
    public var hapticFollowsMovement: Bool?
    public var hapticSpacingMS: Double?
    /// Adaptive smoothing, 0…1 (0: raw). Steadies a resting or slow finger and gets out of the way as it speeds up.
    public var smoothing: Double?
    /// Degrees the pad's axes are turned to match the thumb's sweep (Valve's own drivers use 15° inward).
    public var rotation: Double?
    /// Straight flicks: a quick swipe within this many degrees of straight up, down or across goes exactly
    /// straight (0 or nil: off). See `PadSteamTrackpad.straighten`.
    public var straighten: Double?
    /// Acceleration: how much faster than set the pointer goes for a fast finger (1: up to twice as far), rising
    /// smoothly with speed to its full amount at `accelerationSpeed` pad-widths a second (nil or 0: off). Both axes
    /// get the same gain, so the direction never changes. See `PadSteamTrackpad.accelerationGain`.
    public var acceleration: Double?
    public var accelerationSpeed: Double?
    /// How the acceleration builds with speed (1 or nil: the standard smooth rise; above 1 later, leaving more of
    /// your movement as set; below 1 sooner). See `PadSteamTrackpad.accelerationGain`.
    public var accelerationCurve: Double?
    public static let defaultAccelerationSpeed = 3.0
    /// Directional sensitivity: with X and Y sensitivities set differently, which of them follows the direction
    /// of movement (nil: from `matchSideways`, else `.higher`, the default for Steam Controller trackpads). See `PadSteamTrackpad.matchedSensitivity`.
    public var directionalSensitivity: DirectionalSensitivity?
    /// The earlier on/off form of `directionalSensitivity` (November 14–15, 2026): false is `.off`; true or
    /// nil is the default. Kept so a saved choice still reads.
    public var matchSideways: Bool?
    /// Named by axis, as the user reads the X and Y sliders (chosen with the user, November 15, 2026).
    public enum DirectionalSensitivity: String, Codable, CaseIterable, Sendable {
        /// Whichever of X and Y is higher follows the direction, coming down towards the lower one's (the
        /// default): moving that way doesn't magnify sideways wobble, and nothing moves faster than set.
        case higher
        /// X and Y as set, whatever the direction.
        case off
        /// X follows the direction: Y's value moving straight up or down, its own straight across.
        case x
        /// Y follows the direction: X's value moving straight across, its own straight up or down.
        case y
        /// Both follow it: each direction uses its own sensitivity on both axes, so paths keep their shape.
        case both
        public var title: String {
            switch self {
            case .higher: "Highest toward lowest"
            case .off: "Off"
            case .x: "Vary X toward Y"
            case .y: "Vary Y toward X"
            case .both: "Vary both"
            }
        }
    }
    /// The directional sensitivity in effect (unset: `.higher`).
    public var directional: DirectionalSensitivity {
        directionalSensitivity ?? (matchSideways == false ? .off : .higher)
    }
    /// How much of the pad's radius, from the rim inward, counts as its edge (0: no edge). The edge is an
    /// input of its own, held while the finger is there, in every pad behavior.
    public var edge: Double?
    /// Haptic pulses while the finger is on the edge: their strength (0…1; nil: none) and how often (ms).
    public var edgeHaptic: Double?
    public var edgeHapticMS: Double?
    public static let defaultEdgeHapticMS = 120.0
    /// Edge haptics of their own: a single click (a detent) as the finger reaches the edge, and one as it moves
    /// back off it (not when it lifts), 0…1. nil: as "Feel moving onto/off a key" says (where these came from
    /// before the edge had its own); 0: none.
    public var edgeEnterHaptic: Double?
    public var edgeLeaveHaptic: Double?
    public var edgeEnterStrength: Double { Self.strength(edgeEnterHaptic ?? keyEnterHaptic) }
    public var edgeLeaveStrength: Double { Self.strength(edgeLeaveHaptic ?? keyLeaveHaptic) }
    public var edgePulseStrength: Double { Self.strength(edgeHaptic) }
    public var edgePulseSeconds: Double {
        let ms = edgeHapticMS.map { $0.isFinite ? min(2000, max(20, $0)) : Self.defaultEdgeHapticMS } ?? Self.defaultEdgeHapticMS
        return ms / 1000
    }
    static func strength(_ v: Double?) -> Double { v.map { $0.isFinite ? min(1, max(0, $0)) : 0 } ?? 0 }
    /// Four directions: how far from the centre a direction starts (part of the radius).
    public var deadzone: Double?
    public static let defaultDeadzone = 0.25
    /// Zones for taps and clicks, independent of the pad behavior (nil: none).
    public var zoneLayout: PadSteamZoneLayout?
    /// Taps: a touch shorter than this (milliseconds) is a brush, not a tap (nil or 0: any length counts, as before).
    public var shortestTapMS: Double?
    /// Trackpads that report pressure (the 2026 Steam Controller): how firmly, 0…1, a touch must press before its
    /// taps, zones and held touches count (nil or 0: any touch, as before). Pads without pressure ignore it.
    public var pressureNeeded: Double?
    /// Scroll wheel: degrees of circling per scroll step, the other way round, and a haptic tick per step.
    public var dialStep: Double?
    public var dialReverse: Bool?
    public var dialHaptic: Double?
    public static let defaultDialStep = 30.0
    /// None by default: smoothing trades a little delay at slow speeds for steadiness, so it is the player's choice.
    public static let defaultSmoothing = 0.0
    /// The pad's own directions unless you choose an angle. Valve's ±15° made a straight up-and-down swipe
    /// come out partly sideways for at least one player, which felt like the cursor hooking.
    public static func defaultRotation(side: Int) -> Double { 0 }
    /// Pad coordinates (y up), rotated for existing touch mappings and stick delivery too.
    /// Returns unscaled coordinates; callers clamp only at the output boundary.
    public func rotatedPosition(x: Double, y: Double) -> (x: Double, y: Double) {
        guard x.isFinite, y.isFinite else { return (0, 0) }
        guard let degrees = rotation, degrees.isFinite, degrees != 0 else { return (x, y) }
        let r = min(45, max(-45, degrees)) * Double.pi / 180
        return (cos(r) * x - sin(r) * y, sin(r) * x + cos(r) * y)
    }
    /// Existing touch mappings take normalized screen coordinates (y down).
    public func normalizedTouch(x: Float, y: Float) -> (x: Float, y: Float) {
        var p = rotatedPosition(x: Double(x), y: Double(y))
        if let a = touchpadAspect, a.isFinite, a > 0 { p.y /= a }
        return (Float((max(-1, min(1, p.x)) + 1) / 2), Float((1 - max(-1, min(1, p.y))) / 2))
    }
    /// Valve's angle for this pad, offered in the slider's explanation.
    public static func valveRotation(side: Int) -> Double { side == 0 ? -15 : 15 }
    /// A rectangular touchpad (a PlayStation controller's) rather than a round trackpad: its height as a part of
    /// its width. Positions then run −1…1 across and −aspect…aspect up and down (equal steps are equal distances),
    /// and the pad's edge is a band along its sides. Set while the touchpad is read, never saved by the editor.
    public var touchpadAspect: Double?
    /// A PlayStation touchpad as an analog or mouse-like stick: the right stick (true) or the left (nil).
    public var touchpadRightStick: Bool?
    /// How far a position is towards the pad's rim, 0 at the centre and 1 on it: round for a trackpad, a
    /// rectangle for a touchpad.
    public func rimDistance(x: Double, y: Double) -> Double {
        if let a = touchpadAspect, a.isFinite, a > 0 { return max(abs(x), abs(y) / a) }
        return (x * x + y * y).squareRoot()
    }
    public init(mode: Mode = .existing) { self.mode = mode }
}

/// Relative pad motion and time-based momentum; no OS input is posted here.
/// Coordinates are normalized 0...1, y down. Touch cancels inertia immediately.
public struct PadSteamTrackpad {
    /// Whole-pixel movement for games (the remainder is carried to the next report), and the exact movement
    /// of this report for the Mac pointer, which can sit between pixels: rounding every report to whole
    /// pixels turned slow curves into staircases.
    public struct Motion: Equatable {
        public var x: Int = 0, y: Int = 0
        public var fx = 0.0, fy = 0.0
        public init(x: Int = 0, y: Int = 0, fx: Double = 0, fy: Double = 0) { self.x = x; self.y = y; self.fx = fx; self.fy = fy }
        public var isEmpty: Bool { x == 0 && y == 0 && fx == 0 && fy == 0 }
        public static func == (a: Motion, b: Motion) -> Bool { a.x == b.x && a.y == b.y }
    }
    private var down = false
    private var x = 0.0, y = 0.0, sampleTime: Double?, tickTime: Double?, movedTime: Double?
    private var vx = 0.0, vy = 0.0, restX = 0.0, restY = 0.0
    private var steadyX = 0.0, steadyY = 0.0
    private var edgeEntryTime: Double?
    private var velocityHistory: [(time: Double, x: Double, y: Double)] = []
    private var filterX = 0.0, filterY = 0.0, rateX = 0.0, rateY = 0.0, landed = 0.0
    /// The finger's velocity (pad-widths a second, after the pad angle), averaged over a few reports: the
    /// direction a flick is judged by.
    private var flickX = 0.0, flickY = 0.0
    /// The finger's direction for Match sideways sensitivity (pad-widths a second, after the pad angle),
    /// averaged over about 25 ms so a single wobble doesn't change it.
    private var headingX = 0.0, headingY = 0.0
    /// The finger's speed for acceleration (pad-widths a second), averaged over about 10 ms.
    private var accelSpeed = 0.0
    /// The gain for a finger moving at `speed` pad-widths a second: 1 when still, rising along a smoothstep (gentle
    /// at first, so slow aiming is left alone) to 1 + `amount` at `full` and above.
    public static func accelerationGain(speed: Double, amount: Double, full: Double, curve: Double? = nil) -> Double {
        guard amount.isFinite, amount > 0, speed.isFinite, speed > 0 else { return 1 }
        var t = min(1, speed / max(0.1, full.isFinite ? full : defaultAccelerationFull))
        if let c = curve, c.isFinite, c != 1 { t = pow(t, min(4, max(0.25, c))) }
        return 1 + min(4, amount) * t * t * (3 - 2 * t)
    }
    public static let defaultAccelerationFull = PadSteamTrackpadSettings.defaultAccelerationSpeed
    /// The sensitivities (pixels per pad-width) for a finger heading (`vx`, `vy`). The direction's sensitivity
    /// is X's for movement straight across and Y's straight up or down, in proportion to the share of the
    /// movement along each axis (the square of the cosine of the angle). With X at 2,214 and Y at 1,158 (a traced profile,
    /// November 14, 2026), the thumb's sideways wander in an up/down movement was drawn nearly twice as large as
    /// its progress, so up and down zig-zagged while left and right didn't. Only the size of each report's
    /// movement changes, never its timing.
    /// `mode` decides which of them follows the sensitivity of the direction of movement (Y's straight up or
    /// down, X's straight across, in between by the same share): the higher one (coming down to it), X, Y
    /// or both.
    public static func matchedSensitivity(x sx: Double, y sy: Double, vx: Double, vy: Double,
                                          mode: PadSteamTrackpadSettings.DirectionalSensitivity) -> (x: Double, y: Double) {
        let speed2 = vx * vx + vy * vy
        guard mode != .off, sx != sy, speed2 > 0, speed2.isFinite else { return (sx, sy) }
        let alongX = vx * vx / speed2
        let direction = sy + (sx - sy) * alongX
        switch mode {
        case .off: return (sx, sy)
        case .higher: return (min(sx, direction), min(sy, direction))
        case .x: return (direction, sy)
        case .y: return (sx, direction)
        case .both: return (direction, direction)
        }
    }
    /// Straight flicks act on quick swipes only: nothing below `straightenFrom` pad-widths a second, fully
    /// from `straightenFull`. A thumb's quick up or down flick lands several degrees either side of straight
    /// (recorded, November 14, 2026: 63 flicks at about 2 pad-widths a second, 6° off at the median and 13° at
    /// the 90th percentile, though slow movement on the same pad was as straight up and down as across), and a
    /// trackball's momentum then carries the pointer further off than the flick itself did.
    public static let straightenFrom = 0.5, straightenFull = 1.5
    /// How much of the sideways part of this report's movement to keep (1: all of it) for a finger moving at
    /// (`vx`, `vy`) pad-widths a second with Straight flicks set to `cone` degrees. Within half the cone of an
    /// axis the sideways part goes entirely; it returns over the outer half, so a diagonal is never caught.
    /// The movement along the axis is never changed or delayed.
    public static func straighten(vx: Double, vy: Double, cone: Double) -> (keep: Double, vertical: Bool) {
        let vertical = abs(vy) >= abs(vx)
        guard cone.isFinite, cone > 0, vx.isFinite, vy.isFinite else { return (1, vertical) }
        let c = min(40, cone), speed = (vx * vx + vy * vy).squareRoot()
        let engaged = min(1, max(0, (speed - straightenFrom) / (straightenFull - straightenFrom)))
        guard engaged > 0 else { return (1, vertical) }
        let off = atan2(min(abs(vx), abs(vy)), max(abs(vx), abs(vy))) * 180 / Double.pi
        let pull = off <= c / 2 ? 1 : off >= c ? 0 : (c - off) / (c / 2)
        return (1 - engaged * pull, vertical)
    }
    /// Where the finger landed, and whether it has since clearly started to move.
    private var landX = 0.0, landY = 0.0, released = false
    /// The hold in force is the one from the finger landing (true), or a rest in the middle of a touch.
    private var landing = true
    /// The reading the pointer had followed up to when a rest began.
    private var heldX = 0.0, heldY = 0.0
    /// The pad's noise under a resting finger only (the scatter while it is held still), kept from touch to
    /// touch. `noiseLevel` also rises while the finger moves, because a curve or a change of speed scatters
    /// around a straight line too; what counts as resting must not depend on how the finger just moved.
    public private(set) var restNoise = 0.0
    /// A rest in the middle of a touch, on a quiet pad: the finger is resting below `restSpeedFloor`
    /// pad-widths a second and moving again once `restDistance` from where it rested; a noisy pad needs
    /// `restSpeedPerNoise` and `noiseMultiple` times its resting noise, up to the old fixed values
    /// (`restSpeed`, `clearMoveCap`). The fixed values were set on a pad whose readings wandered ±0.7 % under a
    /// still thumb. On a quiet one (resting scatter 0.0003–0.0006, traced November 14, 2026) they held the
    /// pointer at every slow-down and change of direction: ten times in 31 seconds of ordinary movement, for
    /// 30–136 ms each, and what the finger moved meanwhile (0.009–0.04 of the pad, 10–90 px) was dropped.
    public static let restSpeedFloor = 0.008, restSpeedPerNoise = 12.0, restDistance = 0.002
    private var slowSince: Double?
    /// The latest positions, for the finger's average drift: sensor noise averages out, movement doesn't.
    private var recent: [(t: Double, x: Double, y: Double)] = []
    /// The pad's own noise: the scatter of its readings around the finger's path, averaged over about a fifth of
    /// a second; while the finger moves it rises five times slower, because a curving swipe also scatters
    /// around a straight line for a moment. Kept from touch to touch.
    public private(set) var noiseLevel = 0.0
    /// Noise filtering while the finger moves. A recorded Steam Controller pad (November 2026) scattered
    /// 0.002–0.003 of the pad per axis, moving or still, haptics or not, nearly white: 6–8 px of cursor jitter
    /// on every report. Below `quietNoise` nothing is filtered (the movement stays exactly raw); from
    /// `noisyNoise` up the filter is fully on: a low-pass at `noiseCutoff` Hz that opens by `noiseOpening` Hz
    /// for each pad-width per second of finger speed, so a slow finger trails by a pixel or two and a swipe by
    /// about a millisecond. The speed that opens it is counted beyond what the noise alone reads as
    /// (`noiseSpeed` × the noise level), or the noise would open the filter by itself.
    public static let quietNoise = 0.0008, noisyNoise = 0.002
    public static let noiseCutoff = 4.0, noiseOpening = 80.0, noiseSpeed = 60.0
    /// A finger settling onto the pad (or the pad's touch pulse) reads as a little movement: nothing moves
    /// until the finger has gone this far from where it landed, or this long has passed.
    public static let landingDistance = 0.008
    /// Below this speed (part of the pad per second, of the finger's average position) for `restTime`, the
    /// finger is resting: the pointer holds still until it clearly moves again. A slow, deliberate aim is several
    /// times faster.
    public static let restSpeed = 0.05, restTime = 0.08
    /// The averaging window. A recorded Steam Controller pad wandered ±0.7 % of its width on every report under
    /// a still thumb (November 2026), so an instant speed never fell below `restSpeed`; averages over 80 ms do.
    public static let restWindow = 0.08
    /// A reading this far from where the finger rests, in multiples of the pad's current noise (its spread
    /// under the resting finger), is movement on that same report. On a quiet pad that is under
    /// `landingDistance`, so nothing waits; a noisy one (a recorded thumb spread 0.003–0.0045 with single
    /// readings up to 0.014 out) needs a clearer move. Capped so a very noisy pad still responds.
    public static let noiseMultiple = 5.0, clearMoveCap = 0.03
    /// RMS distance of the samples from their least-squares straight line in time (0 with fewer than five).
    static func scatter(_ w: [(t: Double, x: Double, y: Double)]) -> Double {
        guard w.count >= 5 else { return 0 }
        let n = Double(w.count), mt = w.map(\.t).reduce(0, +) / n
        let mx = w.map(\.x).reduce(0, +) / n, my = w.map(\.y).reduce(0, +) / n
        let tt = w.map { ($0.t - mt) * ($0.t - mt) }.reduce(0, +)
        let sx = tt > 0 ? w.map { ($0.t - mt) * ($0.x - mx) }.reduce(0, +) / tt : 0
        let sy = tt > 0 ? w.map { ($0.t - mt) * ($0.y - my) }.reduce(0, +) / tt : 0
        let r = w.map { p -> Double in
            let ex = p.x - (mx + sx * (p.t - mt)), ey = p.y - (my + sy * (p.t - mt)); return ex * ex + ey * ey
        }.reduce(0, +) / n
        return r.squareRoot()
    }
    /// The pad's noise by itself: from how much each reading departs from the midpoint of its neighbours, which
    /// steady movement in any direction leaves at zero (the scatter around a straight line counts a finger that
    /// is turning or changing speed as noise). On the same scale as `scatter` for plain noise; 0 with fewer than five.
    static func jitter(_ w: [(t: Double, x: Double, y: Double)]) -> Double {
        guard w.count >= 5 else { return 0 }
        var sum = 0.0
        for i in 1..<(w.count - 1) {
            let ex = w[i + 1].x - 2 * w[i].x + w[i - 1].x, ey = w[i + 1].y - 2 * w[i].y + w[i - 1].y
            sum += ex * ex + ey * ey
        }
        return (sum / Double(w.count - 2) / 6).squareRoot()
    }
    static func clearMove(noise: Double) -> Double { min(clearMoveCap, max(landingDistance, noiseMultiple * noise)) }
    /// The average position over the last window, and its speed against the window before (nil: too little yet).
    private func drift(now: Double) -> (x: Double, y: Double, speed: Double?)? {
        let a = recent.filter { $0.t > now - Self.restWindow }, b = recent.filter { $0.t <= now - Self.restWindow && $0.t > now - 2 * Self.restWindow }
        guard !a.isEmpty else { return nil }
        func mean(_ s: [(t: Double, x: Double, y: Double)]) -> (t: Double, x: Double, y: Double) {
            let n = Double(s.count); return (s.map(\.t).reduce(0, +) / n, s.map(\.x).reduce(0, +) / n, s.map(\.y).reduce(0, +) / n)
        }
        let ma = mean(a)
        guard b.count >= 3, a.count >= 3 else { return (ma.x, ma.y, nil) }
        let mb = mean(b), dt = max(0.01, ma.t - mb.t)
        return (ma.x, ma.y, ((ma.x - mb.x) * (ma.x - mb.x) + (ma.y - mb.y) * (ma.y - mb.y)).squareRoot() / dt)
    }
    public init() {}
    /// Forgets the touch; the pad's noise level is the pad's, and stays.
    public mutating func reset() { let noise = noiseLevel, rest = restNoise; self = Self(); noiseLevel = noise; restNoise = rest }
    private mutating func motion(_ x: Double, _ y: Double) -> Motion {
        restX += x; restY += y
        let result = Motion(x: Int(restX), y: Int(restY), fx: x.isFinite ? x : 0, fy: y.isFinite ? y : 0)
        restX -= Double(result.x); restY -= Double(result.y)
        return result
    }
    private static func steady(_ delta: Double, amount: Double, remainder: inout Double) -> Double {
        guard amount > 0 else { remainder = 0; return delta }
        remainder += delta
        guard abs(remainder) > amount else { return 0 }
        let movement = remainder - (remainder > 0 ? amount : -amount)
        remainder -= movement
        return movement
    }
    public mutating func touch(down next: Bool, x nextX: Double, y nextY: Double, at now: Double, settings: PadSteamTrackpadSettings) -> Motion {
        guard settings.mode.movesPointer, now.isFinite, nextX.isFinite, nextY.isFinite else { reset(); return Motion() }
        guard sampleTime == nil || now >= sampleTime! else { reset(); return Motion() }
        let px = min(1,max(0,nextX)), py = min(1,max(0,nextY))
        func speed(_ value: Double) -> Double { value.isFinite ? min(10000,max(100,value)) : 1500 }
        let wasDown = down
        defer { down = next; x = px; y = py; sampleTime = now; if next || wasDown { tickTime = now } }
        if next && !down {
            vx = 0; vy = 0; restX = 0; restY = 0; movedTime = nil; steadyX = 0; steadyY = 0; edgeEntryTime = nil; velocityHistory = []
            filterX = px; filterY = py; rateX = 0; rateY = 0; landed = now; flickX = 0; flickY = 0; headingX = 0; headingY = 0; accelSpeed = 0
            landX = px; landY = py; released = false; landing = true; slowSince = nil; recent = [(now, px, py)]
            return Motion()
        }
        if !next {
            if wasDown {
                if settings.mode != .trackball || movedTime == nil || now - movedTime! > 0.05 { vx = 0; vy = 0 }
                else {
                    // Lift can roll the fingertip along the pad edge before the
                    // touch bit clears. Do not launch momentum from that last spike.
                    // At a physical edge, the main coordinate can saturate while
                    // a rolling fingertip continues sideways for longer than 18 ms.
                    // For a short edge dwell, launch from the approach, not that roll.
                    let edgeEnd = edgeEntryTime.flatMap { now - $0 <= 0.12 ? $0 - 0.001 : nil }
                    let end = edgeEnd ?? now - 0.018
                    var samples = velocityHistory.filter { $0.time >= end - 0.08 && $0.time <= end }
                    if samples.count < 2 && edgeEnd == nil { samples = velocityHistory.count >= 3 ? Array(velocityHistory.dropLast()) : velocityHistory }
                    if !samples.isEmpty {
                        func median(_ values: [Double]) -> Double { let v = values.sorted(); return v.count % 2 == 0 ? (v[v.count/2-1] + v[v.count/2])/2 : v[v.count/2] }
                        vx = median(samples.map(\.x)); vy = median(samples.map(\.y))
                    }
                }
            }
            return Motion()
        }
        guard let previous = sampleTime, now - previous > 0, now - previous <= 0.1 else { vx = 0; vy = 0; velocityHistory = []; return Motion() }
        func edge(_ x: Double, _ y: Double) -> Bool { x < 0.02 || x > 0.98 || y < 0.02 || y > 0.98 }
        if edge(px,py) {
            if !edge(x,y) { edgeEntryTime = now }
        } else { edgeEntryTime = nil }
        // A resting thumb wobbles a little (and so does the pad under a haptic pulse). Hold the pointer still
        // while the finger rests — when it lands and whenever it comes to rest again — until it has clearly
        // moved; it then starts from where the finger is, so the wobble is never replayed. (A time limit on
        // this let a resting thumb's wobble move the pointer and buzz the movement haptics.)
        // Judged on the finger's average position, so the pad's own noise doesn't count as movement. (The
        // trackball also waited for its momentum to settle, which noise kept from ever happening: the cursor
        // jiggled and the movement haptics buzzed, shaking the pad further.)
        recent.append((now, px, py))
        if recent.count > 64 || (recent.first.map { $0.t < now - 2 * Self.restWindow - 0.02 } ?? false) {
            recent.removeAll { $0.t < now - 2 * Self.restWindow - 0.02 }
            if recent.count > 64 { recent.removeFirst(recent.count - 64) }
        }
        var fromX = x, fromY = y
        let average = drift(now: now)
        let window = recent.filter { $0.t > now - Self.restWindow }
        let noise = Self.scatter(window)
        if window.count >= 5 { noiseLevel += (noise < noiseLevel || !released ? 0.05 : 0.01) * (noise - noiseLevel) }
        // Learned whenever the finger is still or slow, held or not (a slow finger's path is straight enough over
        // 80 ms that the scatter around it is the pad's own): a noisy pad never comes to rest by the quiet
        // pad's measure, so it could not be learned from rests alone.
        if window.count >= 5, let speed = average?.speed, speed < Self.restSpeed {
            let own = Self.jitter(window)
            restNoise += (own > restNoise ? 0.1 : 0.03) * (own - restNoise)
        }
        let restBelow = min(Self.restSpeed, max(Self.restSpeedFloor, Self.restSpeedPerNoise * restNoise))
        if released {
            if let speed = average?.speed, speed < restBelow {
                if slowSince == nil { slowSince = now }
                if now - slowSince! >= Self.restTime, let average {
                    released = false; landing = false; landX = average.x; landY = average.y; vx = 0; vy = 0
                    heldX = filterX; heldY = filterY
                }
            } else { slowSince = nil }
        }
        if !released {
            // The last few reports' average: enough to keep the noise inside the landing distance, short enough
            // that a thumb starting to move gets going within a report or two.
            // The pad's noise now: the scatter of the last window's readings around the finger's straight-line
            // path, so a finger starting to move doesn't count as noise (only jitter does).
            // One reading clearly beyond the noise starts the cursor on that same report (on a quiet pad, the
            // same distance as before: no added latency). A slow start the size of the noise is told apart by
            // the last few reports' average.
            let rawAway = ((px - landX) * (px - landX) + (py - landY) * (py - landY)).squareRoot()
            let last = recent.suffix(4), n = Double(last.count)
            let ax = last.map(\.x).reduce(0, +) / n, ay = last.map(\.y).reduce(0, +) / n
            let away = ((ax - landX) * (ax - landX) + (ay - landY) * (ay - landY)).squareRoot()
            // Landing: a settling finger and the touch pulse read as movement, so the fixed landing distance
            // stands. A rest mid-touch has only the pad's resting noise to stay clear of.
            let floor = landing ? Self.landingDistance : Self.restDistance
            let clear = landing ? Self.clearMove(noise: noise) : min(Self.clearMoveCap, max(floor, Self.noiseMultiple * restNoise))
            if rawAway < clear && (clear <= floor || away < max(floor, clear * 0.75)) {
                filterX = px; filterY = py; rateX = 0; rateY = 0
                return Motion()
            }
            released = true; slowSince = nil
            if landing { landing = false; filterX = x; filterY = y }
            else {
                // Out of a rest the pointer goes on from the reading it last followed: what the finger has
                // moved since is movement, not wobble (it is beyond the pad's noise), and dropping it left
                // the pointer short at every slow-down.
                fromX = heldX; fromY = heldY; filterX = heldX; filterY = heldY
            }
        }
        // Steadiness is a per-axis dead band. With Smoothing on as well it caught most small reports, so the
        // pointer stalled mid-swipe and one axis froze then jumped (a recorded session: 32 ms stalls, a
        // sideways hook on vertical swipes). Smoothing replaces it; steadiness applies only without it.
        let requested = (settings.smoothing ?? 0) > 0 ? 0 : (settings.steadiness ?? 0)
        let steadiness = requested.isFinite ? min(5,max(0,requested)) : 0
        var moveX = px - fromX, moveY = py - fromY
        let strength = settings.smoothing.map { $0.isFinite ? min(1,max(0,$0)) : 0 } ?? 0
        let amount = min(1, max(0, (noiseLevel - Self.quietNoise) / (Self.noisyNoise - Self.quietNoise)))
        if strength > 0 || amount > 0 {
            // A filter whose cutoff rises with finger speed: sensor noise under a resting or slow finger is
            // held back, while a deliberate movement passes with a millisecond or two of lag. Unlike a dead
            // band it never has to be "pushed through" when the finger changes direction, and unlike a
            // straight-line prediction it never runs past a finger that stops.
            let dt = max(0.0005, now - previous)
            func blend(_ cutoff: Double) -> Double { let tau = 1 / (2 * Double.pi * cutoff); return dt / (dt + tau) }
            let rateBlend = blend(15)
            rateX += rateBlend * ((px - x) / dt - rateX); rateY += rateBlend * ((py - y) / dt - rateY)
            // The finger's speed beyond what the pad's noise alone reads as (nothing on a quiet pad).
            let fingerSpeed = max(0, (rateX * rateX + rateY * rateY).squareRoot() - Self.noiseSpeed * noiseLevel)
            // The Smoothing setting, and the pad's own noise whatever the setting: the stronger of the two.
            var a = strength > 0 ? blend(25 * pow(0.1, strength) + 80 * fingerSpeed) : 1
            if amount > 0 { a = min(a, 1 - amount * (1 - blend(Self.noiseCutoff + Self.noiseOpening * fingerSpeed))) }
            let nextX = a >= 1 ? px : filterX + a * (px - filterX), nextY = a >= 1 ? py : filterY + a * (py - filterY)
            // The contact patch grows for a moment as a finger lands, which shifts its centre: ease in.
            let settle = strength > 0 ? min(1, max(0, (now - landed) / 0.03)) : 1
            moveX = (nextX - filterX) * settle; moveY = (nextY - filterY) * settle
            filterX = nextX; filterY = nextY
        } else { filterX = px; filterY = py; rateX = 0; rateY = 0 }
        if let degrees = settings.rotation, degrees.isFinite, degrees != 0 {
            // Screen coordinates (y down): a positive angle turns the pad's axes the way Valve does for the right pad.
            let r = min(45,max(-45,degrees)) * Double.pi / 180, c = cos(r), sn = sin(r)
            (moveX, moveY) = (c * moveX + sn * moveY, -sn * moveX + c * moveY)
        }
        if let cone = settings.straighten, cone.isFinite, cone > 0 {
            // Judged on the direction over the last few reports (about 10 ms of averaging), so one noisy report
            // doesn't flip it; only the sideways part of the movement is scaled, with nothing held back.
            let dt = max(0.0005, now - previous), blend = dt / (dt + 1 / (2 * Double.pi * 15))
            flickX += blend * (moveX / dt - flickX); flickY += blend * (moveY / dt - flickY)
            // The averaged direction trails a sharp turn by a report or two, and what was "sideways" a moment
            // ago is then the movement itself (which stopped the pointer on a quick change of direction): this
            // report's own direction has to agree, or it passes whole.
            let s = Self.straighten(vx: flickX, vy: flickY, cone: cone), own = Self.straighten(vx: moveX / dt, vy: moveY / dt, cone: cone)
            let keep = own.vertical == s.vertical ? max(s.keep, own.keep) : 1
            if s.vertical { moveX *= keep } else { moveY *= keep }
        }
        var sensitivityX = speed(settings.sensitivityX ?? settings.sensitivity), sensitivityY = speed(settings.sensitivityY ?? settings.sensitivity)
        if settings.directional != .off, sensitivityX != sensitivityY {
            let dt = max(0.0005, now - previous), blend = dt / (dt + 1 / (2 * Double.pi * 6))
            headingX += blend * (moveX / dt - headingX); headingY += blend * (moveY / dt - headingY)
            (sensitivityX, sensitivityY) = Self.matchedSensitivity(x: sensitivityX, y: sensitivityY, vx: headingX, vy: headingY, mode: settings.directional)
        }
        if let amount = settings.acceleration, amount.isFinite, amount > 0 {
            // Only the size of this report's movement is scaled; the speed it's judged on is averaged over a few
            // reports so one noisy report doesn't jolt it, and nothing is held back.
            let dt = max(0.0005, now - previous), blend = dt / (dt + 1 / (2 * Double.pi * 15))
            accelSpeed += blend * ((moveX * moveX + moveY * moveY).squareRoot() / dt - accelSpeed)
            let gain = Self.accelerationGain(speed: accelSpeed, amount: amount, full: settings.accelerationSpeed ?? PadSteamTrackpadSettings.defaultAccelerationSpeed, curve: settings.accelerationCurve)
            sensitivityX *= gain; sensitivityY *= gain
        }
        let dx = Self.steady(moveX * sensitivityX, amount:steadiness, remainder:&steadyX)
        let dy = Self.steady(moveY * sensitivityY * (settings.invertY ? -1 : 1), amount:steadiness, remainder:&steadyY)
        if abs(dx) + abs(dy) > 0.01 {
            let dt = max(0.001,now - previous)
            vx = min(20000,max(-20000,dx / dt)); vy = min(20000,max(-20000,dy / dt)); movedTime = now
            velocityHistory.append((now,vx,vy))
            velocityHistory = Array(velocityHistory.filter { $0.time >= now - 0.2 }.suffix(32))
        } else if let movedTime, now - movedTime > 0.05 { vx = 0; vy = 0 }
        return motion(dx,dy)
    }
    public mutating func tick(at now: Double, settings: PadSteamTrackpadSettings) -> Motion {
        guard now.isFinite else { reset(); return Motion() }
        defer { tickTime = now }
        guard !down, settings.mode == .trackball, let previous = tickTime else { return Motion() }
        let dt = now - previous
        guard dt >= 0, dt <= 0.1 else { reset(); return Motion() }
        let halfLife = settings.halfLife.isFinite ? min(1,max(0.02,settings.halfLife)) : 0.16
        let decay = log(2) / halfLife, factor = exp(-decay * dt)
        let dx = vx * (1 - factor) / decay, dy = vy * (1 - factor) / decay
        vx *= factor; vy *= factor
        if abs(vx) + abs(vy) < 0.5 { vx = 0; vy = 0 }
        return motion(dx,dy)
    }
}

extension PadProfiles {
    /// A layer's own pad settings (the last profile in the stack that gives that layer some), if any.
    public static func layerSteamTrackpad(_ side: Int, layer: String, profile: Profile, all: [Profile]) -> PadSteamTrackpadSettings? {
        stack(profile, all: all).compactMap { q in
            q.layers.dropFirst().first { $0.name.caseInsensitiveCompare(layer) == .orderedSame }.flatMap { side == 0 ? $0.steamLeftTrackpad : $0.steamRightTrackpad }
        }.last
    }
    /// The pad's settings as they apply: in `layer` (nil or unknown: the base layer) with routing and the
    /// recommended defaults filled in.
    public static func steamTrackpad(_ side: Int, profile: Profile, all: [Profile], layer: String? = nil) -> PadSteamTrackpadSettings {
        var settings = layer.flatMap { layerSteamTrackpad(side, layer: $0, profile: profile, all: all) }
            ?? (side == 0 ? top(profile, all: all, \.steamLeftTrackpad) : top(profile, all: all, \.steamRightTrackpad)) ?? PadSteamTrackpadSettings()
        let routing = top(profile, all: all, \.routingMode) ?? .legacy
        let key = side == 0 ? "touch" : "rstick"
        let route = stack(profile, all: all).compactMap { $0.controlRoutes?[key] }.last
        if routing == .native || (routing == .selective && (route == .native || route == .disabled)) { settings.mode = .existing }
        // Unset means the defaults: no smoothing, the pad's own directions.
        if settings.smoothing == nil { settings.smoothing = PadSteamTrackpadSettings.defaultSmoothing }
        if settings.rotation == nil { settings.rotation = PadSteamTrackpadSettings.defaultRotation(side: side) }
        return settings
    }
}

/// Which of a pad's direction and edge inputs are held for a finger position. No output is made here.
/// Coordinates are the pad's own −1…1 with y up; the pad angle is applied first, as for pointer movement.
public struct PadSteamPadZones {
    public private(set) var held: Set<PadProfiles.Input> = []
    public init() {}
    public mutating func reset() { held = [] }
    public static func edgeSize(_ settings: PadSteamTrackpadSettings) -> Double {
        guard let e = settings.edge, e.isFinite else { return 0 }
        return e < 0.02 ? 0 : min(0.6, e)
    }
    public static func deadzone(_ settings: PadSteamTrackpadSettings) -> Double {
        let d = settings.deadzone ?? PadSteamTrackpadSettings.defaultDeadzone
        return d.isFinite ? min(0.8, max(0.05, d)) : PadSteamTrackpadSettings.defaultDeadzone
    }
    /// Returns the inputs now held. A little stickiness at each boundary keeps a finger resting on one from chattering.
    @discardableResult
    public mutating func update(side: Int, down: Bool, x: Double, y: Double, settings: PadSteamTrackpadSettings) -> Set<PadProfiles.Input> {
        guard down, x.isFinite, y.isFinite else { held = []; return held }
        var px = x, py = y
        if let degrees = settings.rotation, degrees.isFinite, degrees != 0 {
            let r = min(45,max(-45,degrees)) * Double.pi / 180
            (px, py) = (cos(r) * x - sin(r) * y, sin(r) * x + cos(r) * y)
        }
        let radius = min(1, settings.rimDistance(x: px, y: py))
        var next: Set<PadProfiles.Input> = []
        let edgeInput = PadProfiles.Input.padEdge(side), edge = Self.edgeSize(settings)
        if edge > 0, radius >= 1 - edge - (held.contains(edgeInput) ? 0.04 : 0) { next.insert(edgeInput) }
        if settings.mode == .buttons, let layout = settings.zoneLayout, let z = layout.zone(x: x, y: y, rotation: settings.rotation) {
            // Buttons: the zone under the finger is held while it's there (a key, a mouse button, anything set).
            next.insert(PadProfiles.Input.padZoneTap(side, z))
        }
        if settings.mode == .directions {
            let d = PadProfiles.Input.padDirections(side), dead = Self.deadzone(settings)
            let moving = !held.isDisjoint(with: d)
            if radius >= dead - (moving ? 0.05 : 0) {
                // Eight ways: a direction covers 135°, so neighbours overlap on the diagonals.
                let a = atan2(py, px) * 180 / Double.pi
                func within(_ centre: Double, _ input: PadProfiles.Input) -> Bool {
                    var off = abs(a - centre); if off > 180 { off = 360 - off }
                    return off <= 67.5 + (held.contains(input) ? 4 : 0)
                }
                if within(90, d[0]) { next.insert(d[0]) }
                if within(-90, d[1]) { next.insert(d[1]) }
                if within(180, d[2]) { next.insert(d[2]) }
                if within(0, d[3]) { next.insert(d[3]) }
            }
        }
        held = next
        return held
    }
}

/// A trackpad as an analog stick: the pad's angle and a centre dead zone applied, then full push a little
/// before the rim so the whole stick range is reachable. Coordinates are the pad's own −1…1, y up.
public enum PadSteamPadStick {
    public static let defaultDeadzone = 0.08
    public static func deadzone(_ settings: PadSteamTrackpadSettings) -> Double {
        let d = settings.deadzone ?? defaultDeadzone
        return d.isFinite ? min(0.6, max(0, d)) : defaultDeadzone
    }
    public static func vector(x: Double, y: Double, settings: PadSteamTrackpadSettings) -> (x: Double, y: Double) {
        guard x.isFinite, y.isFinite else { return (0, 0) }
        var px = x, py = y
        if let degrees = settings.rotation, degrees.isFinite, degrees != 0 {
            let r = min(45,max(-45,degrees)) * Double.pi / 180
            (px, py) = (cos(r) * x - sin(r) * y, sin(r) * x + cos(r) * y)
        }
        // How far out (round, or towards the sides of a rectangular touchpad) sets the push; the direction is the finger's.
        let m = settings.rimDistance(x: px, y: py), dead = deadzone(settings), full = 0.9
        let length = (px * px + py * py).squareRoot()
        guard m > dead, length > 0 else { return (0, 0) }
        let scaled = min(1, (m - dead) / max(0.05, full - dead))
        return (px / length * scaled, py / length * scaled)
    }
}

/// A quick touch: down and up again within a fifth of a second without moving far. The tap is then held
/// for a moment so a key or click it sends has time to register; a second tap soon after is a double tap.
public struct PadSteamTap {
    private var start: Double?, moved = 0.0
    /// Where the latest touch began (the pad's −1…1, y up): a tap counts in the zone it started in.
    public private(set) var startX = 0.0, startY = 0.0
    public private(set) var releaseAt: Double?
    public init() {}
    public mutating func reset() { self = Self() }
    public enum Change: Equatable { case none, press, release }
    /// A touch kept still on a zone holds it: pressed once the touch has outlasted a tap, let go when the finger
    /// lifts (so a zone set to a key held down holds it, as a click would).
    public private(set) var holding = false
    /// `holdAfter`: whether, and after how long (seconds), a touch that stays still is held (nil: taps only).
    /// `shortest`: a touch shorter than this (seconds) is a brush, not a tap.
    public mutating func update(down: Bool, x: Double, y: Double, at now: Double, holdAfter: ((Double, Double) -> Double?)? = nil,
                                shortest: Double = 0) -> Change {
        if let r = releaseAt, now >= r || now < r - 1 { releaseAt = nil; return .release }
        if down {
            if start == nil { start = now; startX = x; startY = y; moved = 0 }
            else if x.isFinite, y.isFinite { moved = max(moved, ((x - startX) * (x - startX) + (y - startY) * (y - startY)).squareRoot()) }
            if !holding, releaseAt == nil, let s = start, moved < 0.15, let after = holdAfter?(startX, startY), now - s >= after {
                holding = true; return .press
            }
            return .none
        }
        if holding { holding = false; start = nil; return .release }
        guard let s = start else { return .none }
        start = nil
        if releaseAt == nil, now - s >= 0, now - s >= shortest, now - s <= 0.2, moved < 0.15 { releaseAt = now + 0.05; return .press }
        return .none
    }
    /// Lets a held tap go once its moment has passed, between reports.
    public mutating func tick(at now: Double) -> Bool {
        guard let r = releaseAt, now >= r || now < r - 1 else { return false }
        releaseAt = nil; return true
    }
}

/// Haptic pulses while a pad's edge is held: one as the finger reaches the edge, then one every `every` seconds
/// until it leaves. Pure: the caller sends the pulse when this says so (on each report and between reports).
public struct PadEdgePulse {
    private var next: Double?
    public init() {}
    public mutating func reset() { next = nil }
    public mutating func update(held: Bool, at now: Double, every: Double) -> Bool {
        guard held, every.isFinite, every > 0 else { next = nil; return false }
        guard let n = next else { next = now + every; return true }
        guard now >= n else { return false }
        // Keep the rhythm, but don't fire a burst to catch up after a gap in reports.
        next = now - n > every ? now + every : n + every
        return true
    }
}

/// Every edge haptic for one pad: a click (detent) as the finger reaches the edge, a click as it moves back off
/// (not when it lifts), and pulses while it stays there. Pure: the caller sends what this says is due, on each
/// report and between reports, and calls `missed` when a send didn't go (a wireless receiver still busy) so a
/// click is tried again for a moment rather than lost.
public struct PadEdgeFeel: Sendable {
    private var wasHeld = false
    private var nextPulse: Double?
    private var pending: (strength: Double, until: Double)?
    public init() {}
    public mutating func reset() { self = Self() }
    /// The strength (0…1) to send now; 0 for none.
    public mutating func update(held: Bool, touching: Bool, at now: Double, settings s: PadSteamTrackpadSettings) -> Double {
        guard now.isFinite else { reset(); return 0 }
        var due = 0.0
        let enter = s.edgeEnterStrength, pulse = s.edgePulseStrength, every = s.edgePulseSeconds
        if held, !wasHeld {
            due = enter
            // With a click of its own on arrival, the pulses start one interval later; otherwise the first pulse
            // marks the arrival (as edge pulses always did).
            nextPulse = pulse > 0 ? (enter > 0 ? now + every : now) : nil
        }
        if !held, wasHeld, touching { due = max(due, s.edgeLeaveStrength) }
        if held, pulse > 0 {
            if let n = nextPulse {
                if now >= n {
                    due = max(due, pulse)
                    // Keep the rhythm, but don't fire a burst to catch up after a gap in reports.
                    nextPulse = now - n > every ? now + every : n + every
                }
            } else { nextPulse = now + every }     // pulses turned on while already on the edge
        } else { nextPulse = nil }
        wasHeld = held
        if due > 0 { pending = nil }
        else if let p = pending {
            pending = nil
            if now <= p.until { due = p.strength }
        }
        return due
    }
    /// A click that couldn't be sent: tried again on the next report or tick, for up to 40 ms.
    public mutating func missed(_ strength: Double, at now: Double) {
        guard strength > 0, now.isFinite, pending == nil else { return }
        pending = (strength, now + 0.04)
    }
}

/// Keep moving at the edge, for the trackpad and trackball mouse: while the finger is on the pad's edge, the
/// pointer keeps moving from the pad's centre towards the finger at the set speed. Time-based, so reports and the
/// 4 ms timer can both call it without adding or losing movement; whole pixels for games, the remainder carried.
public struct PadEdgeGlide: Sendable {
    public private(set) var onEdge = false
    private var last: Double?
    private var dirX = 0.0, dirY = 0.0
    private var carryX = 0.0, carryY = 0.0
    public init() {}
    public mutating func reset() { self = Self() }
    /// A report: pad position −1…1 (y up), as the controller gives it.
    public mutating func touch(down: Bool, x: Double, y: Double, at now: Double, settings s: PadSteamTrackpadSettings) -> PadSteamTrackpad.Motion {
        let edge = s.canMoveAtEdge && s.mode.movesPointer && s.keepsMovingAtEdge ? PadSteamPadZones.edgeSize(s) : 0
        guard down, edge > 0, now.isFinite, x.isFinite, y.isFinite else { reset(); return .init() }
        let p = s.rotatedPosition(x: x, y: y), m = s.rimDistance(x: p.x, y: p.y)
        // As the edge input decides it, with the same little stickiness so a finger on the line doesn't flicker.
        let next = m >= 1 - edge - (onEdge ? 0.04 : 0)
        let out = next && onEdge ? advance(to: now, settings: s) : PadSteamTrackpad.Motion()
        let length = hypot(p.x, p.y)
        if next, length > 0.01 { dirX = p.x / length; dirY = p.y / length }
        if next != onEdge { carryX = 0; carryY = 0 }
        onEdge = next; last = now
        return out
    }
    /// The timer: keeps moving while the finger rests still on the edge (no new reports).
    public mutating func tick(at now: Double, settings s: PadSteamTrackpadSettings) -> PadSteamTrackpad.Motion {
        guard onEdge, now.isFinite else { return .init() }
        let out = advance(to: now, settings: s)
        last = now
        return out
    }
    private mutating func advance(to now: Double, settings s: PadSteamTrackpadSettings) -> PadSteamTrackpad.Motion {
        guard let l = last, now > l else { return .init() }
        let dt = min(now - l, 0.05), d = s.edgeSpeed * dt
        let fx = dirX * d, fy = (s.invertY ? dirY : -dirY) * d      // screen y is down
        carryX += fx; carryY += fy
        let ix = Int(carryX.rounded(.towardZero)), iy = Int(carryY.rounded(.towardZero))
        carryX -= Double(ix); carryY -= Double(iy)
        return .init(x: ix, y: iy, fx: fx, fy: fy)
    }
}

/// Whether a touch counts for a pad's taps and zones once a pressure is needed. It counts from when the pressure
/// reaches what's needed until it eases below three quarters of it (or the finger lifts), so a press that wavers
/// around the line doesn't flicker. A pad that doesn't report pressure, or no pressure needed: every touch counts.
public struct PadTouchPressure {
    private var counting = false
    public init() {}
    public mutating func reset() { counting = false }
    public mutating func counts(touching: Bool, pressure: Double?, needed: Double?) -> Bool {
        guard touching else { counting = false; return false }
        guard let needed, needed > 0, let p = pressure, p.isFinite else { counting = true; return true }
        counting = p >= (counting ? needed * 0.75 : needed)
        return counting
    }
}

/// How a trackpad is divided for zone taps and clicks.
public enum PadSteamZoneLayout: String, Codable, CaseIterable, Sendable {
    case off, leftRight, topBottom, quadrants, cross, ring4, ring6, ring8
    public var title: String {
        switch self {
        case .off: "No zones"; case .leftRight: "Left and right halves"; case .topBottom: "Top and bottom halves"
        case .quadrants: "Four corners"; case .cross: "Centre and four sides"
        case .ring4: "Radial: four (up, right, down, left)"; case .ring6: "Radial: six"; case .ring8: "Radial: eight"
        }
    }
    public var names: [String] {
        switch self {
        case .off: []; case .leftRight: ["Left", "Right"]; case .topBottom: ["Top", "Bottom"]
        case .quadrants: ["Top left", "Top right", "Bottom left", "Bottom right"]
        case .cross: ["Centre", "Top", "Bottom", "Left", "Right"]
        case .ring4: ["Up", "Right", "Down", "Left"]
        case .ring6: ["Top", "Top right", "Bottom right", "Bottom", "Bottom left", "Top left"]
        case .ring8: ["Up", "Up right", "Right", "Down right", "Down", "Down left", "Left", "Up left"]
        }
    }
    /// Radial layouts: how many slices, clockwise from the top (nil for the others).
    public var slices: Int? { switch self { case .ring4: 4; case .ring6: 6; case .ring8: 8; default: nil } }
    /// Radial layouts leave the middle free, so resting a thumb there presses nothing.
    public static let ringCentre = 0.3
    /// The zone (0-based) under a finger at the pad's −1…1 (y up), after the pad angle; nil off the pad.
    public func zone(x: Double, y: Double, rotation: Double? = nil) -> Int? {
        guard self != .off, x.isFinite, y.isFinite else { return nil }
        var px = x, py = y
        if let degrees = rotation, degrees.isFinite, degrees != 0 {
            let r = min(45,max(-45,degrees)) * Double.pi / 180
            (px, py) = (cos(r) * x - sin(r) * y, sin(r) * x + cos(r) * y)
        }
        switch self {
        case .off: return nil
        case .leftRight: return px < 0 ? 0 : 1
        case .topBottom: return py >= 0 ? 0 : 1
        case .quadrants: return (px < 0 ? 0 : 1) + (py >= 0 ? 0 : 2)
        case .cross:
            if (px * px + py * py).squareRoot() < 0.35 { return 0 }
            return abs(py) >= abs(px) ? (py >= 0 ? 1 : 2) : (px < 0 ? 3 : 4)
        case .ring4, .ring6, .ring8:
            guard let n = slices, (px * px + py * py).squareRoot() >= Self.ringCentre else { return nil }
            let a = (atan2(px, py) * 180 / Double.pi + 360).truncatingRemainder(dividingBy: 360)   // clockwise from up
            let w = 360 / Double(n)
            return Int(((a + w / 2) / w).rounded(.down)) % n
        }
    }
}

/// Sends a pad's taps and clicks to its zones. A zone with nothing set falls back to the pad's ordinary
/// tap or click, so adding zones never takes anything away. Pure: the host does the delivering.
public struct PadSteamZoneRouter {
    public private(set) var clickHeld: PadProfiles.Input?
    private var clicked = false
    public init() {}
    public mutating func reset() { self = Self() }
    /// The input a tap that started at (x, y) should press.
    public static func tap(side: Int, x: Double, y: Double, settings: PadSteamTrackpadSettings, bound: (PadProfiles.Input) -> Bool) -> PadProfiles.Input {
        if let layout = settings.zoneLayout, let z = layout.zone(x: x, y: y, rotation: settings.rotation) {
            let input = PadProfiles.Input.padZoneTap(side, z)
            if bound(input) { return input }
        }
        return .padTap(side)
    }
    /// Call with the pad click's state on every report. Returns the zone click to press or let go, and
    /// whether the plain click must be kept from the engine (it was taken by a zone).
    public mutating func click(side: Int, down: Bool, touching: Bool, x: Double, y: Double, settings: PadSteamTrackpadSettings,
                               bound: (PadProfiles.Input) -> Bool) -> (change: (input: PadProfiles.Input, down: Bool)?, suppress: Bool) {
        defer { clicked = down }
        if down && !clicked {
            if touching, let layout = settings.zoneLayout, let z = layout.zone(x: x, y: y, rotation: settings.rotation) {
                let input = PadProfiles.Input.padZoneClick(side, z)
                if bound(input) { clickHeld = input; return ((input, true), true) }
            }
            return (nil, false)
        }
        if !down, let held = clickHeld { clickHeld = nil; return ((held, false), true) }
        return (nil, clickHeld != nil)
    }
}

/// A trackpad as a scroll wheel, the way the Steam Controller was designed: circling the pad scrolls, one
/// step for each `dialStep` degrees; clockwise scrolls down. Only the outer part of the pad counts, where
/// the angle is steady. Returns the wheel steps (positive: up) for each report.
public struct PadSteamDial {
    private var last: Double?, turned = 0.0
    public init() {}
    public mutating func reset() { self = Self() }
    public static func step(_ settings: PadSteamTrackpadSettings) -> Double {
        let s = settings.dialStep ?? PadSteamTrackpadSettings.defaultDialStep
        return s.isFinite ? min(120, max(5, s)) : PadSteamTrackpadSettings.defaultDialStep
    }
    public mutating func update(down: Bool, x: Double, y: Double, settings: PadSteamTrackpadSettings) -> Int {
        guard down, x.isFinite, y.isFinite, (x * x + y * y).squareRoot() >= 0.3 else { last = nil; turned = 0; return 0 }
        // A constant pad rotation cancels in successive angle differences. Keep raw angles
        // so changing the setting mid-touch cannot manufacture a scroll step.
        let angle = atan2(y, x) * 180 / Double.pi            // counter-clockwise positive (y up)
        defer { last = angle }
        guard let previous = last else { return 0 }
        var delta = angle - previous
        if delta > 180 { delta -= 360 } else if delta < -180 { delta += 360 }
        guard abs(delta) < 90 else { return 0 }               // a jump, not a turn
        // Changing direction starts afresh, so the first step the other way comes after one step's turn.
        if turned * delta < 0 { turned = 0 }
        turned += delta
        let step = Self.step(settings)
        let steps = Int((turned + (turned < 0 ? -1e-9 : 1e-9)) / step)
        guard steps != 0 else { return 0 }
        turned -= Double(steps) * step
        // Counter-clockwise (positive) scrolls up, clockwise down; Reverse swaps them.
        return settings.dialReverse == true ? -steps : steps
    }
}
