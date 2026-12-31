// SPDX-License-Identifier: GPL-3.0-only
import AppKit
import Combine
import GameController
import NokcanduCore
import NokcanduPadEngine

/// "Each controller uses its own profile at the same time": on the Mac, every connected controller with a profile
/// of its own runs it beside the controller in use, each separately — its own keys and modifiers, mouse buttons,
/// layers, holds and gyro — so two people (or two hands) can use one app at once. Off by default; off, nothing here
/// runs and everything works as before.
///
/// The controller in use keeps DesktopPad, unchanged. Each other controller gets a `Seat`: its own engine, reading
/// only that controller, sending keys, clicks, pointer movement and scrolling to macOS. DesktopPad hands a seat's
/// controller input here (`owns`) instead of using it, so no press reaches two profiles. Seats exist only where a
/// controller's own profile applies on the Mac (not in a game, a stream, Everywhere or an app with its own rule),
/// and everything a seat holds is let go whenever it stops: another app in front, the profile changed, the
/// controller gone, the setting off.
@MainActor
final class MacControllerSeats: ObservableObject {
    static let shared = MacControllerSeats()
    static let enabledKey = "macControllersEachOwnProfile"

    @Published var enabled: Bool = UserDefaults.standard.bool(forKey: MacControllerSeats.enabledKey) {
        didSet {
            guard enabled != oldValue else { return }
            UserDefaults.standard.set(enabled, forKey: Self.enabledKey)
            ControllerLog.add(enabled ? "Each controller uses its own profile at the same time: on" : "Each controller uses its own profile at the same time: off")
            watchConnections()
            DesktopPad.shared.controllersChanged()
        }
    }
    /// Controller key → the profile it's running on its own now (for the Controllers panel).
    @Published private(set) var running: [String: String] = [:]
    /// The controller in use (the main remapper's) and whether own profiles apply where you are now, for the
    /// Controllers panel's slots.
    @Published private(set) var mainKey: String?
    @Published private(set) var applies = false

    private var seats: [String: Seat] = [:]
    private var timer: Timer?
    private var frontPID: pid_t = 0
    private var connections: AnyCancellable?
    private var napGuard: NSObjectProtocol?

    private init() { watchConnections() }

    /// A controller connecting or going: decide again straight away, so a controller that's gone lets go of
    /// whatever it held at once (macOS's own notification can arrive before the list of controllers changes).
    private func watchConnections() {
        guard enabled else { connections = nil; return }
        guard connections == nil else { return }
        connections = ControllerDevices.shared.$connected.dropFirst().sink { _ in
            DispatchQueue.main.async { MainActor.assumeIsolated { DesktopPad.shared.evaluate() } }
        }
    }

    // MARK: Deciding

    /// Called by DesktopPad each time it decides what applies. `active`: a controller's own profile can apply here
    /// (the Mac, no game, stream, Everywhere or app rule). Returns whether the set of controllers with a seat
    /// changed, so DesktopPad lets go of what those controllers held in its own profile.
    @discardableResult
    func update(active: Bool, mainKey: String?, profiles: [String: String], all: [PadProfiles.Profile],
                frontPID nextPID: pid_t, force: Bool) -> Bool {
        let devices = ControllerDevices.shared
        let candidates = devices.connected.filter { $0.kind == .gamepad }.map { c in
            PadMacSeats.Candidate(key: c.key, profileID: profiles[c.key], steamDriver: c.vendorID == Controllers.Family.valve.vendorID)
        }
        let byID = Dictionary(all.map { ($0.id, $0) }, uniquingKeysWith: { a, _ in a })
        let plan = PadMacSeats.plan(enabled: enabled, active: active, mainKey: mainKey, candidates: candidates) { id in
            guard let p = byID[id] else { return false }
            return PadProfiles.top(p, all: all, \.controllerSource) != .steamUSB
        }
        let focusChanged = nextPID != frontPID
        frontPID = nextPID
        let before = Set(seats.keys)
        // Gone, or now another profile: stopped (everything it held let go).
        for (k, s) in seats where plan[k] != s.profileID { s.stop(); seats[k] = nil }
        for (k, id) in plan {
            guard let p = byID[id] else { continue }
            let name = devices.remembered(k)?.name ?? devices.connected.first { $0.key == k }?.name ?? "Controller"
            if let s = seats[k] {
                s.name = name
                // Compiled again only when something may have changed (an edit, a setting), not on every switch.
                if force { s.reload(profile: p, all: all, text: PadProfiles.compile(p, all: all)) }
                if focusChanged { s.focusChanged() }
            } else {
                let s = Seat(key: k, name: name, profile: p, all: all, text: PadProfiles.compile(p, all: all))
                seats[k] = s
                ControllerLog.add("\(name) runs its own profile, \(p.name), at the same time")
            }
        }
        let next = seats.mapValues(\.profileID)
        if next != running { running = next }
        let nextMain = active ? mainKey : nil
        if nextMain != self.mainKey { self.mainKey = nextMain }
        if active != applies { applies = active }
        updateTimer()
        return Set(seats.keys) != before
    }

    /// Everything stops (Nokcandu quitting, profiles off).
    func stopAll() {
        for s in seats.values { s.stop() }
        seats = [:]
        if !running.isEmpty { running = [:] }
        updateTimer()
    }

    private func updateTimer() {
        if seats.isEmpty {
            timer?.invalidate(); timer = nil
            if let token = napGuard { ProcessInfo.processInfo.endActivity(token); napGuard = nil }
            return
        }
        // macOS mustn't nap Nokcandu behind the app these controllers are used in (late, uneven input).
        if napGuard == nil {
            napGuard = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
                                                             reason: "Mapping controllers that use their own profiles")
        }
        guard timer == nil else { return }
        // The same 4 ms as the main remapper: holds, double taps, turbo, stick and gyro mouse between reports.
        let t = Timer(timeInterval: 0.004, repeats: true) { _ in MainActor.assumeIsolated { MacControllerSeats.shared.tick() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
    }
    private func tick() {
        let now = DesktopPad.now()
        for s in seats.values { s.tick(now) }
    }

    // MARK: Input, handed over by DesktopPad

    /// Whether a source's input belongs to a seat (a dictionary lookup: asked on every event).
    func owns(_ source: String) -> Bool {
        guard !seats.isEmpty, let k = ControllerDevices.shared.cachedKey(forSource: source) else { return false }
        return seats[k] != nil
    }
    private func seat(_ source: String) -> Seat? {
        guard !seats.isEmpty, let k = ControllerDevices.shared.cachedKey(forSource: source) else { return nil }
        return seats[k]
    }
    func read(_ g: GCExtendedGamepad, source: String) { seat(source)?.read(g, source: source) }
    func readMapped(_ source: String, _ held: Set<PadProfiles.Input>?, _ axes: [Int: Int]) { seat(source)?.readMapped(source, held, axes) }
    func motion(_ source: String, gyro: [Float], accel: [Float]) { seat(source)?.motion(gyro: gyro, accel: accel) }
    func touches(_ source: String, _ touches: [ReportPadState.Touch]) { seat(source)?.touches(touches) }
    func sampleTouchpad(_ c: GCController, source: String) {
        guard let s = seat(source), let t = PadGC.touches(c) else { return }
        s.touches(t)
    }
}

/// One controller running its own profile: an engine of its own and everything it holds in macOS.
@MainActor
private final class Seat {
    let key: String
    var name: String
    private(set) var profileID: String
    private var engine: OpaquePointer?
    private var compiled = ""
    private var sourceState = PadSourceState()
    private var keyboard = PadKeyboardState()
    private var flags: CGEventFlags = []
    private var mouse = PadMouseButtons()
    private var layerNames: [String] = []
    /// This seat's own profile's layer colours and "Show a note when the layer changes", not the main profile's.
    private var layerColors: [String?] = []
    private var layerNote = true
    private var shownLayer = 0
    // The PlayStation touchpad, when the profile works it like a trackpad (zones, mouse, scrolling…).
    private var surface = PadTouchpadSurface()
    private var padSettings: [PadSteamTrackpadSettings] = [PadSteamTrackpadSettings()]
    private var lastTouches: [ReportPadState.Touch] = []

    init(key: String, name: String, profile: PadProfiles.Profile, all: [PadProfiles.Profile], text: String) {
        self.key = key; self.name = name; self.profileID = profile.id
        configure(profile: profile, all: all)
        start(text)
    }

    private func configure(profile p: PadProfiles.Profile, all: [PadProfiles.Profile]) {
        let layers = PadProfiles.merged(p, all: all).layers
        layerNames = layers.map(\.name)
        let settings = PadProfiles.layerSettings(p, all: all)
        layerColors = layerNames.enumerated().map { i, n in settings[i == 0 ? "base" : n.lowercased()]?.color }
        layerNote = PadNotificationPreferences.profileAllows(PadProfiles.top(p, all: all, \.showLayerNote),
            perProfile: PadNotificationPreferences.perProfile(profilesHaveOwn: all.contains { $0.showLayerNote != nil || $0.showGyroNote != nil }))
        padSettings = layers.enumerated().map { i, l in PadProfiles.steamTrackpad(0, profile: p, all: all, layer: i == 0 ? nil : l.name) }
        if padSettings.isEmpty { padSettings = [PadSteamTrackpadSettings()] }
    }
    private var touchSettings: PadSteamTrackpadSettings {
        let layer = engine.map { Int(pe_active_layer($0)) } ?? 0
        return padSettings[min(max(0, layer), padSettings.count - 1)]
    }

    private func start(_ text: String) {
        compiled = text
        var sink = pe_sink()
        sink.ctx = Unmanaged.passUnretained(self).toOpaque()
        // Controller outputs have nowhere to go on the Mac for a second controller (the app sees the real one).
        sink.pad_button = { _, _, _ in }
        sink.pad_axis = { _, _, _ in }
        sink.key = { ctx, k, d in MainActor.assumeIsolated { Seat.from(ctx)?.key(Int(k), d) } }
        sink.mouse_button = { ctx, b, d in MainActor.assumeIsolated { Seat.from(ctx)?.mouseButton(Int(b), d) } }
        sink.mouse_move = { ctx, x, y in MainActor.assumeIsolated { Seat.from(ctx)?.move(Int(x), Int(y)) } }
        sink.wheel = { _, n in MainActor.assumeIsolated { Seat.scroll(vertical: Int(n)) } }
        sink.hwheel = { _, n in MainActor.assumeIsolated { Seat.scroll(sideways: Int(n)) } }
        sink.state = { ctx, l, _ in MainActor.assumeIsolated { Seat.from(ctx)?.layerChanged(Int(l)) } }
        sink.text = { _, t in let s = t.map { String(cString: $0) } ?? ""; MainActor.assumeIsolated { Seat.type(s) } }
        engine = text.withCString { pe_create($0, sink) }
        if engine == nil { ControllerLog.add("\(name): its own profile couldn't start") }
        shownLayer = engine.map { Int(pe_active_layer($0)) } ?? 0
    }
    private static func from(_ ctx: UnsafeMutableRawPointer?) -> Seat? {
        ctx.map { Unmanaged<Seat>.fromOpaque($0).takeUnretainedValue() }
    }

    /// The profile was edited: the same engine takes the new text where it can (keeping its gyro calibration);
    /// otherwise it starts again with everything let go.
    func reload(profile: PadProfiles.Profile, all: [PadProfiles.Profile], text: String) {
        configure(profile: profile, all: all)
        guard text != compiled else { return }
        if let e = engine, text.withCString({ pe_update_profile(e, $0) }) { compiled = text; return }
        teardown()
        start(text)
    }
    /// Another app in front: what it held is let go there, and buttons still held count again from the next report.
    func focusChanged() {
        if let e = engine { pe_release_outputs(e, DesktopPad.now()) }
        releaseMacHolds()
        sourceState = PadSourceState()
        let up = surface.reset()
        if let e = engine { for i in up { pe_pad_zone(e, pe_input_named(i.rawValue), false, DesktopPad.now()) } }
        lastTouches = []
    }
    /// Stopped for good: everything it holds is let go.
    func stop() { teardown() }
    private func teardown() {
        let now = DesktopPad.now()
        if let e = engine {
            for i in surface.reset() { pe_pad_zone(e, pe_input_named(i.rawValue), false, now) }
            pe_release_all(e, now)
            pe_destroy(e)
        }
        engine = nil
        releaseMacHolds()
        sourceState = PadSourceState(); surface = PadTouchpadSurface(); lastTouches = []
    }
    /// Anything still down in macOS from this controller goes up (the engine normally lets go itself first).
    private func releaseMacHolds() {
        for k in keyboard.heldKeys { key(k, false) }
        for b in mouse.held { mouseButton(b, false) }
    }

    func tick(_ now: Double) {
        guard let e = engine else { return }
        pe_tick(e, now)
        if PadTouchpadSurface.isUsed(touchSettings) { apply(surface.tick(at: now, settings: touchSettings)) }
    }

    // MARK: Input

    func read(_ g: GCExtendedGamepad, source: String) {
        guard let e = engine else { return }
        if let c = g.controller, let t = PadGC.touches(c) { touches(t) }
        let (buttons, axes) = PadGC.state(g)
        var held = Set(buttons.filter(\.1).map { Int(pe_input_named($0.0.rawValue)) })
        touchpadClick(&held)
        let values = Dictionary(uniqueKeysWithValues: axes.map { (Int($0.0), Int(max(-32768, min(32767, $0.1 * 32767)))) })
        consume(sourceState.update(source: source, buttons: held, axes: values), e)
    }
    func readMapped(_ source: String, _ held: Set<PadProfiles.Input>?, _ axes: [Int: Int]) {
        guard let e = engine else { return }
        guard let held else { consume(sourceState.retain(sourceState.sourceNames.subtracting([source])), e); return }
        var buttons = Set(held.map { Int(pe_input_named($0.rawValue)) })
        touchpadClick(&buttons)
        consume(sourceState.update(source: source, buttons: buttons, axes: axes), e)
    }
    private func consume(_ changes: PadSourceState.Changes, _ e: OpaquePointer) {
        let now = DesktopPad.now()
        for (i, down) in changes.buttons { pe_button(e, Int32(i), down, now) }
        for (a, v) in changes.axes { pe_axis(e, Int32(a), Int32(v), now) }
    }
    func motion(gyro g: [Float], accel a: [Float]) {
        guard let e = engine, g.count >= 3, a.count >= 3 else { return }
        let now = DesktopPad.now()
        pe_gyro(e, g[0], g[1], g[2], now)
        pe_accel(e, a[0], a[1], a[2], now)
    }
    /// The touchpad's fingers now; only changes go on.
    func touches(_ now: [ReportPadState.Touch]) {
        guard let e = engine, now != lastTouches else { return }
        let before = lastTouches
        lastTouches = now
        let settings = touchSettings, t = DesktopPad.now()
        for (f, touch) in now.prefix(2).enumerated() {
            let was = before.indices.contains(f) ? before[f] : nil
            if was == touch || (!touch.down && was?.down != true) { continue }
            if !PadTouchpadSurface.isUsed(settings) { pe_touch(e, Int32(f), touch.down, touch.x, touch.y, t); continue }
            if settings.mode == .existing { pe_touch(e, Int32(f), touch.down, touch.x, touch.y, t) }
            guard f == 0 else { continue }
            apply(surface.touch(down: touch.down, x: touch.x, y: touch.y, at: t, settings: settings) { i in pe_input_bound(e, pe_input_named(i.rawValue)) })
        }
    }
    /// A touchpad click in a zone that has something set does that zone's instead.
    private func touchpadClick(_ held: inout Set<Int>) {
        let settings = touchSettings
        guard let e = engine, PadTouchpadSurface.isUsed(settings) else { return }
        let click = Int(pe_input_named(PadProfiles.Input.touchpad.rawValue))
        let r = surface.click(held.contains(click), settings: settings) { i in pe_input_bound(e, pe_input_named(i.rawValue)) }
        for (input, down) in r.inputs { pe_pad_zone(e, pe_input_named(input.rawValue), down, DesktopPad.now()) }
        if r.suppress { held.remove(click) }
    }
    private func apply(_ out: PadTouchpadSurface.Output) {
        guard let e = engine, !out.isEmpty else { return }
        for (input, down) in out.inputs { pe_pad_zone(e, pe_input_named(input.rawValue), down, DesktopPad.now()) }
        if !out.motion.isEmpty { move(out.motion.x, out.motion.y) }
        if out.wheel != 0 { Seat.scroll(vertical: out.wheel) }
    }

    // MARK: Output to macOS (its own modifiers and mouse buttons, so it never changes another controller's)

    private func key(_ k: Int, _ down: Bool) {
        guard let ev = CGEvent(keyboardEventSource: PadEventSource.source(), virtualKey: CGKeyCode(k), keyDown: down) else { return }
        flags = keyboard.update(k, down: down)
        if !PadKeyboardState.modifier(k).isEmpty { ev.type = .flagsChanged }
        ev.flags = flags.union(PadKeyboardState.keyFlags(k))
        PadEventSource.mark(ev)
        ev.post(tap: .cghidEventTap)
        DesktopPad.shared.journalKey(k, down)
    }
    private func mouseButton(_ b: Int, _ down: Bool) {
        let point = Seat.cursor
        guard let out = mouse.event(button: b, down: down, target: 0, point: point, flags: flags) else { return }
        out.event.post(tap: .cghidEventTap)
        DesktopPad.shared.journalMouse(b, down)
    }
    private func move(_ dx: Int, _ dy: Int) {
        guard dx != 0 || dy != 0 else { return }
        var p = Seat.cursor
        p.x += CGFloat(dx); p.y += CGFloat(dy)
        let b = Seat.screens
        p.x = min(max(p.x, b.minX), b.maxX - 1); p.y = min(max(p.y, b.minY), b.maxY - 1)
        PadMouseEvent.movement(at: p, dx: dx, dy: dy, heldButtons: mouse.held, flags: flags)?.post(tap: .cghidEventTap)
    }
    private static var cursor: CGPoint { CGEvent(source: nil)?.location ?? .zero }
    /// Every screen together, in event coordinates (y down).
    private static var screens: CGRect {
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let r = NSScreen.screens.reduce(CGRect.null) { r, s in
            r.union(CGRect(x: s.frame.minX, y: top - s.frame.maxY, width: s.frame.width, height: s.frame.height))
        }
        return r.isNull ? CGRect(x: 0, y: 0, width: 1, height: 1) : r
    }
    private static func scroll(vertical n: Int) {
        CGEvent(scrollWheelEvent2Source: PadEventSource.source(), units: .line, wheelCount: 1, wheel1: Int32(n), wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap)
    }
    private static func scroll(sideways n: Int) {
        CGEvent(scrollWheelEvent2Source: PadEventSource.source(), units: .line, wheelCount: 2, wheel1: 0, wheel2: Int32(-n), wheel3: 0)?.post(tap: .cghidEventTap)
    }
    private static func type(_ s: String) {
        for ch in s {
            let u = Array(String(ch).utf16)
            for down in [true, false] {
                guard let ev = CGEvent(keyboardEventSource: PadEventSource.source(), virtualKey: 0, keyDown: down) else { continue }
                ev.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u)
                PadEventSource.mark(ev)
                ev.post(tap: .cghidEventTap)
            }
        }
    }
    /// A layer change says which controller it was, so two people can tell theirs apart.
    private func layerChanged(_ layer: Int) {
        guard layer != shownLayer else { return }
        shownLayer = layer
        guard layerNote else { return }
        let layerName = layer == 0 ? "Base layer" : (layerNames.indices.contains(layer) ? layerNames[layer] : "Layer \(layer)")
        PadHUD.shared.show("\(name): \(layerName)", symbol: layer == 0 ? "square.stack" : "square.stack.3d.up.fill",
                           tint: LayerLightColour.marker(layer: layer, colours: layerColors, palette: ControllerProfileEditor.layerPalette))
    }
}
