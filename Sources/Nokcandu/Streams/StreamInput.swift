// SPDX-License-Identifier: GPL-3.0-only
// Keyboard, mouse and controllers to the host.
import AppKit
import GameController
import NokcanduCore
import NokcanduStreamCore
import NokcanduRemotePlay

/// Controllers on the host. Without a Nokcandu profile each controller is sent as itself; with one, the
/// profile's mapped controller is player one (DesktopPad sends its output here).
@MainActor final class StreamGamepads {
    struct Pad: Equatable {
        var buttons: Int32 = 0
        var lt: UInt8 = 0, rt: UInt8 = 0
        var lx: Int16 = 0, ly: Int16 = 0, rx: Int16 = 0, ry: Int16 = 0
    }
    let routing: StreamControllerRouting
    var settings: StreamProfile.Controller { routing.settings }
    var usesProfile: Bool { settings.profileID != nil }
    private(set) var pads: [Int: Pad] = [:]
    private var numbers: [ObjectIdentifier: Int] = [:]
    private var observers: [NSObjectProtocol] = []
    private var motionWanted: [Int: (accel: Bool, gyro: Bool)] = [:]
    private var rumbleState: [Int: (low: Double, high: Double)] = [:]
    private var rumbleTimer: Timer?
    var active = false
    /// A PlayStation stream: every player's controller goes to the console as its one DualSense (Remote Play
    /// takes one), merged so any of them can play; nothing goes to Moonlight's core.
    weak var playstation: PlayStationSession?
    private var psTouches: [Int: (id: Int8, x: UInt16, y: UInt16)] = [:]
    private var psNextTouch: Int8 = 0
    private var psMotion: (gyro: (Float, Float, Float), accel: (Float, Float, Float))?
    private var psLast: nk_ps_controller?

    static func routing(for settings: StreamProfile.Controller, profiles: [PadProfiles.Profile]? = nil) -> StreamControllerRouting {
        StreamControllerRouting(settings: settings, everywhereID: DesktopPad.shared.everywhereID,
                                profilesEnabled: DesktopPad.shared.enabled,
                                profiles: profiles ?? PadProfileEdits.shared.profiles(PadProfiles.profiles()))
    }
    convenience init(settings: StreamProfile.Controller) { self.init(routing: Self.routing(for: settings)) }
    init(routing: StreamControllerRouting) { self.routing = routing }

    /// The controller a profile maps (player one): the first macOS knows, else the first Nokcandu reads itself.
    /// A profile reading the Steam Controller itself has that as player one, and every other controller is free.
    static func profileController(steam: Bool = false) -> (gc: GCController?, mapped: String?) {
        if steam { return (nil, nil) }
        // A controller set to Player 1 in the Controllers panel is player one here too.
        let devices = ControllerDevices.shared
        let pads = GCController.controllers().filter { $0.extendedGamepad != nil }
        if let c = pads.first(where: { devices.seat(forSource: String(describing: ObjectIdentifier($0))) == .player(1) }) { return (c, nil) }
        if let m = MappedGamepads.shared.sources.sorted().first(where: { devices.seat(forSource: $0) == .player(1) }) { return (nil, m) }
        if let c = pads.first { return (c, nil) }
        return (nil, MappedGamepads.shared.sources.sorted().first)
    }
    var profileReadsSteam: Bool {
        routing.readsSteam
    }
    var othersAsPlayers: Bool { usesProfile && settings.multipleControllers && settings.sendAs != .profileOnly }

    /// Bitmask of the controllers the host should create, for the launch request.
    var mask: Int {
        if settings.sendAs == .profileOnly { return 0 }
        if usesProfile && !settings.multipleControllers { return 1 }
        let n = GCController.controllers().filter { $0.extendedGamepad != nil }.count + MappedGamepads.shared.sources.count
        return n == 0 ? 1 : (settings.multipleControllers ? (1 << min(n, 16)) - 1 : 1)
    }

    func start() {
        active = true
        lastSent = [:]
        if settings.sendAs == .profileOnly { return }
        if usesProfile {
            let first = Self.profileController(steam: profileReadsSteam)
            arrive(0, controller: first.gc)
            guard settings.multipleControllers else { return }
            if let c = first.gc { numbers[ObjectIdentifier(c)] = 0 }
            if let m = first.mapped { mappedNumbers[m] = 0 }
        }
        for c in GCController.controllers() where c.extendedGamepad != nil { connect(c) }
        // Controllers macOS doesn't know, read by Nokcandu itself (MappedGamepads): players too.
        MappedGamepads.shared.start()
        mappedToken = MappedGamepads.shared.listen { [weak self] source, held, axes in
            MainActor.assumeIsolated { self?.mapped(source, held, axes) }
        }
        mappedMotionToken = MappedGamepads.shared.listenMotion { [weak self] source, g, a in
            MainActor.assumeIsolated {
                guard let self, let n = self.mappedNumbers[source], !(self.usesProfile && n == 0) else { return }
                // SDL's axes back to GameController's, as macOS's own controllers send theirs (GameControllerMotion inverted).
                self.motion(n, gyro: GCRotationRate(x: Double(g[0]), y: Double(-g[2]), z: Double(g[1])),
                            accel: GCAcceleration(x: Double(-a[0]), y: Double(a[2]), z: Double(-a[1])))
            }
        }
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { n in
            MainActor.assumeIsolated { if let c = n.object as? GCController { self.connect(c) } }
        })
        observers.append(nc.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { n in
            MainActor.assumeIsolated { if let c = n.object as? GCController { self.disconnect(c) } }
        })
    }

    func stop() {
        // Tell the host these controllers are gone (it removes a controller whose bit leaves the mask).
        if active, let ps = playstation { ps.setController(Self.idlePlayStation()) }
        else if active { for n in pads.keys { LiSendMultiControllerEvent(Int16(n), 0, 0, 0, 0, 0, 0, 0, 0) } }
        psTouches = [:]; psMotion = nil; psLast = nil
        lastSent = [:]
        active = false
        observers.forEach(NotificationCenter.default.removeObserver); observers = []
        MappedGamepads.shared.stopListening(mappedToken); mappedToken = nil; mappedNumbers = [:]
        MappedGamepads.shared.stopListeningMotion(mappedMotionToken); mappedMotionToken = nil
        for c in GCController.controllers() {
            c.extendedGamepad?.valueChangedHandler = nil
            PadMotionHandlers.set(c,handler:nil)
        }
        rumbleTimer?.invalidate(); rumbleTimer = nil
        triggerTimer?.invalidate(); triggerTimer = nil; triggerState = [:]; triggerFold = [:]
        batteryTimer?.invalidate(); batteryTimer = nil; lastBattery = [:]
        resetTriggers()
        numbers = [:]; pads = [:]
    }

    private var activeMask: Int16 {
        var m: Int16 = 0
        for n in pads.keys { m |= Int16(1 << n) }
        return m == 0 ? 1 : m
    }

    private func type(for c: GCController?) -> UInt8 {
        switch settings.sendAs {
        case .xbox: return UInt8(LI_CTYPE_XBOX)
        case .playstation: return UInt8(LI_CTYPE_PS)
        case .nintendo: return UInt8(LI_CTYPE_NINTENDO)
        case .profileOnly: return UInt8(LI_CTYPE_UNKNOWN)
        case .automatic:
            // A Nokcandu profile that presents the controller as another one: the host gets that one too.
            if let shown = routing.presentedController {
                switch shown { case .xbox: return UInt8(LI_CTYPE_XBOX); case .dualShock4: return UInt8(LI_CTYPE_PS); case .switchPro: return UInt8(LI_CTYPE_NINTENDO) }
            }
            guard let g = c?.extendedGamepad else { return UInt8(LI_CTYPE_XBOX) }
            if g is GCDualSenseGamepad || g is GCDualShockGamepad { return UInt8(LI_CTYPE_PS) }
            let n = ((c?.productCategory ?? "") + " " + (c?.vendorName ?? "")).lowercased()
            if n.contains("switch") || n.contains("joy-con") || n.contains("pro controller") { return UInt8(LI_CTYPE_NINTENDO) }
            return UInt8(LI_CTYPE_XBOX)
        }
    }

    private func arrive(_ n: Int, controller c: GCController?, motion: Bool = false) {
        pads[n] = Pad()
        var caps = UInt16(LI_CCAP_ANALOG_TRIGGERS | LI_CCAP_RUMBLE)
        if c?.motion != nil || motion { caps |= UInt16(LI_CCAP_GYRO | LI_CCAP_ACCEL) }
        if c?.light != nil { caps |= UInt16(LI_CCAP_RGB_LED) }
        if c?.extendedGamepad is GCDualSenseGamepad || c?.extendedGamepad is GCDualShockGamepad { caps |= UInt16(LI_CCAP_TOUCHPAD) }
        if PadFeedback.hasTriggerRumble(c) || settings.triggerRumbleAsRumble { caps |= UInt16(LI_CCAP_TRIGGER_RUMBLE) }
        if c?.battery != nil { caps |= UInt16(LI_CCAP_BATTERY_STATE) }
        let all: UInt32 = 0x3FFFFF
        LiSendControllerArrivalEvent(UInt8(n), UInt16(bitPattern: activeMask), type(for: c), all, caps)
        send(n)
        if let c { lastBattery[n] = nil; sendBattery(n, c) }
        if batteryTimer == nil {
            // Battery changes slowly: tell the host every half minute, and only what changed.
            let t = Timer(timeInterval: 30, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.sendBatteries() } }
            RunLoop.main.add(t, forMode: .common)
            batteryTimer = t
        }
    }

    private var mappedToken: UUID?, mappedMotionToken: UUID?
    private var mappedNumbers: [String: Int] = [:]
    private func mapped(_ source: String, _ held: Set<PadProfiles.Input>?, _ axes: [Int: Int]) {
        guard active else { return }
        if usesProfile, mappedNumbers[source] == 0 { return }       // player one: the profile sends it
        guard let held else {
            if let n = mappedNumbers.removeValue(forKey: source) { pads[n] = nil; lastSent[n] = nil; LiSendMultiControllerEvent(Int16(n), activeMask, 0, 0, 0, 0, 0, 0, 0) }
            return
        }
        let n: Int
        if let known = mappedNumbers[source] { n = known }
        else {
            let used = Set(numbers.values).union(mappedNumbers.values)
            guard settings.multipleControllers || used.isEmpty, let free = (0..<16).first(where: { !used.contains($0) }) else { return }
            n = free; mappedNumbers[source] = n
            arrive(n, controller: nil, motion: MappedGamepads.shared.motionSources.contains(source))
        }
        var p = Pad()
        for input in held { p.buttons |= Self.flag(input, swap: settings.swapFaceButtons) }
        for (axis, v) in axes { Self.apply(axis: axis, value: axis >= 4 ? Double(v) / 32767 : Double(v) / 32767, to: &p) }
        pads[n] = p
        send(n)
    }

    private func connect(_ c: GCController) {
        guard let g = c.extendedGamepad, numbers[ObjectIdentifier(c)] == nil else { return }
        let used = Set(numbers.values).union(mappedNumbers.values)
        let n = settings.multipleControllers ? (0..<16).first { !used.contains($0) } ?? 0 : 0
        numbers[ObjectIdentifier(c)] = n
        if usesProfile && n == 0 { return }                        // player one: the profile sends it
        arrive(n, controller: c)
        let rateID = "gc:\(ObjectIdentifier(c))"
        g.valueChangedHandler = { [weak self] pad, _ in
            ControllerReportDiagnostics.shared.record("\(rateID):buttons", label: "GameController · changed values")
            MainActor.assumeIsolated { self?.read(pad, number: n) }
        }
        if c.motion != nil {
            PadMotionHandlers.set(c) { [weak self] motion in
                ControllerReportDiagnostics.shared.record("\(rateID):motion", label: "GameController · motion callbacks")
                let r = motion.rotationRate, a = motion.hasGravityAndUserAcceleration ? motion.acceleration : motion.acceleration
                MainActor.assumeIsolated { self?.motion(n, gyro: r, accel: a) }
            }
        }
        // The touchpad as it is now (not a handler's arguments), each finger only when it changed.
        nonisolated(unsafe) let watched = c
        var last: [ReportPadState.Touch] = []
        PadGC.watchTouchpads(c) { [weak self] in
            guard let now = PadGC.touches(watched) else { return }
            for (finger, t) in now.prefix(2).enumerated() {
                let before = last.indices.contains(finger) ? last[finger] : nil
                guard before != t, t.down || before?.down == true else { continue }
                let (down, x, y) = (t.down, t.x, t.y)
                if let self, self.playstation != nil { self.playStationTouch(finger, down: down, x: Double(x), y: Double(y)); continue }
                LiSendControllerTouchEvent(UInt8(n), UInt8(down ? LI_TOUCH_EVENT_DOWN : LI_TOUCH_EVENT_UP), UInt32(finger), x, y, down ? 1 : 0)
            }
            last = now
        }
    }

    /// The players' controllers sent as themselves read into the stream again (DesktopPad set up player one's).
    func rearm() {
        guard active else { return }
        for c in GCController.controllers() {
            guard let g = c.extendedGamepad, let n = numbers[ObjectIdentifier(c)], !(usesProfile && n == 0) else { continue }
            let rateID = "gc:\(ObjectIdentifier(c))"
            g.valueChangedHandler = { [weak self] pad, _ in
                ControllerReportDiagnostics.shared.record("\(rateID):buttons", label: "GameController · changed values")
                MainActor.assumeIsolated { self?.read(pad, number: n) }
            }
            if c.motion != nil {
                PadMotionHandlers.set(c) { [weak self] motion in
                    ControllerReportDiagnostics.shared.record("\(rateID):motion", label: "GameController · motion callbacks")
                    let r = motion.rotationRate, a = motion.acceleration
                    MainActor.assumeIsolated { self?.motion(n, gyro: r, accel: a) }
                }
            }
        }
    }

    private func disconnect(_ c: GCController) {
        guard let n = numbers.removeValue(forKey: ObjectIdentifier(c)) else { return }
        pads[n] = nil; lastSent[n] = nil
        LiSendMultiControllerEvent(Int16(n), activeMask, 0, 0, 0, 0, 0, 0, 0)
    }

    private func read(_ g: GCExtendedGamepad, number n: Int) {
        let (buttons, axes) = PadGC.state(g)
        var p = Pad()
        for (input, down) in buttons where down { p.buttons |= Self.flag(input, swap: settings.swapFaceButtons) }
        for (axis, v) in axes { Self.apply(axis: Int(axis), value: Double(v), to: &p) }
        pads[n] = p
        send(n)
    }

    // MARK: From a Nokcandu profile (SDL button and axis numbers from the pad engine)

    private var profileButtons = Set<Int>()
    func profileButton(_ b: Int, _ down: Bool) {
        guard usesProfile, settings.sendAs != .profileOnly || playstation != nil else { return }
        if down { profileButtons.insert(b) } else { profileButtons.remove(b) }
        var p = pads[0] ?? Pad()
        p.buttons = profileButtons.reduce(0) { $0 | Self.sdlFlag($1, swap: settings.swapFaceButtons) }
        pads[0] = p
        send(0)
    }
    func profileAxis(_ a: Int, _ v: Int) {
        guard usesProfile, settings.sendAs != .profileOnly || playstation != nil else { return }
        var p = pads[0] ?? Pad()
        let x = Double(v) / 32767
        switch a {
        case 0: p.lx = Self.stick(x)
        case 1: p.ly = Self.stick(-x)
        case 2: p.rx = Self.stick(x)
        case 3: p.ry = Self.stick(-x)
        case 4: p.lt = UInt8(max(0, min(255, x * 255)))
        case 5: p.rt = UInt8(max(0, min(255, x * 255)))
        default: return
        }
        pads[0] = p
        send(0)
    }

    /// What each player's controller last told the host. A state is sent only when it differs: an idle controller's
    /// noise reaching the host keeps games that follow the last-used device (controller or mouse) in controller mode,
    /// so the mouse seemed to stop working in a game until a layer switch made the game look at it again.
    private var lastSent: [Int: Pad] = [:]
    private func send(_ n: Int) {
        if playstation != nil { sendPlayStation(); return }
        guard active, let p = pads[n] else { return }
        guard lastSent[n] != p else { return }
        lastSent[n] = p
        LiSendMultiControllerEvent(Int16(n), activeMask, p.buttons, p.lt, p.rt, p.lx, p.ly, p.rx, p.ry)
    }

    static func stick(_ v: Double) -> Int16 { Int16(max(-32768, min(32767, (v * 32767).rounded()))) }

    /// A controller sent as itself: its resting drift and noise read as centred (a stick within 6% of the middle, a
    /// trigger under 3%), as the game would treat them anyway, so an idle controller sends nothing.
    static func apply(axis: Int, value raw: Double, to p: inout Pad) {
        let v = axis < 4 ? (abs(raw) < 0.06 ? 0 : raw) : (raw < 0.03 ? 0 : raw)
        switch axis {
        case 0: p.lx = stick(v)
        case 1: p.ly = stick(-v)          // PadGC reports y down
        case 2: p.rx = stick(v)
        case 3: p.ry = stick(-v)
        case 4: p.lt = UInt8(max(0, min(255, v * 255)))
        case 5: p.rt = UInt8(max(0, min(255, v * 255)))
        default: break
        }
    }

    static func flag(_ i: PadProfiles.Input, swap: Bool) -> Int32 {
        switch i {
        case .a: return swap ? Int32(B_FLAG) : Int32(A_FLAG)
        case .b: return swap ? Int32(A_FLAG) : Int32(B_FLAG)
        case .x: return swap ? Int32(Y_FLAG) : Int32(X_FLAG)
        case .y: return swap ? Int32(X_FLAG) : Int32(Y_FLAG)
        case .back: return Int32(BACK_FLAG)
        case .guide: return Int32(SPECIAL_FLAG)
        case .start: return Int32(PLAY_FLAG)
        case .ls: return Int32(LS_CLK_FLAG)
        case .rs: return Int32(RS_CLK_FLAG)
        case .lb: return Int32(LB_FLAG)
        case .rb: return Int32(RB_FLAG)
        case .up: return Int32(UP_FLAG)
        case .down: return Int32(DOWN_FLAG)
        case .left: return Int32(LEFT_FLAG)
        case .right: return Int32(RIGHT_FLAG)
        case .misc: return Int32(MISC_FLAG)
        case .paddle1: return Int32(PADDLE1_FLAG)
        case .paddle2: return Int32(PADDLE2_FLAG)
        case .paddle3: return Int32(PADDLE3_FLAG)
        case .paddle4: return Int32(PADDLE4_FLAG)
        case .touchpad: return Int32(TOUCHPAD_FLAG)
        default: return 0
        }
    }

    /// SDL's button order (the pad engine's output) to GameStream's flags.
    static func sdlFlag(_ b: Int, swap: Bool) -> Int32 {
        let order: [PadProfiles.Input] = [.a, .b, .x, .y, .back, .guide, .start, .ls, .rs, .lb, .rb, .up, .down, .left, .right, .misc,
                                          .paddle1, .paddle2, .paddle3, .paddle4, .touchpad]
        return order.indices.contains(b) ? flag(order[b], swap: swap) : 0
    }

    // MARK: To a PlayStation

    /// Every player's controller as the console's one DualSense: buttons held on any, the stick and trigger pushed
    /// furthest, the touchpad and motion from whichever controller has them. Sent only when it changes (motion
    /// always changes, so a moving controller is sent at its own rate), straight away.
    private func sendPlayStation() {
        guard active, let ps = playstation else { return }
        var c = Self.idlePlayStation()
        var buttons = Int32(0)
        for p in pads.values {
            buttons |= p.buttons
            c.l2 = max(c.l2, p.lt); c.r2 = max(c.r2, p.rt)
            // GameStream's sticks are y up; Sony's are y down.
            let ly = Self.flipY(p.ly), ry = Self.flipY(p.ry)
            if Int(p.lx) * Int(p.lx) + Int(ly) * Int(ly) > Int(c.lx) * Int(c.lx) + Int(c.ly) * Int(c.ly) { c.lx = p.lx; c.ly = ly }
            if Int(p.rx) * Int(p.rx) + Int(ry) * Int(ry) > Int(c.rx) * Int(c.rx) + Int(c.ry) * Int(c.ry) { c.rx = p.rx; c.ry = ry }
        }
        c.buttons = Self.playStationButtons(buttons)
        let touches = psTouches.sorted { $0.key < $1.key }.prefix(2)
        for (k, t) in touches.enumerated() {
            if k == 0 { c.touch_id.0 = t.value.id; c.touch_x.0 = t.value.x; c.touch_y.0 = t.value.y }
            else { c.touch_id.1 = t.value.id; c.touch_x.1 = t.value.x; c.touch_y.1 = t.value.y }
        }
        if let m = psMotion {
            c.motion = true
            (c.gyro_x, c.gyro_y, c.gyro_z) = m.gyro
            (c.accel_x, c.accel_y, c.accel_z) = m.accel
        }
        if !c.motion, let last = psLast, Self.same(last, c) { return }
        psLast = c
        ps.setController(c)
    }

    static func idlePlayStation() -> nk_ps_controller { var c = nk_ps_controller(); c.touch_id = (-1, -1); return c }
    static func flipY(_ v: Int16) -> Int16 { v == Int16.min ? Int16.max : -v }

    /// GameStream's button flags as a DualSense's buttons (Create is Back/View; Options is Start/Menu).
    static func playStationButtons(_ f: Int32) -> UInt32 {
        let map: [(Int32, Int)] = [
            (Int32(A_FLAG), Int(NK_PS_BUTTON_CROSS)), (Int32(B_FLAG), Int(NK_PS_BUTTON_CIRCLE)),
            (Int32(X_FLAG), Int(NK_PS_BUTTON_SQUARE)), (Int32(Y_FLAG), Int(NK_PS_BUTTON_TRIANGLE)),
            (Int32(LEFT_FLAG), Int(NK_PS_BUTTON_LEFT)), (Int32(RIGHT_FLAG), Int(NK_PS_BUTTON_RIGHT)),
            (Int32(UP_FLAG), Int(NK_PS_BUTTON_UP)), (Int32(DOWN_FLAG), Int(NK_PS_BUTTON_DOWN)),
            (Int32(LB_FLAG), Int(NK_PS_BUTTON_L1)), (Int32(RB_FLAG), Int(NK_PS_BUTTON_R1)),
            (Int32(LS_CLK_FLAG), Int(NK_PS_BUTTON_L3)), (Int32(RS_CLK_FLAG), Int(NK_PS_BUTTON_R3)),
            (Int32(PLAY_FLAG), Int(NK_PS_BUTTON_OPTIONS)), (Int32(BACK_FLAG), Int(NK_PS_BUTTON_CREATE)),
            (Int32(TOUCHPAD_FLAG), Int(NK_PS_BUTTON_TOUCHPAD)), (Int32(SPECIAL_FLAG), Int(NK_PS_BUTTON_PS)),
        ]
        var out = UInt32(0)
        for (flag, button) in map where f & flag != 0 { out |= UInt32(button) }
        return out
    }

    private static func same(_ a: nk_ps_controller, _ b: nk_ps_controller) -> Bool {
        a.buttons == b.buttons && a.l2 == b.l2 && a.r2 == b.r2 && a.lx == b.lx && a.ly == b.ly && a.rx == b.rx && a.ry == b.ry
            && a.touch_id.0 == b.touch_id.0 && a.touch_id.1 == b.touch_id.1 && a.touch_x.0 == b.touch_x.0 && a.touch_x.1 == b.touch_x.1
            && a.touch_y.0 == b.touch_y.0 && a.touch_y.1 == b.touch_y.1
    }

    /// A finger on a controller's touchpad (0…1 each way) to the console's touchpad (1920 × 1080 on a PS5, 1920 × 942
    /// on a PS4). A new touch gets the next ID, as a DualSense numbers them.
    func playStationTouch(_ finger: Int, down: Bool, x: Double, y: Double) {
        let ps5 = playstation?.ps5 ?? true
        let w = 1919.0, h = ps5 ? 1079.0 : 941.0
        if down {
            let id = psTouches[finger]?.id ?? { let i = psNextTouch; psNextTouch = (psNextTouch &+ 1) & 0x7f; return i }()
            psTouches[finger] = (id, UInt16(max(0, min(w, x * w)).rounded()), UInt16(max(0, min(h, y * h)).rounded()))
        } else { psTouches[finger] = nil }
        sendPlayStation()
    }

    /// Motion in GameController's axes (rad/s, g) to a DualSense's as SDL reports it (what the console expects).
    private func playStationMotion(gyro r: (Double, Double, Double), accel a: (Double, Double, Double)) {
        psMotion = (gyro: (Float(r.0), Float(r.2), Float(-r.1)), accel: (Float(-a.0), Float(-a.2), Float(a.1)))
        sendPlayStation()
    }

    // MARK: Motion, rumble and lights from the host

    func motionRequested(_ n: Int, type: UInt8, rateHz: UInt16) {
        guard settings.motion else { return }
        var w = motionWanted[n] ?? (false, false)
        if type == UInt8(LI_MOTION_TYPE_ACCEL) { w.accel = rateHz > 0 } else if type == UInt8(LI_MOTION_TYPE_GYRO) { w.gyro = rateHz > 0 }
        motionWanted[n] = w
        if w.accel || w.gyro {
            for c in GCController.controllers() where numbers[ObjectIdentifier(c)] == n || (usesProfile && n == 0) {
                if let m = c.motion, m.sensorsRequireManualActivation { m.sensorsActive = true }
            }
        }
    }

    private func motion(_ n: Int, gyro r: GCRotationRate, accel a: GCAcceleration) {
        if playstation != nil, settings.motion { playStationMotion(gyro: (r.x, r.y, r.z), accel: (a.x, a.y, a.z)); return }
        guard let w = motionWanted[n] else { return }
        // GameStream wants degrees per second and m/s².
        let deg = 180 / Double.pi, g = 9.80665
        if w.gyro { LiSendControllerMotionEvent(UInt8(n), UInt8(LI_MOTION_TYPE_GYRO), Float(r.x * deg), Float(r.y * deg), Float(r.z * deg)) }
        if w.accel { LiSendControllerMotionEvent(UInt8(n), UInt8(LI_MOTION_TYPE_ACCEL), Float(a.x * g), Float(a.y * g), Float(a.z * g)) }
    }

    /// With a profile, its own motion goes to player one when the host asks and the profile doesn't use the gyro itself.
    func profileMotion(gyro: (Double, Double, Double), accel: (Double, Double, Double)) {
        if playstation != nil, usesProfile, settings.motion { playStationMotion(gyro: gyro, accel: accel); return }
        guard usesProfile, let w = motionWanted[0] else { return }
        let deg = 180 / Double.pi, g = 9.80665
        if w.gyro { LiSendControllerMotionEvent(0, UInt8(LI_MOTION_TYPE_GYRO), Float(gyro.0 * deg), Float(gyro.1 * deg), Float(gyro.2 * deg)) }
        if w.accel { LiSendControllerMotionEvent(0, UInt8(LI_MOTION_TYPE_ACCEL), Float(accel.0 * g), Float(accel.1 * g), Float(accel.2 * g)) }
    }

    // MARK: Battery to the host

    private var batteryTimer: Timer?
    private var lastBattery: [Int: (UInt8, UInt8)] = [:]
    private func sendBatteries() {
        guard playstation == nil else { return }
        for c in GCController.controllers() { if let n = numbers[ObjectIdentifier(c)] { sendBattery(n, c) } }
    }
    private func sendBattery(_ n: Int, _ c: GCController) {
        guard let b = c.battery else { return }
        let state: Int32 = switch b.batteryState {
            case .charging: LI_BATTERY_STATE_CHARGING
            case .full: LI_BATTERY_STATE_FULL
            case .discharging: LI_BATTERY_STATE_DISCHARGING
            default: LI_BATTERY_STATE_UNKNOWN
        }
        let pct = b.batteryLevel > 0 || b.batteryState != .unknown ? UInt8(max(0, min(100, (b.batteryLevel * 100).rounded()))) : UInt8(LI_BATTERY_PERCENTAGE_UNKNOWN)
        let now = (UInt8(state), pct)
        if let last = lastBattery[n], last == now { return }
        lastBattery[n] = now
        LiSendControllerBatteryEvent(UInt8(n), now.0, now.1)
    }

    // MARK: Trigger rumble (Xbox impulse triggers)

    private var triggerState: [Int: (left: Double, right: Double)] = [:]
    private var triggerTimer: Timer?
    /// The host set the trigger motors of player `n` (0…65535 each): a level that lasts until changed, replayed in
    /// short pulses like rumble. Only on controllers that have them (Xbox), which said so on arrival.
    func triggerRumble(_ n: Int, left: UInt16, right: UInt16) {
        let l = Double(left) / 65535, r = Double(right) / 65535
        triggerState[n] = l == 0 && r == 0 ? nil : (l, r)
        pulseTriggers()
        // Felt as ordinary rumble on a player whose controller has no trigger motors, when the profile says so.
        let fold = settings.triggerRumbleAsRumble && !hasTriggerMotors(n) ? max(l, r) : 0
        if (triggerFold[n] ?? 0) != fold { triggerFold[n] = fold > 0 ? fold : nil; pulseRumble(); keepRumbling() }
        if triggerState.isEmpty { triggerTimer?.invalidate(); triggerTimer = nil }
        else if triggerTimer == nil {
            let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.pulseTriggers() } }
            RunLoop.main.add(t, forMode: .common)
            triggerTimer = t
        }
    }
    private func pulseTriggers() {
        for (n, t) in triggerState {
            for c in GCController.controllers() where numbers[ObjectIdentifier(c)] == n && PadFeedback.hasTriggerRumble(c) {
                if t.left > 0 { PadFeedback.shared.triggerRumble(c, left: true, strength: t.left, seconds: 0.25) }
                if t.right > 0 { PadFeedback.shared.triggerRumble(c, left: false, strength: t.right, seconds: 0.25) }
            }
        }
    }

    /// Trigger rumble felt as ordinary rumble (triggerRumbleAsRumble), per player.
    private var triggerFold: [Int: Double] = [:]
    private func hasTriggerMotors(_ n: Int) -> Bool {
        GCController.controllers().contains { numbers[ObjectIdentifier($0)] == n && PadFeedback.hasTriggerRumble($0) }
    }

    func rumble(_ n: Int, low: UInt16, high: UInt16) {
        rumbleState[n] = (Double(low) / 65535, Double(high) / 65535)
        if rumbleState[n]!.low == 0 && rumbleState[n]!.high == 0 { rumbleState[n] = nil }
        pulseRumble()
        keepRumbling()
    }
    private func keepRumbling() {
        if rumbleState.isEmpty && triggerFold.isEmpty { rumbleTimer?.invalidate(); rumbleTimer = nil }
        else if rumbleTimer == nil {
            // Host rumble is a level that lasts until changed; replay it in short pulses.
            let t = Timer(timeInterval: 0.2, repeats: true) { [weak self] _ in MainActor.assumeIsolated { self?.pulseRumble() } }
            RunLoop.main.add(t, forMode: .common)
            rumbleTimer = t
        }
    }

    private func pulseRumble() {
        for n in Set(rumbleState.keys).union(triggerFold.keys) {
            let r = rumbleState[n] ?? (0, 0)
            let strength = max(r.low, r.high * 0.8, (triggerFold[n] ?? 0) * 0.6)
            if usesProfile && n == 0 { DesktopPad.shared.rumbleProfileController(strength: strength, seconds: 0.25); continue }
            let cs = GCController.controllers().filter { numbers[ObjectIdentifier($0)] == n }
            PadFeedback.shared.rumble(cs, strength: strength, seconds: 0.25)
            MappedGamepads.shared.rumble(Set(mappedNumbers.filter { $0.value == n }.map(\.key)), strength: strength, seconds: 0.25)
        }
    }

    func light(_ n: Int, r: UInt8, g: UInt8, b: UInt8) {
        let cs = GCController.controllers().filter { numbers[ObjectIdentifier($0)] == n || (usesProfile && n == 0) }
        PadFeedback.shared.light(String(format: "#%02X%02X%02X", r, g, b), cs)
    }

    // MARK: DualSense adaptive triggers

    /// DualSense controllers whose triggers the host changed, put back to normal when the stream stops.
    private var triggersSet: [ObjectIdentifier: GCDualSenseGamepad] = [:]
    private var triggerEffectsLogged = 0
    /// The host's raw effects (left, right) for a DualSense Nokcandu reads itself; nil: normal.
    private var hostRaw: [[UInt8]?] = [nil, nil]

    /// The host set adaptive-trigger effects (raw DualSense bytes) on player `n`. Applied to that player's
    /// DualSense; any other controller has no adaptive triggers and is left alone.
    func adaptiveTriggers(_ n: Int, flags: UInt8, typeLeft: UInt8, typeRight: UInt8, left: [UInt8], right: [UInt8]) {
        // A DualSense Nokcandu reads itself (taken from macOS) gets the host's raw effects in its own reports:
        // every effect the host sends, galloping and machine included, exactly as sent.
        if usesProfile && n == 0 && ControllerTakeover.shared.hasDualSense {
            DualSenseEffects.shared.hostControls = true
            if flags & UInt8(DS_EFFECT_LEFT_TRIGGER) != 0 { hostRaw[0] = [typeLeft] + left }
            if flags & UInt8(DS_EFFECT_RIGHT_TRIGGER) != 0 { hostRaw[1] = [typeRight] + right }
            ControllerTakeover.shared.setDualSenseTriggers(left: hostRaw[0], right: hostRaw[1])
            return
        }
        let c: GCController?
        if usesProfile && n == 0 { c = Self.profileController(steam: profileReadsSteam).gc }
        else { c = GCController.controllers().first { numbers[ObjectIdentifier($0)] == n } }
        guard let ds = c?.extendedGamepad as? GCDualSenseGamepad else { return }
        DualSenseEffects.shared.hostControls = true
        triggersSet[ObjectIdentifier(ds)] = ds
        if flags & UInt8(DS_EFFECT_LEFT_TRIGGER) != 0 { apply(StreamAdaptiveTrigger.decode(type: typeLeft, payload: left), typeLeft, to: ds.leftTrigger, "left") }
        if flags & UInt8(DS_EFFECT_RIGHT_TRIGGER) != 0 { apply(StreamAdaptiveTrigger.decode(type: typeRight, payload: right), typeRight, to: ds.rightTrigger, "right") }
    }

    private func apply(_ effect: StreamAdaptiveTrigger?, _ type: UInt8, to t: GCDualSenseAdaptiveTrigger, _ side: String) {
        if triggerEffectsLogged < 8 {
            triggerEffectsLogged += 1
            StreamLog.shared.add(String(format: "Controller: %@ adaptive trigger effect 0x%02X%@", side, type, effect == nil ? " (no equivalent; left as it is)" : ""))
        }
        guard let effect else { return }
        switch effect {
        case .off: t.setModeOff()
        case .feedback(let z): t.setModeFeedback(resistiveStrengths: .init(values: Self.ten(z)))
        case .feedbackFrom(let start, let strength): t.setModeFeedbackWithStartPosition(start, resistiveStrength: strength)
        case .weapon(let start, let end, let strength): t.setModeWeaponWithStartPosition(start, endPosition: end, resistiveStrength: strength)
        case .vibration(let z, let f): t.setModeVibration(amplitudes: .init(values: Self.ten(z)), frequency: f)
        case .vibrationFrom(let start, let a, let f): t.setModeVibrationWithStartPosition(start, amplitude: a, frequency: f)
        }
    }

    private static func ten(_ z: [Float]) -> (Float, Float, Float, Float, Float, Float, Float, Float, Float, Float) {
        let v = z + Array(repeating: 0, count: max(0, 10 - z.count))
        return (v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8], v[9])
    }

    /// Triggers back to normal (the stream ended or the controllers were set up again).
    private func resetTriggers() {
        for ds in triggersSet.values { ds.leftTrigger.setModeOff(); ds.rightTrigger.setModeOff() }
        let had = !triggersSet.isEmpty || hostRaw != [nil, nil]
        triggersSet = [:]
        hostRaw = [nil, nil]
        // The profile's own trigger effects (if any) come back.
        if had { DualSenseEffects.shared.hostControls = false }
    }
}

/// Keys from the stream window to the host.
@MainActor final class StreamKeyboard {
    /// Keys held on the host: the Windows code, plus `extendedBit` for an extended key, so Return and
    /// keypad Enter (both 0x0D) are tracked, and released, separately.
    private var held = Set<Int>()
    private static let extendedBit = 0x1_0000
    var input: StreamProfile.Input
    init(input: StreamProfile.Input) { self.input = input }

    /// The host key for a Mac key code: its Windows code, with `extendedBit` set for an extended key.
    private func windowsKey(_ mac: Int) -> Int? {
        var k = mac
        if input.swapOptionCommand {
            switch mac { case 0x37: k = 0x3A; case 0x36: k = 0x3D; case 0x3A: k = 0x37; case 0x3D: k = 0x36; default: break }
        }
        guard let vk = StreamKeys.windowsKey(k), vk != 0xFF else { return nil }
        if !input.commandAsWindowsKey, vk == 0x5B || vk == 0x5C { return nil }
        return StreamKeys.isExtended(mac: k, windows: vk) ? vk | Self.extendedBit : vk
    }

    /// Sends a host key (see `windowsKey`), adding `MODIFIER_EXTENDED` for an extended key. The core removes
    /// that flag for hosts that aren't Sunshine; Sunshine versions that don't know it ignore it.
    private func send(_ key: Int, down: Bool, _ modifiers: Int8) {
        let vk = key & 0xFFFF
        var m = modifiers
        if key & Self.extendedBit != 0 { m |= Int8(MODIFIER_EXTENDED) }
        streamSendKey(Int16(bitPattern: UInt16(0x8000 | vk)), Int8(down ? KEY_ACTION_DOWN : KEY_ACTION_UP), m)
    }

    private func modifiers(_ f: NSEvent.ModifierFlags) -> Int8 {
        var m: Int32 = 0
        if f.contains(.shift) { m |= MODIFIER_SHIFT }
        if f.contains(.control) { m |= MODIFIER_CTRL }
        if f.contains(input.swapOptionCommand ? .command : .option) { m |= MODIFIER_ALT }
        if input.commandAsWindowsKey, f.contains(input.swapOptionCommand ? .option : .command) { m |= MODIFIER_META }
        return Int8(m)
    }

    func key(_ e: NSEvent, down: Bool) {
        guard let key = windowsKey(Int(e.keyCode)) else { return }
        if down { held.insert(key) } else { held.remove(key) }
        send(key, down: down, modifiers(e.modifierFlags))
    }

    /// A modifier changed. Each key's flagsChanged events alternate press and release, so a held key is
    /// being released; the flags confirm a press (so a missed event can't leave it stuck down).
    func flags(_ e: NSEvent) {
        let code = Int(e.keyCode), f = e.modifierFlags
        let flag: NSEvent.ModifierFlags
        switch code {
        case 0x38, 0x3C: flag = .shift
        case 0x3B, 0x3E: flag = .control
        case 0x3A, 0x3D: flag = .option
        case 0x37, 0x36: flag = .command
        case 0x39:
            // Caps Lock reports its lock state: send a press and a release each time it changes.
            if let key = windowsKey(code) { send(key, down: true, 0); send(key, down: false, 0) }
            return
        default: return
        }
        guard let key = windowsKey(code) else { return }
        let down = !held.contains(key) && f.contains(flag)
        if down { held.insert(key) } else { held.remove(key) }
        send(key, down: down, modifiers(f))
    }

    /// Lets go of everything (the window lost focus while keys were down).
    func releaseAll() {
        for key in held { send(key, down: false, 0) }
        held = []
    }

    /// A Mac key code from a Nokcandu profile (it outputs Mac key codes).
    func profileKey(_ mac: Int, _ down: Bool) {
        guard let key = windowsKey(mac) else { return }
        if down { held.insert(key) } else { held.remove(key) }
        send(key, down: down, heldModifiers)
    }

    /// The modifiers among the keys held (a profile's keys have no Mac event flags), so a mapped Ctrl
    /// with a mapped arrow arrives as Ctrl+arrow.
    private var heldModifiers: Int8 {
        let held = Set(self.held.map { $0 & 0xFFFF })
        var m: Int32 = 0
        if held.contains(0xA0) || held.contains(0xA1) { m |= MODIFIER_SHIFT }
        if held.contains(0xA2) || held.contains(0xA3) { m |= MODIFIER_CTRL }
        if held.contains(0xA4) || held.contains(0xA5) { m |= MODIFIER_ALT }
        if held.contains(0x5B) || held.contains(0x5C) { m |= MODIFIER_META }
        return Int8(m)
    }
}

/// macOS's own keyboard shortcuts (⌘Tab, ⌘Space, ⌃←/⌃→, Mission Control, screenshots…), turned off while a stream
/// is in front so their keys reach the stream window and go to the host. The same switch SDL uses to grab the
/// keyboard (moonlight-qt's "Capture system keyboard shortcuts"); macOS keeps it per connection to the window server,
/// so the shortcuts come back by themselves if Nokcandu quits or crashes. Needs no permission.
@MainActor enum StreamSystemShortcuts {
    private typealias Connection = @convention(c) () -> Int32
    private typealias SetMode = @convention(c) (Int32, Int32) -> Int32
    private static let functions: (Connection, SetMode)? = {
        guard let h = dlopen("/System/Library/Frameworks/ApplicationServices.framework/ApplicationServices", RTLD_LAZY),
              let c = dlsym(h, "CGSMainConnectionID") ?? dlsym(h, "_CGSDefaultConnection"),
              let m = dlsym(h, "CGSSetGlobalHotKeyOperatingMode") else { return nil }
        return (unsafeBitCast(c, to: Connection.self), unsafeBitCast(m, to: SetMode.self))
    }()
    private static var off = false

    /// Off (the stream has them) or back on. Accessibility shortcuts (⌥⌘F5 and the like) always stay with the Mac.
    static func capture(_ on: Bool) {
        guard on != off, let f = functions else { return }
        let enable: Int32 = 0, allButUniversalAccess: Int32 = 2
        let rc = f.1(f.0(), on ? allButUniversalAccess : enable)
        off = on && rc == 0
        StreamLog.shared.add("Mac shortcuts \(on ? "go to the host" : "back on the Mac")\(rc == 0 ? "" : " (failed: \(rc))")")
    }
}

/// The pad engine's mouse buttons to GameStream's.
enum StreamMouseButtons {
    static func from(engine b: Int) -> Int32 {
        switch b { case 0: BUTTON_LEFT; case 1: BUTTON_RIGHT; case 2: BUTTON_MIDDLE; case 3: BUTTON_X1; case 4: BUTTON_X2; default: BUTTON_LEFT }
    }
    static func from(mac n: Int) -> Int32 {
        switch n { case 0: BUTTON_LEFT; case 1: BUTTON_RIGHT; case 2: BUTTON_MIDDLE; case 3: BUTTON_X1; case 4: BUTTON_X2; default: 0 }
    }
}

/// Where DesktopPad sends a profile's output while a stream window is in front.
@MainActor protocol StreamPadRoute: AnyObject {
    /// The Nokcandu profile the stream uses, or nil for the controller as it is.
    var profileID: String? { get }
    /// Refreshes the shared routing snapshot when Use Everywhere/profile definitions change.
    @discardableResult func refreshControllerProfile(profiles: [PadProfiles.Profile]) -> Bool
    /// The stream window is the key window of the active app.
    var isFront: Bool { get }
    /// With a profile and Multiple controllers on: only the first controller goes through the profile (player
    /// one); the others are sent to the host as themselves, players two and up.
    var otherControllersAsPlayers: Bool { get }
    /// Points the other players' controllers back at the stream (after the profile's controller was set up).
    func rearmOtherPlayers()
    func padButton(_ b: Int, _ down: Bool)
    func padAxis(_ a: Int, _ v: Int)
    func key(_ mac: Int, _ down: Bool)
    func mouseButton(_ b: Int, _ down: Bool)
    func mouseMove(_ dx: Int, _ dy: Int)
    func absoluteMouse(_ point: CGPoint)
    /// Where a point on the Mac's screen (points from the main display's top left) falls in the stream's picture,
    /// 0…1 across and down; nil when it isn't over the stream's window.
    func pictureFraction(forScreenPoint p: CGPoint) -> CGPoint?
    func wheel(_ clicks: Int)
    /// Sideways: + right, − left.
    func hwheel(_ clicks: Int)
    func text(_ s: String)
}

/// Sends a key and records the first few (and every failure) in the stream log.
@discardableResult func streamSendKey(_ code: Int16, _ action: Int8, _ modifiers: Int8) -> Int32 {
    let rc = LiSendKeyboardEvent(code, action, modifiers)
    StreamInputLog.note("key \(String(format: "0x%02X", Int(code) & 0xFF)) \(action == Int8(KEY_ACTION_DOWN) ? "down" : "up") mods \(modifiers)", rc)
    return rc
}

/// The first input events of each kind, and any the core refused, for troubleshooting.
enum StreamInputLog {
    nonisolated(unsafe) static var counts: [String: Int] = [:]
    static func reset() { counts = [:] }
    static func note(_ what: String, _ rc: Int32) {
        let kind = String(what.prefix(while: { $0 != " " }))
        let n = (counts[kind] ?? 0) + 1
        counts[kind] = n
        if n <= 5 || rc != 0 { StreamLog.shared.add("Input: \(what) → \(rc)") }
    }
}
