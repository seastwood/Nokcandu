// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// A PlayStation controller's touchpad (DualSense, DualShock 4) worked like a Steam Controller trackpad: every pad
/// behavior (trackpad and trackball mouse, analog and mouse-like stick, four directions, buttons, scroll wheel,
/// absolute region, drawn gestures), tap and click zones, the edge and keeping moving at it. It uses the left
/// trackpad's inputs and settings (`lp…`, `steamLeftTrackpad`), which were always the touchpad's: the Steam
/// Controller's left trackpad click is the touchpad click. Pure: the host sends what each call returns.
public struct PadTouchpadSurface {
    /// Height as a part of width (DualShock 4 942/1920, DualSense 1080/1920; one value for both).
    public static let aspect = 0.52
    public static let side = 0

    public struct Output {
        /// Inputs to press (true) or let go: directions, edge, zones, taps, zone clicks, gestures.
        public var inputs: [(PadProfiles.Input, Bool)] = []
        /// Pointer movement (trackpad or trackball mouse, keeping moving at the edge).
        public var motion = PadSteamTrackpad.Motion()
        /// The stick the pad drives (analog or mouse-like stick), −1…1 with y up; nil when it drives none.
        public var stick: (x: Double, y: Double)?
        /// Scroll steps (positive: up).
        public var wheel = 0
        /// Absolute mouse region: where the pointer goes (0…1, y down).
        public var absolute: (x: Double, y: Double)?
        public var isEmpty: Bool { inputs.isEmpty && motion.isEmpty && stick == nil && wheel == 0 && absolute == nil }
    }

    private var motion = PadSteamTrackpad()
    private var zones = PadSteamPadZones()
    private var tap = PadSteamTap()
    private var tapInput: PadProfiles.Input?
    private var router = PadSteamZoneRouter()
    private var glide = PadEdgeGlide()
    private var dial = PadSteamDial()
    private var velocity = PadVelocityStick()
    private var gestures = PadGestureRecognizer()
    private var gestureHold: (input: PadProfiles.Input, until: Double)?
    /// The finger now, in the pad's own units (−1…1 across, −aspect…aspect up), and whether it's down.
    public private(set) var down = false
    public private(set) var x = 0.0, y = 0.0
    private var clicked = false
    public init() {}

    /// Whether these settings work the touchpad here (a pad behavior, zones or an edge); otherwise the profile's
    /// existing touchpad settings (just its click, mouse, scrolling, four zones) do, in the engine.
    public static func isUsed(_ s: PadSteamTrackpadSettings) -> Bool {
        s.mode != .existing || (s.zoneLayout ?? .off) != .off || PadSteamPadZones.edgeSize(s) > 0
    }
    /// The settings as the touchpad uses them: its shape filled in.
    public static func shaped(_ s: PadSteamTrackpadSettings) -> PadSteamTrackpadSettings {
        var s = s; s.touchpadAspect = aspect; return s
    }
    /// A touchpad position (0…1 each way, y down) in the pad's own units.
    public static func padPoint(x: Float, y: Float) -> (x: Double, y: Double) {
        let fx = Double(x.isFinite ? min(1, max(0, x)) : 0.5), fy = Double(y.isFinite ? min(1, max(0, y)) : 0.5)
        return (fx * 2 - 1, (1 - fy * 2) * aspect)
    }

    /// Everything held is let go (another profile, the controller gone).
    public mutating func reset() -> [PadProfiles.Input] {
        var up = Array(zones.held)
        if let t = tapInput { up.append(t) }
        if let c = router.clickHeld { up.append(c) }
        if let g = gestureHold { up.append(g.input) }
        self = Self()
        return up
    }

    /// The finger moved, landed or lifted (finger 0; x, y 0…1, y down). `bound`: whether the profile sets an input.
    public mutating func touch(down d: Bool, x fx: Float, y fy: Float, at now: Double, settings raw: PadSteamTrackpadSettings,
                               bound: @escaping (PadProfiles.Input) -> Bool) -> Output {
        let s = Self.shaped(raw)
        var out = Output()
        let p = Self.padPoint(x: fx, y: fy)
        if d { x = p.x; y = p.y }
        down = d
        // Directions, edge and the zone held under the finger (Buttons).
        let before = zones.held
        let after = zones.update(side: Self.side, down: d, x: x, y: y, settings: s)
        for i in before.symmetricDifference(after) { out.inputs.append((i, after.contains(i))) }
        // Taps (a quick touch; a zone's tap where it has one set), and a touch kept still on a set zone holds it.
        let holdZone: (Double, Double) -> Double? = { zx, zy in
            guard let layout = s.zoneLayout, let z = layout.zone(x: zx, y: zy, rotation: s.rotation),
                  bound(PadProfiles.Input.padZoneTap(Self.side, z)) else { return nil }
            return 0.2
        }
        switch tap.update(down: d && s.mode != .gestures && s.mode != .buttons, x: x, y: y, at: now, holdAfter: holdZone,
                          shortest: (s.shortestTapMS ?? 0) / 1000) {
        case .press:
            let input = PadSteamZoneRouter.tap(side: Self.side, x: tap.startX, y: tap.startY, settings: s, bound: bound)
            tapInput = input; out.inputs.append((input, true))
        case .release: if let t = tapInput { out.inputs.append((t, false)) }; tapInput = nil
        case .none: break
        }
        // Pointer, stick, wheel, absolute region, gestures.
        if s.mode.movesPointer {
            out.motion = motion.touch(down: d, x: (x + 1) / 2, y: 0.5 - y / 2, at: now, settings: s)
        } else { motion.reset() }
        let g = glide.touch(down: d, x: x, y: y, at: now, settings: s)
        out.motion.x += g.x; out.motion.y += g.y; out.motion.fx += g.fx; out.motion.fy += g.fy
        switch s.mode {
        case .stick: out.stick = d ? PadSteamPadStick.vector(x: x, y: y, settings: s) : (0, 0)
        case .velocityStick:
            velocity.touch(down: d, x: x, y: y, at: now, settings: s)
            out.stick = velocity.vector(s)
        case .dial: out.wheel = dial.update(down: d, x: x, y: y, settings: s)
        case .absolute:
            if d { let n = s.normalizedTouch(x: Float(x), y: Float(y)); out.absolute = (Double(n.x), s.invertY ? 1 - Double(n.y) : Double(n.y)) }
        case .gestures:
            let n = s.normalizedTouch(x: Float(x), y: Float(y))
            if let path = gestures.update(down: d, x: Double(n.x), y: Double(n.y), stroke: s.gestureStroke ?? 0.18),
               let match = PadGestureRecognizer.match(path, patterns: s.gesturePatterns ?? ["U", "D", "L", "R"], tolerance: s.gestureTolerance ?? 0) {
                if let h = gestureHold { out.inputs.append((h.input, false)) }
                let input = PadProfiles.Input.padGesture(Self.side, match)
                gestureHold = (input, now + 0.035); out.inputs.append((input, true))
            }
        default: break
        }
        if s.mode != .dial { dial.reset() }
        if s.mode != .velocityStick { velocity.reset() }
        if s.mode != .gestures { gestures.reset() }
        return out
    }

    /// The touchpad's click changed. Returns the zone click to press or let go, and whether the touchpad's own click
    /// must be kept from the profile (a zone with something set took it).
    public mutating func click(_ isDown: Bool, settings raw: PadSteamTrackpadSettings, bound: (PadProfiles.Input) -> Bool) -> (inputs: [(PadProfiles.Input, Bool)], suppress: Bool) {
        let s = Self.shaped(raw)
        let r = router.click(side: Self.side, down: isDown, touching: down, x: x, y: y, settings: s, bound: bound)
        return (r.change.map { [($0.input, $0.down)] } ?? [], r.suppress)
    }

    /// Between reports (the 4 ms timer): a tap's moment ending, a gesture's press ending, coasting, keeping
    /// moving at the edge, a resting finger returning a mouse-like stick to centre.
    public mutating func tick(at now: Double, settings raw: PadSteamTrackpadSettings) -> Output {
        let s = Self.shaped(raw)
        var out = Output()
        if tap.tick(at: now), let t = tapInput { out.inputs.append((t, false)); tapInput = nil }
        if let h = gestureHold, now >= h.until { out.inputs.append((h.input, false)); gestureHold = nil }
        if s.mode.movesPointer { out.motion = motion.tick(at: now, settings: s) }
        let g = glide.tick(at: now, settings: s)
        out.motion.x += g.x; out.motion.y += g.y; out.motion.fx += g.fx; out.motion.fy += g.fy
        if s.mode == .velocityStick, velocity.tick(at: now, settings: s) { out.stick = velocity.vector(s) }
        return out
    }
}
