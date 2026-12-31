// SPDX-License-Identifier: GPL-3.0-only
import AppKit
import Combine
import GameController
import NokcanduCore
import NokcanduAddonKit
import NokcanduLink

/// Connectors over the link protocol (docs/link-protocol.md), such as the Tsuki connector. While the app a
/// connector runs in (Tsuki) is in front, it gets what the remapper produces, exactly like a Streams window:
///
/// - Player one through the profile that applies to that app (its app rule, Everywhere or the Mac's default),
///   with its layers and switching, or the controller as it is when no profile applies.
/// - Every other controller as itself, as players two and up (its seat in the Controllers panel, else the next
///   free slot), with motion and touch where macOS reports them.
/// - The profile's keys, mouse buttons, wheel and relative motion, when the connector takes them.
/// - Rumble from the game goes back to the real controller (player one's through the profile's Game rumble).
///
/// When the connector's app goes to the background, routing ends and every key and button it held is released.
@MainActor final class LinkConnectors: ObservableObject {
    static let shared = LinkConnectors()

    @Published private(set) var connections: [LinkServer.Connection] = []
    /// The connector getting the remapper's output now (its app is in front), if any.
    @Published private(set) var active: LinkServer.Connection?

    private let server = LinkServer.shared
    private var route: LinkRoute?
    private var observers: [NSObjectProtocol] = []

    func start() {
        server.log = { ControllerLog.add($0) }
        server.changed = { [weak self] in self?.connectionsChanged() }
        server.feedback = { [weak self] c, f in self?.route?.feedback(f, from: c) }
        guard server.start() else { return }
        let ws = NSWorkspace.shared.notificationCenter
        observers.append(ws.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { LinkConnectors.shared.updateRoute() }
        })
    }

    func stop() {
        route?.end(); route = nil
        server.stop()
        observers.forEach { NSWorkspace.shared.notificationCenter.removeObserver($0) }
        observers = []
    }

    private func connectionsChanged() {
        connections = server.connections
        updateRoute()
        route?.rolesChanged()
    }

    /// The connector whose app is in front and takes something gets the route.
    func updateRoute() {
        let front = NSWorkspace.shared.frontmostApplication?.processIdentifier
        let wanted = server.connections.first {
            $0.pid == front && ($0.has(NKL_ROLE_OUTPUT_PADS.rawValue) || $0.has(NKL_ROLE_OUTPUT_KEYS.rawValue))
        }
        if route?.connection === wanted { return }
        route?.end()
        route = wanted.map { LinkRoute(connection: $0, server: server) }
        active = wanted
        DesktopPad.shared.link = route
        route?.begin()
    }
}

/// One connector as the remapper's output while its app is in front (the same part a Streams window plays).
@MainActor final class LinkRoute: StreamPadRoute {
    let connection: LinkServer.Connection
    private let server: LinkServer
    /// The app the connector runs in, for the toolbar ("Tsuki").
    let displayName: String

    private var profilePad = nkl_pad()
    private var profileButtons = Set<Int>()
    private var lastSent: [UInt8: nkl_pad] = [:]
    private var roster = nkl_devices()
    private var rosterSequence: UInt32 = 0
    private var lastRoster = Date.distantPast
    private var timer: Timer?
    private var mappedListener: UUID?
    private var mappedStates: [String: (buttons: Set<PadProfiles.Input>, axes: [Int: Int])] = [:]
    /// Which controller each slot is: a GameController's ObjectIdentifier, or a mapped source ("hidmap:…").
    private var slots: [UInt8: String] = [:]
    private var gcBySource: [String: GCController] = [:]
    private var rumble: [UInt8: (level: Double, until: Date?)] = [:]
    private var rumbleTimer: Timer?

    init(connection: LinkServer.Connection, server: LinkServer) {
        self.connection = connection
        self.server = server
        displayName = connection.host.isEmpty ? connection.name : connection.host
    }

    func begin() {
        mappedListener = MappedGamepads.shared.listen { [weak self] source, buttons, axes in
            MainActor.assumeIsolated {
                if let buttons { self?.mappedStates[source] = (buttons, axes) } else { self?.mappedStates[source] = nil }
            }
        }
        // 250 Hz, like the remapper's own tick: controllers read here (players two and up, or player one without
        // a profile) are sampled; a state is sent only when it changes.
        let t = Timer(timeInterval: 0.004, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.tick() } }
        RunLoop.main.add(t, forMode: .common)
        timer = t
        tick()
    }

    /// Routing ends (the app went to the background, the connector left, Nokcandu quits): everything the
    /// profile held there is let go, and the controllers go back to the remapper. The roster stays, so the game
    /// sees idle controllers rather than unplugged ones while the app is in the background; when Nokcandu quits,
    /// the connection closes and the connector removes them.
    func end() {
        timer?.invalidate(); timer = nil
        rumbleTimer?.invalidate(); rumbleTimer = nil
        MappedGamepads.shared.stopListening(mappedListener)
        if server.connections.contains(connection) {
            if connection.has(NKL_ROLE_OUTPUT_KEYS.rawValue) {
                server.send(events: [nkl_event(kind: UInt16(NKL_EVENT_RELEASE_ALL.rawValue), code: 0, x: 0, y: 0)], to: connection)
            }
            for slot in lastSent.keys { var p = nkl_pad(); p.slot = slot; server.send(pad: p, to: connection) }
        }
        lastSent = [:]
        stopRumble()
        if DesktopPad.shared.link === self { DesktopPad.shared.link = nil }
    }

    func rolesChanged() { DesktopPad.shared.evaluate(force: true) }

    // MARK: StreamPadRoute

    var profileID: String? { nil }
    func refreshControllerProfile(profiles: [PadProfiles.Profile]) -> Bool { false }
    var isFront: Bool {
        NSWorkspace.shared.frontmostApplication?.processIdentifier == connection.pid
            && server.connections.contains(connection)
    }
    var sendsKeysAndMouse: Bool { connection.has(NKL_ROLE_OUTPUT_KEYS.rawValue) }
    var otherControllersAsPlayers: Bool { true }
    func profileReadsController(isPlayerOne: Bool) -> Bool { isPlayerOne }
    func rearmOtherPlayers() {
        // The other controllers are sampled here (tick), so the remapper's handlers on them are removed.
        let first = AppRemapperServices.playerOne()
        for c in GCController.controllers() where c.extendedGamepad != nil && c !== first.gc {
            c.extendedGamepad?.valueChangedHandler = nil
        }
    }

    func padButton(_ b: Int, _ down: Bool) {
        if down { profileButtons.insert(b) } else { profileButtons.remove(b) }
        profilePad.buttons = profileButtons.reduce(0) { $0 | LinkPads.button(sdl: $1) }
        sendProfilePad()
    }
    func padAxis(_ a: Int, _ v: Int) {
        LinkPads.apply(engineAxis: a, value: v, to: &profilePad)
        sendProfilePad()
    }
    private func sendProfilePad() {
        guard connection.has(NKL_ROLE_OUTPUT_PADS.rawValue) else { return }
        profilePad.slot = 0
        send(profilePad)
    }

    func key(_ mac: Int, _ down: Bool) {
        guard (0..<128).contains(mac) else { return }
        event(NKL_EVENT_KEY, code: mac, x: down ? 1 : 0)
    }
    func mouseButton(_ b: Int, _ down: Bool) {
        guard let code = LinkPads.mouseButton(engine: b) else { return }
        event(NKL_EVENT_MOUSE_BUTTON, code: Int(code), x: down ? 1 : 0)
    }
    func mouseMove(_ dx: Int, _ dy: Int) { event(NKL_EVENT_MOUSE_MOVE, x: dx, y: dy) }
    func wheel(_ clicks: Int) { event(NKL_EVENT_WHEEL, y: clicks) }
    func hwheel(_ clicks: Int) { event(NKL_EVENT_HWHEEL, x: clicks) }
    /// Absolute positions and typed text have no place in Tsuki's desktop reports (version 1): left out.
    func absoluteMouse(_ point: CGPoint) {}
    func pictureFraction(forScreenPoint p: CGPoint) -> CGPoint? { nil }
    func text(_ s: String) {}
    /// Tsuki draws its own frames; the overlay stays in Nokcandu's window above it (docs/link-protocol.md, "Limits").
    var frames: (overlays: StreamFrameOverlays, window: NSWindow)? { nil }

    private func event(_ kind: nkl_event_kind, code: Int = 0, x: Int = 0, y: Int = 0) {
        guard connection.has(NKL_ROLE_OUTPUT_KEYS.rawValue) else { return }
        server.send(events: [nkl_event(kind: UInt16(kind.rawValue), code: UInt16(clamping: code),
                                       x: Int32(clamping: x), y: Int32(clamping: y))], to: connection)
    }

    // MARK: Controllers

    /// Sends a slot's state when it changed. A state the connector's buffer dropped isn't remembered as sent, so
    /// the next tick sends it again (a lost release would otherwise leave a button held in the game).
    private func send(_ p: nkl_pad) {
        if let last = lastSent[p.slot], LinkPads.same(last, p) { return }
        if server.send(pad: p, to: connection) { lastSent[p.slot] = p } else { lastSent[p.slot] = nil }
    }

    private func tick() {
        guard connection.has(NKL_ROLE_OUTPUT_PADS.rawValue), isFront else { return }
        let profileOn = DesktopPad.shared.activeID != nil
        let first = AppRemapperServices.playerOne()
        let firstSource = first.gc.map { String(describing: ObjectIdentifier($0)) } ?? first.mapped
        // Every controller, player one first, then by seat, then in the order macOS lists them.
        var controllers: [(source: String, gc: GCController?, seat: Int?)] = []
        gcBySource = [:]
        for c in DesktopPad.shared.mainControllers {
            let s = String(describing: ObjectIdentifier(c))
            gcBySource[s] = c
            controllers.append((s, c, AppRemapperServices.shared.seat(forSource: s).explicit))
        }
        for s in MappedGamepads.shared.sources.sorted() {
            controllers.append((s, nil, AppRemapperServices.shared.seat(forSource: s).explicit))
        }
        var next: [UInt8: String] = [:]
        var used = Set<UInt8>()
        if let firstSource, controllers.contains(where: { $0.source == firstSource }) { next[0] = firstSource; used.insert(0) }
        else if profileOn { next[0] = "profile"; used.insert(0) }   // a profile without a controller macOS lists (head motion)
        for c in controllers where c.source != firstSource {
            if let seat = c.seat, seat >= 2, seat <= Int(NKL_MAX_SLOTS), !used.contains(UInt8(seat - 1)) {
                next[UInt8(seat - 1)] = c.source; used.insert(UInt8(seat - 1))
            }
        }
        // The rest take the free slots. Slot 0 is never left empty while there are controllers: Tsuki treats the
        // first entry as player one, so an empty one would be an idle phantom controller.
        for c in controllers where c.source != firstSource && !next.values.contains(c.source) {
            guard let free = (0..<UInt8(NKL_MAX_SLOTS)).first(where: { !used.contains($0) }) else { break }
            next[free] = c.source; used.insert(free)
        }
        if next != slots || Date().timeIntervalSince(lastRoster) >= 1 {
            for slot in slots.keys where next[slot] == nil {
                var p = nkl_pad(); p.slot = slot; send(p)
                rumble[slot] = nil
            }
            slots = next
            sendRoster()
        }
        for (slot, source) in slots {
            if slot == 0 && profileOn {
                // The profile's output (resent if it was dropped), with the battery of the controller it reads.
                profilePad.flags &= ~UInt8(NKL_PAD_BATTERY.rawValue)
                if let gc = first.gc { Self.battery(gc, into: &profilePad) }
                sendProfilePad(); continue
            }
            var p = nkl_pad()
            p.slot = slot
            if let c = gcBySource[source], let g = c.extendedGamepad {
                let (buttons, axes) = AppRemapperServices.shared.gamepadState(g)
                for (input, down) in buttons where down { p.buttons |= LinkPads.button(input) }
                for (axis, v) in axes { LinkPads.apply(axis: Int(axis), fraction: Double(v), to: &p) }
                if let m = c.motion {
                    let deg = 180 / Double.pi, gravity = 9.80665
                    let r = m.rotationRate
                    let a = m.hasGravityAndUserAcceleration ? GCAcceleration(x: m.gravity.x + m.userAcceleration.x,
                                                                              y: m.gravity.y + m.userAcceleration.y,
                                                                              z: m.gravity.z + m.userAcceleration.z) : m.acceleration
                    p.flags |= UInt8(NKL_PAD_MOTION.rawValue)
                    p.gyro = (Float(r.x * deg), Float(r.y * deg), Float(r.z * deg))
                    p.accel = (Float(a.x * gravity), Float(a.y * gravity), Float(a.z * gravity))
                }
                if let touches = AppRemapperServices.shared.touches(c) {
                    p.flags |= UInt8(NKL_PAD_TOUCH.rawValue)
                    for (i, t) in touches.prefix(2).enumerated() {
                        var contact = nkl_contact()
                        contact.down = t.down ? 1 : 0
                        contact.x = Float(t.x); contact.y = Float(t.y)
                        if i == 0 { p.touch.0.0 = contact } else { p.touch.0.1 = contact }
                    }
                }
                Self.battery(c, into: &p)
            } else if let m = mappedStates[source] {
                for input in m.buttons { p.buttons |= LinkPads.button(input) }
                for (axis, v) in m.axes { LinkPads.apply(axis: axis, fraction: Double(v) / 32767, to: &p) }
            } else { continue }
            send(p)
        }
    }

    private static func battery(_ c: GCController, into p: inout nkl_pad) {
        guard let b = c.battery else { return }
        p.flags |= UInt8(NKL_PAD_BATTERY.rawValue)
        p.battery_state = switch b.batteryState { case .discharging: 2; case .charging: 3; case .full: 5; default: 0 }
        p.battery_percent = b.batteryLevel > 0 || b.batteryState != .unknown ? UInt8(max(0, min(100, (b.batteryLevel * 100).rounded()))) : 255
    }

    private func sendRoster() {
        var d = nkl_devices()
        var entries: [nkl_device] = []
        for (slot, source) in slots.sorted(by: { $0.key < $1.key }) {
            var e = nkl_device()
            e.slot = slot
            let c = gcBySource[source] ?? (slot == 0 ? AppRemapperServices.playerOne().gc : nil)
            e.family = Self.family(c)
            var caps = UInt32(NKL_CAP_ANALOG_TRIGGERS.rawValue | NKL_CAP_RUMBLE.rawValue)
            if let c {
                if c.motion != nil { caps |= NKL_CAP_ACCEL.rawValue | NKL_CAP_GYRO.rawValue }
                if c.light != nil { caps |= NKL_CAP_RGB_LED.rawValue }
                if c.battery != nil { caps |= NKL_CAP_BATTERY.rawValue }
                if c.extendedGamepad is GCDualSenseGamepad || c.extendedGamepad is GCDualShockGamepad { caps |= NKL_CAP_TOUCHPAD.rawValue }
                if PadFeedback.hasTriggerRumble(c) { caps |= NKL_CAP_TRIGGER_RUMBLE.rawValue }
            }
            // With a profile, player one is the profile's controller; motion and touch stay with the profile.
            if slot == 0 && DesktopPad.shared.activeID != nil {
                caps &= ~(NKL_CAP_ACCEL.rawValue | NKL_CAP_GYRO.rawValue | NKL_CAP_TOUCHPAD.rawValue)
            }
            e.capabilities = UInt16(truncatingIfNeeded: caps)
            LinkServer.write(c?.vendorName ?? MappedGamepads.shared.names.first ?? "Controller", into: &e.name)
            entries.append(e)
        }
        d.count = UInt32(entries.count)
        withUnsafeMutableBytes(of: &d.devices) { raw in
            entries.withUnsafeBytes { raw.copyMemory(from: UnsafeRawBufferPointer(rebasing: $0.prefix(raw.count))) }
        }
        rosterSequence &+= 1
        d.sequence = rosterSequence
        roster = d
        lastRoster = Date()
        server.send(devices: d, to: connection)
    }

    static func family(_ c: GCController?) -> UInt8 {
        guard let g = c?.extendedGamepad else { return UInt8(NKL_FAMILY_XBOX.rawValue) }
        if g is GCDualSenseGamepad || g is GCDualShockGamepad { return UInt8(NKL_FAMILY_PLAYSTATION.rawValue) }
        if g is GCXboxGamepad { return UInt8(NKL_FAMILY_XBOX.rawValue) }
        let n = (c?.vendorName ?? "").lowercased()
        if n.contains("switch") || n.contains("joy-con") || n.contains("pro controller") { return UInt8(NKL_FAMILY_NINTENDO.rawValue) }
        return UInt8(NKL_FAMILY_XBOX.rawValue)
    }

    // MARK: Feedback

    func feedback(_ f: nkl_feedback, from c: LinkServer.Connection) {
        guard c === connection else { return }
        switch nkl_feedback_kind(rawValue: UInt32(f.kind)) {
        case NKL_FEEDBACK_RESET:
            rumble[f.slot] = nil
        case NKL_FEEDBACK_RUMBLE, NKL_FEEDBACK_TRIGGER_RUMBLE:
            // A level that lasts until changed (or for duration_ms), replayed in short pulses as Streams does.
            let weight = f.kind == UInt16(NKL_FEEDBACK_TRIGGER_RUMBLE.rawValue) ? 0.6 : 1
            let level = max(Double(f.low), Double(f.high) * 0.8) / 65535 * weight
            if level <= 0.01 { rumble[f.slot] = nil }
            else { rumble[f.slot] = (level, f.duration_ms > 0 ? Date().addingTimeInterval(Double(f.duration_ms) / 1000) : nil) }
        default:
            return   // lights, trigger effects and raw reports: not applied in this version
        }
        pulseRumble()
        if rumble.isEmpty { rumbleTimer?.invalidate(); rumbleTimer = nil }
        else if rumbleTimer == nil {
            let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.pulseRumble() } }
            RunLoop.main.add(t, forMode: .common)
            rumbleTimer = t
        }
    }

    private func pulseRumble() {
        let now = Date()
        for (slot, r) in rumble {
            if let until = r.until, until <= now { rumble[slot] = nil; continue }
            let seconds = min(0.25, r.until.map { $0.timeIntervalSince(now) } ?? 0.25)
            if slot == 0 && DesktopPad.shared.activeID != nil {
                DesktopPad.shared.rumbleProfileController(strength: r.level, seconds: seconds)
            } else if let source = slots[slot] {
                if let gc = gcBySource[source] { PadFeedback.shared.rumble([gc], strength: r.level, seconds: seconds) }
                else { MappedGamepads.shared.rumble([source], strength: r.level, seconds: seconds) }
            }
        }
        if rumble.isEmpty { rumbleTimer?.invalidate(); rumbleTimer = nil }
    }

    private func stopRumble() {
        rumble = [:]
        rumbleTimer?.invalidate(); rumbleTimer = nil
    }
}
