import AppKit
import GameController
import ApplicationServices
import NokcanduCore
import NokcanduPadEngine

/// Nokcandu's controller remapping. Whatever app is in front gets its profile: a Nokcandu game uses the profile
/// chosen on its page ("Controller as it is" leaves the controller alone), any other app uses its own choice
/// (Settings), and everything else the Mac profile when that's on. Keys and clicks go to macOS like a real
/// keyboard and mouse (Accessibility permission); a Nokcandu game's mouse movement goes straight into the game,
/// the same way raw mouse capture works, so aiming stays exact. Controller-button outputs don't apply here (the
/// game sees the real controller, unless it's hidden from the game's Windows environment).
@MainActor
final class DesktopPad: ObservableObject {
    static let shared = DesktopPad()

    /// A stream window in front: the profile its stream chose maps the controller, and everything the profile
    /// outputs (controller, keys, mouse, scrolling, typed text) goes to the host instead of this Mac.
    weak var stream: StreamPadRoute? { didSet { evaluate(force: true) } }
    private var streaming: Bool { stream?.isFront == true }
    /// A Nokcandu game or a stream is in front.
    var playing: Bool { streaming || gameInFront }
    private var gameInFront = false

    static let onKey = "desktopPadOn", profileKey = "desktopPadProfile", rulesKey = "desktopPadApps", masterKey = "padProfilesOff"
    static let controllerRulesKey = "desktopPadControllers", calibrateKeyKey = "padCalibrateShortcut"
    /// Controller name → the profile the Mac uses while it's connected.
    @Published var controllerRules: [String: String] = (UserDefaults.standard.dictionary(forKey: controllerRulesKey) as? [String: String]) ?? [:] {
        didSet { UserDefaults.standard.set(controllerRules, forKey: Self.controllerRulesKey); evaluate(force: true) }
    }
    /// A keyboard shortcut that calibrates the gyro (key code and modifier flags), anywhere.
    @Published var calibrateShortcut: [Int]? = UserDefaults.standard.array(forKey: calibrateKeyKey) as? [Int] {
        didSet { UserDefaults.standard.set(calibrateShortcut, forKey: Self.calibrateKeyKey); if started { watchShortcut() } }
    }
    /// Windows games' controller drivers watch this file: touching it calibrates there too.
    static var calibrateFile: URL { NokPaths.support.appendingPathComponent("controller-calibrate") }
    @Published var on: Bool = UserDefaults.standard.bool(forKey: onKey) { didSet { UserDefaults.standard.set(on, forKey: Self.onKey); evaluate() } }
    @Published var profileID: String? = UserDefaults.standard.string(forKey: profileKey) { didSet { UserDefaults.standard.set(profileID, forKey: Self.profileKey); evaluate(force: true) } }
    /// App bundle id → profile id, or "off".
    @Published var rules: [String: String] = (UserDefaults.standard.dictionary(forKey: rulesKey) as? [String: String]) ?? [:] {
        didSet { UserDefaults.standard.set(rules, forKey: Self.rulesKey); evaluate(force: true) }
    }
    /// Every profile on or off (the quick switch in the menu bar, for playing something Nokcandu doesn't know).
    @Published var enabled: Bool = !FileManager.default.fileExists(atPath: DesktopPad.offFile.path) {
        didSet {
            // A file too, so the part inside each game (Wine's controller driver) stops as well.
            if enabled { try? FileManager.default.removeItem(at: Self.offFile) }
            else { try? NokPaths.ensure(NokPaths.support); FileManager.default.createFile(atPath: Self.offFile.path, contents: Data()) }
            evaluate(force: true)
        }
    }
    static var offFile: URL { NokPaths.support.appendingPathComponent("controller-profiles-off") }
    /// One profile for everything until it's switched off (streaming, say), whatever is in front — games included.
    @Published var everywhereID: String? = (try? String(contentsOf: DesktopPad.everywhereFile, encoding: .utf8))?.trimmingCharacters(in: .whitespacesAndNewlines).nilIfEmptyPad {
        didSet {
            // A file too, with the profile compiled next to it: games then run it in Wine's controller driver instead of
            // their own.
            PadProfiles.writeEverywhereMap(id: everywhereID, all: PadProfiles.profiles())
            if let id = everywhereID {
                try? NokPaths.ensure(NokPaths.support); try? Data(id.utf8).write(to: Self.everywhereFile, options: .atomic)
                if let p = PadProfiles.profiles().first(where: { $0.id == id }) { PadHUD.shared.show("\(p.name) everywhere", symbol: "gamecontroller.fill") }
            } else {
                try? FileManager.default.removeItem(at: Self.everywhereFile)
                if oldValue != nil { PadHUD.shared.show("Profiles back to normal", symbol: "gamecontroller") }
            }
            evaluate(force: true)
            // The everywhere profile's emulated controller decides Wine's route too (applied while each game is closed).
            let envs = KeyRemap.environments(games)
            Task.detached(priority: .utility) { envs.forEach { Controllers.refresh(contents: $0) } }
            NotificationCenter.default.post(name: .padProfilesChanged, object: nil)
        }
    }
    static var everywhereFile: URL { PadProfiles.everywhereFile }
    /// The library, to recognise Nokcandu games in front.
    var games: [InstalledGame] = [] { didSet { evaluate() } }
    /// The front app's Wine process when it's a Nokcandu game (its movement goes into the game).
    private var gamePID: pid_t = 0
    private var sock: Int32 = -1
    /// What's happening now, for the menu and Settings.
    @Published private(set) var status = "Off"
    /// The profile applying right now (nil: none), and where it applies.
    @Published private(set) var activeID: String?
    @Published private(set) var activeWhere = ""
    /// The profile applying to what's being played (a game, an app, a stream, Everywhere), kept while Nokcandu's own
    /// window is in front, so the toolbar can show it and open it with one click. nil: none.
    @Published private(set) var played: (id: String, name: String, where: String, icon: Controllers.Family??, kind: PlayedKind)?
    /// Where the profile in use comes from, so the toolbar can switch it there.
    enum PlayedKind: Equatable {
        case stream(hostID: String, profileID: String), everywhere, game(String), app(String), mac
        /// Chosen for one particular controller (its own setting decides): the toolbar only opens it.
        case other
    }
    @Published private(set) var trusted = AXIsProcessTrusted()

    @Published var diagnosticsEnabled = false { didSet {
        lastDiagnosticTick = nil
        ControllerReportDiagnostics.shared.enabled = diagnosticsEnabled
    } }
    private(set) var diagnosticTimings: [String: PadTimingStatistics] = [:]
    private var lastDiagnosticTick: Double?
    private(set) var diagnosticCounts: [String: Int] = [:]
    private(set) var lastGyroReceipt: TimeInterval?
    private func diagnostic(_ name: String) {
        if diagnosticsEnabled { diagnosticCounts[name, default: 0] += 1 }
    }

    func resetDiagnostics() {
        ControllerReportDiagnostics.shared.reset()
        diagnosticCounts = [:]; diagnosticTimings = [:]
        lastGyroReceipt = nil; lastDiagnosticTick = nil
    }
    private func finishTiming(_ name: String, started: Double?) {
        guard diagnosticsEnabled, let started else { return }
        diagnosticTimings[name, default: PadTimingStatistics()].record(seconds: Self.now() - started)
    }

    private var engine: OpaquePointer?
    private var compiled = ""
    /// The profile's joysticks, pedals, other controllers… into the same engine.
    private lazy var feed = DeviceFeed { DesktopPad.shared.engine }
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    private var hadMainController = false
    private var sourceState = PadSourceState()
    private var lastButtons: [Int: Bool] = [:], lastAxes: [Int: Int] = [:]
    private var flags: CGEventFlags = []
    private var keyboardState = PadKeyboardState()
    private var mouseState = PadMouseButtons()
    private var socketMouseState = PadMouseSocketRoute()
    private var buttonsDown: Set<Int> { mouseState.held.union(socketMouseState.held) }
    private var runtimePID: pid_t = 0
    private var lifecycleObservers: [NSObjectProtocol] = []
    private var started = false
    /// A Nokcandu game in front whose own profile is running inside it (its process wrote pad-active).
    static func gameUsesOwnProfile(_ app: NSRunningApplication?) -> Bool {
        guard let app, let url = app.bundleURL?.resolvingSymlinksInPath() else { return false }
        let path = url.path
        let host: String
        if let r = path.range(of: "/Contents/SharedSupport/GameApp/") { host = String(path[..<r.lowerBound]) + "/Contents" }
        else { host = path + "/Contents" }
        guard let text = try? String(contentsOfFile: host + "/SharedSupport/nokcandu/pad-active", encoding: .utf8),
              let pid = Int32(text.split(separator: "\n").first ?? "") else { return false }
        return pid > 0 && pid == app.processIdentifier
    }

    func start() {
        guard !started else { return }
        started = true
        Task.detached(priority: .background) { PadSocketLeftovers.removeAll() }
        GCController.shouldMonitorBackgroundEvents = true
        ControllerDevices.shared.start()
        let nc = NotificationCenter.default
        observers.append(nc.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { _ in MainActor.assumeIsolated { DesktopPad.shared.attach(); DesktopPad.shared.evaluate() } })
        observers.append(nc.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { _ in MainActor.assumeIsolated { DesktopPad.shared.attach(); DesktopPad.shared.evaluate() } })
        watchShortcut()
        observers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { DesktopPad.shared.frontCache.at = -1; DesktopPad.shared.evaluate() }
            // A game says it uses its own profile a moment after it comes to the front.
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.6) { DesktopPad.shared.evaluate() }
        })
        observers.append(nc.addObserver(forName: .hidDevicesChanged, object: nil, queue: .main) { _ in MainActor.assumeIsolated { DesktopPad.shared.attach() } })
        observers.append(nc.addObserver(forName: .padProfilesChanged, object: nil, queue: .main) { _ in MainActor.assumeIsolated { DesktopPad.shared.evaluate(force: true) } })
        attach()
        watchRealMouse()
        PadCapture.shared.releaseOutputs = { [weak self] in
            if let e = self?.engine { pe_release_outputs(e, Self.now()) }
        }
        PadCapture.shared.start()
        lifecycleObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.willSleepNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { if let e = DesktopPad.shared.engine { pe_release_all(e, Self.now()) } }
        })
        // Waking up: anything still held from before sleep is let go (a button the controller lost while asleep).
        lifecycleObservers.append(NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didWakeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated { if let e = DesktopPad.shared.engine { pe_release_all(e, Self.now()) } }
        })
        releaseLeftHeld()
        evaluate()
    }

    func askForAccess() {
        let opts = [kAXTrustedCheckOptionPrompt.takeUnretainedValue() as String: true] as CFDictionary
        trusted = AXIsProcessTrustedWithOptions(opts)
    }

    /// The Nokcandu game a running app belongs to: the game's app itself, its program inside a launcher
    /// (…/SharedSupport/GameApp/<Game>.app), or a Mac game.
    func game(for app: NSRunningApplication?) -> InstalledGame? {
        guard let url = app?.bundleURL?.resolvingSymlinksInPath() else { return nil }
        if let wrapper = PadApplicationTarget.helperHost(url) {
            let host = wrapper.appendingPathComponent("Contents").standardizedFileURL
            let name = url.deletingPathExtension().lastPathComponent
            return games.first { $0.name == name && WineTools.hostContents(for: $0)?.resolvingSymlinksInPath().standardizedFileURL == host }
        }
        return games.first { NokPaths.sameApp($0.appURL.path, url) || ($0.native.map { NokPaths.sameApp($0.appPath, url) } ?? false) }
    }

    /// The profile a game uses (nil: the controller as it is).
    static func profile(for g: InstalledGame, all: [PadProfiles.Profile]) -> PadProfiles.Profile? {
        guard let c = KeyRemap.gameContents(for: g) else { return nil }
        let shared = KeyRemap.isShared(g)
        if let owner = PadProfiles.ownSource(contents: c, shared: shared, inheritedHost: KeyRemap.contents(for: g)),
           let pending = PadProfileEdits.shared.own(contents: owner) { return pending }
        if shared, PadProfiles.choice(contents: c, shared: true) == .sameAsLauncher {
            return KeyRemap.contents(for: g).flatMap { PadProfiles.effective(contents: $0, all: all) }
        }
        return PadProfiles.effective(contents: c, shared: shared, all: all)
    }

    /// Picks the profile for the app in front (or none) and (re)builds the engine when it changes.
    private var steamSource = false
    /// The profile in use reads the Steam Controller itself.
    var readsSteamController: Bool { steamSource }
    /// The profile in use's Game rumble strength (0…1).
    /// The profile's own game rumble, nil for the default (which depends on the controller).
    private var gameRumbleSetting: Double?
    var gameRumble: Double {
        gameRumbleSetting ?? PadProfiles.Profile.defaultGameRumble(originalSteamController: steamSource && SteamControllerUSB.shared.model != .steam2026)
    }
    var suppliesSteamHaptics: Bool { steamSource && engine != nil }
    private let steamReaderID = UUID()
    /// Each layer's pad settings, [left, right], by the engine's layer number (0: base).
    /// The running profile's labels, which name the Steam Controller's inputs (see `State.labeled(as:)`).
    private var steamLabels: Controllers.Family?
    private var steamPads: [[PadSteamTrackpadSettings]] = [[PadSteamTrackpadSettings(), PadSteamTrackpadSettings()]]
    private var steamPadLayer = 0

    // MARK: For the controller overlay

    /// The profile mapping the controller, for the overlay's labels (merged layers, by the engine's numbering).
    struct OverlayProfile {
        let name: String
        let layers: [(name: String, bindings: [PadProfiles.Input: PadProfiles.Binding])]
        let gyro: [PadProfiles.Gyro]
        let sticks: [[PadProfiles.Stick]]
        let macros: [String: String], menus: [String: String]
    }
    @Published private(set) var overlayProfile: OverlayProfile?
    @Published private(set) var overlayLayer = 0
    /// The gyro steering wheel now: turn (degrees, right +), full lock and straight range; nil when not a wheel.
    func wheelState() -> (angle: Double, lock: Double, dead: Double)? {
        guard let e = engine else { return nil }
        var a = 0.0, l = 45.0, d = 2.0
        return pe_wheel_state(e, &a, &l, &d) ? (a, l, d) : nil
    }
    /// The trackpads' settings in a layer (zones, edge, directions).
    func overlayPads(layer: Int) -> [PadSteamTrackpadSettings] { steamPads[min(max(0, layer), steamPads.count - 1)] }
    /// What's held right now among the inputs that aren't physical buttons (trackpad zones, directions and edges,
    /// stick directions, tilt), and what's toggled on.
    func overlayLive() -> (held: Set<PadProfiles.Input>, toggled: Set<PadProfiles.Input>) {
        guard let e = engine else { return ([], []) }
        var held = Set<PadProfiles.Input>()
        for i in PadProfiles.Input.allCases where i.isVirtual || Self.overlayZoneInputs.contains(i) {
            if pe_input_held(e, pe_input_named(i.rawValue)) { held.insert(i) }
        }
        var buf = [Int32](repeating: 0, count: 64)
        let n = Int(pe_toggled_inputs(e, &buf, 64))
        let toggled = Set(buf.prefix(n).compactMap { PadProfiles.Input(rawValue: String(cString: pe_input_name($0))) })
        return (held, toggled)
    }
    private static let overlayZoneInputs: Set<PadProfiles.Input> = Set(PadProfiles.Input.allCases.filter { i in
        let r = i.rawValue
        return r.hasPrefix("lp") || r.hasPrefix("rp") || r.hasPrefix("ls") && r.count > 2 || r.hasPrefix("rs") && r.count > 2 || r.hasPrefix("tilt") || r.hasPrefix("tz") || r.hasPrefix("tc")
    })
    private var steamLeftSettings: PadSteamTrackpadSettings { steamPads[min(steamPadLayer, steamPads.count - 1)][0] }
    private var steamRightSettings: PadSteamTrackpadSettings { steamPads[min(steamPadLayer, steamPads.count - 1)][1] }
    /// A layer with pad settings of its own took over (or gave them back): start the pads afresh.
    private func steamPadLayerChanged(_ layer: Int) {
        let old = steamPads[min(steamPadLayer, steamPads.count - 1)]
        steamPadLayer = layer
        guard steamPads[min(layer, steamPads.count - 1)] != old else { return }
        resetAdvancedTouch()
        if let e = engine {
            for side in 0..<2 { for input in steamZones[side].held { pe_pad_zone(e, pe_input_named(input.rawValue), false, Self.now()) } }
        }
        steamRightMotion.reset(); steamLeftMotion.reset(); steamZones[0].reset(); steamZones[1].reset()
        edgeFeels = [PadEdgeFeel(), PadEdgeFeel()]; edgeGlides = [PadEdgeGlide(), PadEdgeGlide()]
    }
    private var steamRightMotion = PadSteamTrackpad()
    private var steamLeftMotion = PadSteamTrackpad()
    private var steamZones = [PadSteamPadZones(), PadSteamPadZones()]
    private var steamTaps = [PadSteamTap(), PadSteamTap()]
    /// Whether each pad's touch is firm enough to count (Pressure needed, on pads that report pressure).
    private var steamPressure = [PadTouchPressure(), PadTouchPressure()]
    /// Mouse-like stick pads, and the last report's buttons and axes so the 4 ms timer can update the stick
    /// between reports (a resting finger or a coasting flick).
    private var steamVelocity = [PadVelocityStick(), PadVelocityStick()]
    private var lastSteamReport: (state: SteamControllerReport.State, buttons: Set<Int>, axes: [Int: Int])?
    private func steamAxes(_ base: [Int: Int], state: SteamControllerReport.State) -> [Int: Int] {
        var axes = base
        for side in 0..<2 where (side == 0 ? steamLeftSettings : steamRightSettings).mode == .velocityStick {
            let settings = side == 0 ? steamLeftSettings : steamRightSettings
            PadVelocityStick.apply(steamVelocity[side].vector(settings), side: side, to: &axes, state: state)
        }
        return axes
    }
    private func resetVelocity() { steamVelocity = [PadVelocityStick(), PadVelocityStick()]; lastSteamReport = nil }
    private var steamDials = [PadSteamDial(), PadSteamDial()]
    private var absolutePointer:CGPoint?
    private var gestures = [PadGestureRecognizer(),PadGestureRecognizer()]
    private var gestureHolds: [(input: PadProfiles.Input, until: Double)?] = [nil,nil]
    var gestureRecorder: UUID?
    func releaseForGestureRecording() { if let engine { pe_release_all(engine,Self.now()) }; steamLeftMotion.reset(); steamRightMotion.reset(); edgeGlides = [PadEdgeGlide(), PadEdgeGlide()]; resetAdvancedTouch() }
    private func resetAdvancedTouch() {
        if let engine {
            for hold in gestureHolds.compactMap({$0}) { pe_pad_zone(engine,pe_input_named(hold.input.rawValue),false,Self.now()) }
        }
        gestures = [PadGestureRecognizer(),PadGestureRecognizer()]; gestureHolds = [nil,nil]; absolutePointer = nil
    }
    private func advancedTouch(_ side: Int, down: Bool, pad: SteamControllerReport.Point, settings: PadSteamTrackpadSettings, engine: OpaquePointer, now: Double) {
        let point = settings.normalizedTouch(x:pad.x,y:pad.y)
        if settings.mode == .absolute, down, !pe_menu_absolute(engine,Double(point.x),Double(point.y)) {
            absoluteMouse(x:Double(point.x), y:settings.invertY ? 1-Double(point.y):Double(point.y), region:settings.region ?? PadMouseRegion())
        }
        guard settings.mode == .gestures else { gestures[side].reset(); return }
        if let path = gestures[side].update(down:down,x:Double(point.x),y:Double(point.y),stroke:settings.gestureStroke ?? 0.18),
           let match = PadGestureRecognizer.match(path,patterns:settings.gesturePatterns ?? ["U","D","L","R"],tolerance:settings.gestureTolerance ?? 0) {
            if let hold = gestureHolds[side] { pe_pad_zone(engine,pe_input_named(hold.input.rawValue),false,now) }
            let input = PadProfiles.Input.padGesture(side,match)
            gestureHolds[side] = (input,now+0.035); pe_pad_zone(engine,pe_input_named(input.rawValue),true,now)
        }
    }
    private func absoluteMouse(x:Double,y:Double,region:PadMouseRegion) {
        if streaming {
            if let point = region.point(x:x,y:y) { stream?.absoluteMouse(point) }
            return
        }
        guard trusted, let cursor = CGEvent(source:nil)?.location else { return }
        let top = NSScreen.screens.first?.frame.maxY ?? 0
        let screen = NSScreen.screens.map { CGRect(x:$0.frame.minX,y:top-$0.frame.maxY,width:$0.frame.width,height:$0.frame.height) }.first { $0.contains(cursor) }
        let now = Self.now()
        if windowCache.pid != runtimePID || now-windowCache.at > 0.5 { windowCache = (runtimePID,gameWindow(runtimePID),now) }
        let window = windowCache.rect.map { CGRect(x:$0.minX,y:$0.minY+28,width:$0.width,height:max(1,$0.height-28)) }
        guard let surface = region.target == .window ? window : screen,
              let target = region.point(x:x,y:y,in:surface) else { return }
        let dx = Int((target.x-cursor.x).rounded()),dy = Int((target.y-cursor.y).rounded())
        absolutePointer = target
        guard dx != 0 || dy != 0, let event = PadMouseEvent.movement(at:target,dx:dx,dy:dy,heldButtons:buttonsDown,flags:flags) else { return }
        pointerContinuity.posted(target,at:now); event.post(tap:.cghidEventTap)
    }
    /// What each pad's current tap pressed (its plain tap or a zone's), so the same one is let go.
    private var steamTapInputs: [PadProfiles.Input?] = [nil, nil]
    private var steamZoneClicks = [PadSteamZoneRouter(), PadSteamZoneRouter()]
    /// A pad's direction and edge inputs, held or let go as the finger moves.
    private func steamPadZones(_ side: Int, down: Bool, pad: SteamControllerReport.Point, settings: PadSteamTrackpadSettings, engine e: OpaquePointer, now: Double) {
        let before = steamZones[side].held
        let after = steamZones[side].update(side: side, down: down, x: Double(pad.x), y: Double(pad.y), settings: settings)
        for input in before.symmetricDifference(after) { pe_pad_zone(e, pe_input_named(input.rawValue), after.contains(input), now) }
        // The edge has haptics of its own (under Edge); updated on lift too, so lifting never counts as leaving.
        let edgeInput = PadProfiles.Input.padEdge(side)
        let edgeStrength = edgeFeels[side].update(held: after.contains(edgeInput), touching: down, at: now, settings: settings)
        // A pulse as the finger moves onto a key or off one (not when it lifts): one per report, the stronger wins.
        guard down else { return }
        let keysBefore = before.subtracting([edgeInput]), keysAfter = after.subtracting([edgeInput])
        let onto = keysAfter.subtracting(keysBefore).isEmpty ? 0 : settings.keyEnterHaptic ?? 0
        let off = keysBefore.subtracting(keysAfter).isEmpty ? 0 : settings.keyLeaveHaptic ?? 0
        let strength = max(onto, off, edgeStrength)
        if strength > 0, !SteamControllerUSB.shared.tick(side: side, strength: strength), edgeStrength > 0 { edgeFeels[side].missed(edgeStrength, at: now) }
    }
    /// Each pad's edge haptics: a click reaching the edge, one leaving it, pulses while it's held.
    private var edgeFeels = [PadEdgeFeel(), PadEdgeFeel()]
    /// Each pointer pad's Keep moving at the edge.
    private var edgeGlides = [PadEdgeGlide(), PadEdgeGlide()]
    /// Pointer movement from keeping moving at the edge: no movement haptics (the edge has its own).
    private func edgeGlideMouse(_ motion: PadSteamTrackpad.Motion) {
        guard !motion.isEmpty else { return }
        move(motion.x, motion.y, fine: CGVector(dx: motion.fx, dy: motion.fy))
    }
    private var headStickActive = false

    /// The app in front. Every controller report and tick checks it (hundreds of times a second) so output
    /// never goes to the wrong app, and asking macOS each time was the app's biggest cost while playing.
    /// The answer is kept: replaced when an app is activated, and re-asked at most four times a second.
    fileprivate(set) var frontCache: (pid: pid_t, at: Double) = (0, -1)
    var frontPID: pid_t {
        let now = Self.now()
        if now - frontCache.at > 0.25 || now < frontCache.at { frontCache = (NSWorkspace.shared.frontmostApplication?.processIdentifier ?? 0, now) }
        return frontCache.pid
    }

    func evaluate(force: Bool = false) {
        let timingStart = diagnosticsEnabled ? Self.now() : nil
        defer { finishTiming("Profile resolution", started: timingStart) }
        trusted = AXIsProcessTrusted()
        let front = NSWorkspace.shared.frontmostApplication
        frontCache = (front?.processIdentifier ?? 0, Self.now())
        let nextPID = front?.processIdentifier ?? 0
        let focusChanged = runtimePID != nextPID
        if focusChanged { resetVelocity(); resetAdvancedTouch(); edgeFeels = [PadEdgeFeel(), PadEdgeFeel()]; edgeGlides = [PadEdgeGlide(), PadEdgeGlide()]; steamRightMotion.reset(); steamLeftMotion.reset(); steamZones[0].reset(); steamZones[1].reset(); steamTaps = [PadSteamTap(), PadSteamTap()]; steamTapInputs = [nil, nil]; steamZoneClicks = [PadSteamZoneRouter(), PadSteamZoneRouter()] }
        if focusChanged, let e = engine { pe_release_outputs(e, Self.now()) }
        runtimePID = nextPID
        let id = front?.bundleIdentifier ?? ""
        var chosen: PadProfiles.Profile?
        var kind = PlayedKind.other
        // Profiles particular controllers get here (the game's choices, or elsewhere the controllers' own); the
        // controller in use decides which, and pressing another switches (controllerUsed).
        var nextControllerProfiles: [String: String] = [:]

        let all = PadProfileEdits.shared.profiles(PadProfiles.profiles())
        let routingChanged = stream?.refreshControllerProfile(profiles: all) ?? false
        let force = force || routingChanged
        let g = game(for: front)
        if front?.processIdentifier != getpid() {
            lastOutside = (g, id, front?.localizedName); lastWasStream = false
            lastContext = PadContext(game: g.map { ($0.name, KeyRemap.gameContents(for: $0), Self.profile(for: $0, all: all)?.id) }, appName: front?.localizedName,
                                     appRule: rules[id], everywhere: everywhereID, macDefault: on ? profileID : nil, macOn: on, enabled: enabled)
        }
        if gameInFront != (g != nil) { gameInFront = g != nil }
        if !playing { Notifier.shared.playingEnded() }
        FocusWhilePlaying.shared.playing(playing)
        gamePID = g != nil && g?.native == nil ? (front?.processIdentifier ?? 0) : 0
        let features = AppFeatures.current
        if !features.allowsProfile(forGame: g != nil, inStream: streaming) {
            status = "Remapping hidden"
        } else if let s = stream, s.isFront {
            chosen = s.profileID.flatMap { pid in all.first { $0.id == pid } }
            if let r = StreamsModel.shared.running { kind = .stream(hostID: r.hostID, profileID: r.profileID) }
            status = chosen.map { "Stream: \($0.name)" } ?? "Stream: controller as it is"
        } else {
            let r = resolve(game: g, bundleID: id, appName: front?.localizedName, all: all)
            chosen = r.chosen; kind = r.kind; status = r.status; nextControllerProfiles = r.controllerProfiles
        }
        controllerProfiles = nextControllerProfiles
        // "Each controller uses its own profile at the same time" (Controllers): where a controller's own profile
        // applies (the Mac, no game, stream, Everywhere or app rule), the other controllers with one run theirs
        // beside this one. Their input is theirs from now on, so what they held here is let go.
        let macContext = on && enabled && trusted && g == nil && !streaming && everywhereID == nil && rules[id] == nil
            && features.allowsProfile(forGame: false, inStream: false)
        if MacControllerSeats.shared.update(active: macContext, mainKey: macContext ? controllerInUse(nextControllerProfiles) : nil,
                                            profiles: nextControllerProfiles, all: all, frontPID: nextPID, force: force) {
            if let e = engine { pe_release_all(e, Self.now()) }
            sourceState = PadSourceState(); lastButtons = [:]; lastAxes = [:]
        }
        if chosen != nil && !trusted && !streaming { status = "Needs Accessibility permission" }
        let wherePlaying: String = everywhereID != nil && chosen?.id == everywhereID ? "Everywhere" : g?.name ?? (rules[id] != nil ? (front?.localizedName ?? "") : "On the Mac")
        if activeID != chosen?.id { activeID = chosen?.id }
        let nokcanduInFront = front?.processIdentifier == getpid()
        // The toolbar's profile: what's in front, a stream included. While Nokcandu's own window is in front, the
        // last game or app used, resolved again with the settings as they are now, so a profile switched off or
        // changed here shows at once (it used to keep the last one until another app came to the front).
        var next: (id: String, name: String, where: String, icon: Controllers.Family??, kind: PlayedKind)?
        if streaming { lastWasStream = true }
        if !enabled && !streaming { next = nil }
        else if streaming || !nokcanduInFront {
            next = chosen.map { (id: $0.id, name: $0.name, where: streaming ? "Stream" : wherePlaying, icon: ControllerIcon.chosen($0), kind: kind) }
        } else if lastWasStream && stream != nil {
            next = played  // Back from the stream's window while it runs: the stream's profile stays.
        } else {
            let last = lastOutside ?? (nil, "", nil)
            let r = features.allowsProfile(forGame: last.game != nil, inStream: false)
                ? resolve(game: last.game, bundleID: last.bundleID, appName: last.appName, all: all) : Resolution()
            next = r.chosen.map { (id: $0.id, name: $0.name, where: r.place, icon: ControllerIcon.chosen($0), kind: r.kind) }
        }
        if next?.id != played?.id || next?.name != played?.name || next?.where != played?.where || next?.icon != played?.icon || next?.kind != played?.kind { played = next }
        // A profile that presents its controller as another one to Mac apps too: a virtual controller, while a Mac app
        // (not a Nokcandu Windows game, whose Wine driver presents it) is in front and no stream is.
        let macIdentity = chosen.flatMap { p -> PresentedController? in
            guard g == nil, !streaming else { return nil }
            return PadProfiles.top(p, all: all, \.presentAs)
        }
        MacVirtualControllers.shared.configure(macIdentity)
        // The real controller is taken from macOS (no double input) while a Mac app in front gets the profile's
        // virtual controller, or a profile that sends only its own mappings. Never for Nokcandu's Windows games (their
        // Wine driver reads the controller), streams, Nokcandu itself (the editor tests the controller) or a profile
        // reading the Steam Controller directly.
        takeoverRoutings = chosen.flatMap { p -> [PadProfiles.RoutingMode]? in
            guard trusted, !streaming, g == nil || g?.native != nil, front?.processIdentifier != getpid(),
                  PadProfiles.top(p, all: all, \.controllerSource) != .steamUSB else { return nil }
            return PadProfiles.merged(p, all: all).layers.indices.map { PadProfiles.routing(p, all: all, layer: $0) }
        }
        updateTakeover(layerChange: false)
        if activeWhere != wherePlaying { activeWhere = wherePlaying }
        PadHeadTracking.shared.configure(profileID: trusted ? chosen?.id : nil,
            settings: chosen.flatMap { trusted ? PadProfiles.headMotion($0, all: all) : nil })
        let nextSteamSource = chosen.map { (trusted || streaming) && PadProfiles.top($0, all: all, \.controllerSource) == .steamUSB } ?? false
        let sourceChanged = nextSteamSource != steamSource
        let padLayers: [String?] = chosen.map { p in PadProfiles.merged(p, all: all).layers.enumerated().map { $0.offset == 0 ? nil : $0.element.name } } ?? [nil]
        let nextPads = padLayers.map { layer in (0..<2).map { side in chosen.map { PadProfiles.steamTrackpad(side, profile: $0, all: all, layer: layer) } ?? PadSteamTrackpadSettings() } }
        if sourceChanged || nextPads != steamPads || force { resetVelocity(); resetAdvancedTouch(); steamRightMotion.reset(); steamLeftMotion.reset(); resetTouchpad() }
        steamPads = nextPads.isEmpty ? [[PadSteamTrackpadSettings(), PadSteamTrackpadSettings()]] : nextPads
        steamSource = nextSteamSource
        steamLabels = chosen.flatMap { PadProfiles.controllerLabelFamily($0, all: all, connected: SteamControllerUSB.shared.model == .steam2026 ? .steam2026 : .valve) }
        // A profile reading the controller itself feeds the Windows game in front (its Wine driver drops the raw one).
        PadFeed.shared.target(nextSteamSource && !streaming && g != nil && g?.native == nil ? g.flatMap { WineTools.hostContents(for: $0) } : nil)
        if !steamSource { SteamControllerUSB.shared.remove(steamReaderID) }
        let text = (chosen != nil && (trusted || streaming)) ? PadProfiles.compile(chosen!, all: all) : ""
        if text == compiled && !force && !sourceChanged {
            if focusChanged {
                // release_all above ends holds/toggles in the old application.
                // Keep this same profile's sensor calibration; destroying the
                // engine here made every window switch discard its gyro bias.
                // Clear source snapshots so the next hardware report can admit
                // physically held inputs to the new foreground application.
                sourceState = PadSourceState(); lastButtons = [:]; lastAxes = [:]
                headStickActive = false
                attach()
                if let e = engine { stateChanged(layer: Int(pe_active_layer(e)), gyro: Int(pe_active_gyro(e))) }
            }
            return
        }
        layerNames = chosen.map { PadProfiles.merged($0, all: all).layers.map(\.name) } ?? []
        overlayProfile = chosen.map { p in
            let m = PadProfiles.merged(p, all: all), ls = PadProfiles.layerSettings(p, all: all)
            return OverlayProfile(name: p.name, layers: m.layers,
                                  gyro: m.layers.enumerated().map { i, l in (i == 0 ? nil : ls[l.name.lowercased()]?.gyro) ?? m.gyro },
                                  sticks: m.layers.enumerated().map { i, l in
                                      let set = i == 0 ? nil : ls[l.name.lowercased()]
                                      return [set?.left ?? m.left, set?.right ?? m.right]
                                  },
                                  macros: Dictionary(PadProfiles.collected(p, all: all, \.macros).map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }),
                                  menus: Dictionary(PadProfiles.collected(p, all: all, \.menus).map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a }))
        }
        let settings = chosen.map { PadProfiles.layerSettings($0, all: all) } ?? [:]
        layerTriggers = chosen.map { PadProfiles.adaptiveTriggers($0, all: all) } ?? []
        applyLayerTriggers(overlayLayer)
        layerColors = layerNames.enumerated().map { i, n in settings[i == 0 ? "base" : n.lowercased()]?.color }
        rumble = chosen.flatMap { PadProfiles.top($0, all: all, \.rumbleOnLayer) } ?? false
        gyroRumble = chosen.flatMap { PadProfiles.top($0, all: all, \.rumbleOnGyro) } ?? false
        gameRumbleSetting = chosen.flatMap { PadProfiles.top($0, all: all, \.gameRumble) }
        layerRumble = (chosen.flatMap { PadProfiles.top($0, all: all, \.layerRumbleStrength) } ?? PadProfiles.Profile.defaultLayerRumble.strength,
                       chosen.flatMap { PadProfiles.top($0, all: all, \.layerRumbleLength) } ?? PadProfiles.Profile.defaultLayerRumble.length)
        menus = chosen.map { Array(PadProfiles.collected($0, all: all, \.menus).prefix(8)) } ?? []
        routineIDs = chosen.map { PadProfiles.routineIDs($0, all: all) } ?? []
        applyLayerLights(layer: 0)
        shownLayer = 0; shownGyro = chosen.map { PadProfiles.merged($0, all: all).gyro.output == .off ? -1 : (PadProfiles.merged($0, all: all).gyro.startsOn ? 1 : 0) } ?? -1
        if !focusChanged && !sourceChanged, let e = engine, text.withCString({ pe_update_profile(e, $0) }) {
            compiled = text
            if routingChanged { attach() } else { applySystemGestures() }   // an edit can map or unmap Home, Share, Options
            stateChanged(layer: Int(pe_active_layer(e)), gyro: Int(pe_active_gyro(e)))
            return
        }
        compiled = text
        feed.set(text.isEmpty ? [] : chosen.map { PadProfiles.devices($0, all: all) } ?? [])
        rebuild()
    }

    /// The gyro's resting reading, kept while the engine is replaced (another profile for the app in front,
    /// an edited profile, a stream starting): it belongs to the controller, not the profile. Losing it here
    /// meant drift until the next measurement. A different controller corrects it after 5 quiet seconds.
    private var gyroBias: [Double]?
    func releaseStreamProfileOutputs() {
        guard streaming, let engine else { return }
        pe_release_all(engine, Self.now())
    }
    /// The gyro's resting reading as the running profile has it (nil: none measured yet), for the editor's test,
    /// which reads the same controller.
    var currentGyroBias: [Double]? {
        var b = [0.0, 0.0, 0.0]
        if let e = engine, pe_calibration_get(e, &b) { return b }
        return gyroBias
    }
    private func keepGyroBias() {
        var b = [0.0, 0.0, 0.0]
        if let e = engine, pe_calibration_get(e, &b) { gyroBias = b }
    }
    private func rebuild() {
        keepGyroBias()
        if let e = engine { pe_release_all(e, Self.now()); pe_destroy(e) }
        engine = nil
        timer?.invalidate(); timer = nil
        lastButtons = [:]; lastAxes = [:]; sourceState = PadSourceState(); headStickActive = false
        steamZones[0].reset(); steamZones[1].reset(); steamTaps = [PadSteamTap(), PadSteamTap()]; steamTapInputs = [nil, nil]; steamZoneClicks = [PadSteamZoneRouter(), PadSteamZoneRouter()]
        guard !compiled.isEmpty else {
            SteamControllerUSB.shared.remove(steamReaderID)
            if let token = napGuard { ProcessInfo.processInfo.endActivity(token); napGuard = nil }
            attach()
            return
        }
        var sink = pe_sink()
        // On the Mac the real controller is still there for the app; a stream gets the mapped controller.
        sink.pad_button = { _, b, d in MainActor.assumeIsolated { DesktopPad.shared.padOut(button: Int(b), d) } }
        sink.pad_axis = { _, a, v in MainActor.assumeIsolated { DesktopPad.shared.padOut(axis: Int(a), Int(v)) } }
        sink.key = { _, k, d in MainActor.assumeIsolated { DesktopPad.shared.key(Int(k), d) } }
        sink.mouse_button = { _, b, d in MainActor.assumeIsolated { DesktopPad.shared.mouse(Int(b), d) } }
        sink.mouse_move = { _, x, y in MainActor.assumeIsolated { DesktopPad.shared.move(Int(x), Int(y)) } }
        sink.wheel = { _, n in MainActor.assumeIsolated { DesktopPad.shared.wheel(Int(n)) } }
        sink.hwheel = { _, n in MainActor.assumeIsolated { DesktopPad.shared.hwheel(Int(n)) } }
        sink.state = { _, l, g in MainActor.assumeIsolated { DesktopPad.shared.stateChanged(layer: Int(l), gyro: Int(g)) } }
        sink.text = { _, t in let s = t.map { String(cString: $0) } ?? ""; MainActor.assumeIsolated { DesktopPad.shared.typeText(s) } }
        sink.menu = { _, m, sl in MainActor.assumeIsolated { DesktopPad.shared.menuChanged(Int(m), Int(sl)) } }
        sink.calibration = { _, p in MainActor.assumeIsolated { PadHUD.shared.calibration(p, manual: pe_calibration_is_manual(DesktopPad.shared.engine)) } }
        engine = compiled.withCString { pe_create($0, sink) }
        if let e = engine, let b = gyroBias { pe_calibration_set(e, b) }
        if let e = engine { stateChanged(layer: Int(pe_active_layer(e)), gyro: Int(pe_active_gyro(e))) }
        attach()
    }

    /// Names of the active profile's layers (index = the engine's layer number).
    private var layerNames: [String] = []
    private var shownLayer = 0, shownGyro = -1
    private(set) var layerColors: [String?] = []
    private var rumble = false
    private var menus: [PadProfiles.RadialMenu] = []
    /// The routines the running profile's buttons start, as the engine numbers them.
    private var routineIDs: [String] = []
    /// Each layer's routing while a Mac app in front could have its controller taken from macOS (nil: it can't).
    private var takeoverRoutings: [PadProfiles.RoutingMode]?
    /// The controller is taken from macOS while the layer on top sends only its mappings, or always with the virtual
    /// controller up (which then carries the controller's own input for layers that pass it on, so switching is
    /// instant). Without one, a layer that passes the controller on gives it back to macOS so the game reads it.
    private func updateTakeover(layerChange: Bool = true) {
        guard let routings = takeoverRoutings else { ControllerTakeover.shared.want(false, soon: !layerChange); return }
        let layer = engine.map { Int(pe_active_layer($0)) } ?? 0
        let routing = routings.indices.contains(layer) ? routings[layer] : routings.first ?? .legacy
        ControllerTakeover.shared.want(MacVirtualControllers.shared.active || routing == .remappingAll, soon: !layerChange)
    }

    /// What the Home ring and Steam logo were last set to (nil: left as the controller had them).
    private var homeLightSet: Double?, logoSet: Int?
    /// Lights that show the layer that's on: a light bar's colour, and (when turned on) a Switch Pro's Home ring
    /// and a Steam Controller's logo. Each is only sent; a controller that ignores it changes nothing else.
    private func applyLayerLights(layer: Int) {
        let colour = LayerLightColour.colour(layer: layer, colours: layerColors, palette: ControllerProfileEditor.layerPalette,
                                        tabColours: LayerLights.tabColours)
        PadFeedback.shared.light(colour, feed.mainControllers())
        // DualShock 4s also by their own output report: kept while another app is in front, and reaching a
        // controller Nokcandu has taken over (GitHub issue 21). Not during a stream, whose host sets the light.
        PlayStationLightbar.shared.set(StreamsModel.shared.running == nil ? colour : nil)
        let layered = layerNames.count > 1
        // Only on the controllers the profile reads: a profile reading the Steam Controller leaves a Switch Pro's
        // Home ring alone, and one reading macOS's controllers leaves the Steam logo alone.
        let home: Double? = LayerLights.switchProHome && layered && !steamSource ? (layer == 0 ? 0 : 1) : nil
        if home != homeLightSet {
            // Turned off: back to off, as macOS leaves it.
            ControllerTakeover.shared.setHomeLight(home)
            homeLightSet = home
        }
        let logo: Int? = LayerLights.steamLogo && layered && steamSource ? (layer == 0 ? 100 : LayerLights.steamLogoDim) : nil
        if logo != logoSet {
            SteamControllerUSB.shared.setLogoBrightness(logo ?? 100)
            logoSet = logo
        }
    }
    /// A layer light setting changed: show it now.
    func refreshLayerLights() {
        applyLayerLights(layer: engine.map { Int(pe_active_layer($0)) } ?? 0)
    }

    /// DualSense adaptive triggers for each layer of the profile in use (DualSenseEffects plays them).
    private var layerTriggers: [PadAdaptiveTriggers?] = []
    private func applyLayerTriggers(_ layer: Int) {
        DualSenseEffects.shared.setProfile(layerTriggers.indices.contains(layer) ? layerTriggers[layer] : layerTriggers.first ?? nil)
    }

    func stateChanged(layer: Int, gyro: Int) {
        if layer != overlayLayer { overlayLayer = layer; applyLayerTriggers(layer) }
        if layer != shownLayer { updateTakeover() }
        if layer != shownLayer {
            if rumble { rumbleMain(strength: layerRumble.strength, seconds: layerRumble.length) }
            applyLayerLights(layer: layer)
            let name = layerNames.indices.contains(layer) ? layerNames[layer] : "Layer \(layer)"
            PadHUD.shared.show(layer == 0 ? "Base layer" : name, symbol: layer == 0 ? "square.stack" : "square.stack.3d.up.fill")
        } else if gyro != shownGyro, gyro >= 0, shownGyro >= 0 {
            PadHUD.shared.gyroChanged(gyro == 1)
            // Felt, so it's known without looking: one pulse on, two off.
            if gyroRumble { pulses(gyro == 1 ? 1 : 2) }
        }
        shownLayer = layer; shownGyro = gyro
        steamPadLayerChanged(layer)
        PadHeadTracking.shared.refreshActivation()
    }

    private func tick() {
        let timingStart = diagnosticsEnabled ? Self.now() : nil
        defer { finishTiming("Mapping tick", started: timingStart) }
        if let now = timingStart {
            if let previous = lastDiagnosticTick {
                diagnosticTimings["Tick interval", default: PadTimingStatistics(budgetSeconds: 0.008)].record(seconds: now - previous)
            }
            lastDiagnosticTick = now
        }
        guard runtimePID == frontPID else { evaluate(); return }
        if let e = engine {
            let now = Self.now()
            for side in 0..<2 { if let hold = gestureHolds[side], now >= hold.until { pe_pad_zone(e,pe_input_named(hold.input.rawValue),false,now); gestureHolds[side] = nil } }
            pe_tick(e, now)
        }
        if OnScreenKeyboard.shared.isOpen {
            steamRightMotion.reset(); steamLeftMotion.reset(); edgeGlides = [PadEdgeGlide(), PadEdgeGlide()]
            return
        }
        if !steamSource, engine != nil { for c in feed.mainControllers() { sampleTouchpad(c) } }
        if !steamSource, PadTouchpadSurface.isUsed(steamLeftSettings), engine != nil {
            applyTouchpad(touchpadSurface.tick(at: Self.now(), settings: steamLeftSettings))
        }
        if steamSource, gestureRecorder == nil, let e = engine {
            for side in 0..<2 where steamTaps[side].tick(at: Self.now()) { releaseTap(side, engine: e, now: Self.now()) }
            // Edge pulses keep their rhythm while the finger rests still on the edge (no new reports), and a
            // click the receiver was too busy for is tried again; Keep moving at the edge keeps moving.
            for side in 0..<2 {
                let held = steamZones[side].held.contains(.padEdge(side)), now = Self.now()
                let settings = side == 0 ? steamLeftSettings : steamRightSettings
                let strength = edgeFeels[side].update(held: held, touching: held, at: now, settings: settings)
                if strength > 0, !SteamControllerUSB.shared.tick(side: side, strength: strength) { edgeFeels[side].missed(strength, at: now) }
                edgeGlideMouse(edgeGlides[side].tick(at: now, settings: settings))
            }
            let motion = steamRightMotion.tick(at: Self.now(), settings: steamRightSettings)
            if !motion.isEmpty { PadTrace.shared.add(String(format: "coast -> %.3f,%.3f (%d,%d)", motion.fx, motion.fy, motion.x, motion.y)) }
            steamPadMouse(motion, side: 1)
            let left = steamLeftMotion.tick(at: Self.now(), settings: steamLeftSettings)
            steamPadMouse(left, side: 0)
            var velocityChanged = false
            for side in 0..<2 where (side == 0 ? steamLeftSettings : steamRightSettings).mode == .velocityStick {
                if steamVelocity[side].tick(at: Self.now(), settings: side == 0 ? steamLeftSettings : steamRightSettings) { velocityChanged = true }
            }
            if velocityChanged, let last = lastSteamReport {
                consume(sourceState.update(source: "steam-usb", buttons: last.buttons, axes: steamAxes(last.axes, state: last.state)))
            }
        }
    }

    // MARK: Macros' text, radial menus, the on-screen keyboard, calibration

    /// The profile's own controller: the Steam Controller when that is its source (it has no macOS rumble,
    /// so asking macOS buzzed whatever other controller was connected), otherwise the macOS controllers.
    private func rumbleMain(strong: Bool) { rumbleMain(strength: strong ? 1 : 0.6, seconds: strong ? 0.4 : 0.15) }
    private func rumbleMain(strength: Double, seconds: Double) {
        if steamSource { SteamControllerUSB.shared.rumble(strength: strength, seconds: seconds) }
        else {
            PadFeedback.shared.rumble(feed.mainControllers(), strength: strength, seconds: seconds)
            // Nokcandu's own controllers that feed the profile: all of them, or in a stream sending the others as
            // players of their own, only player one's.
            let solo = streaming && stream?.otherControllersAsPlayers == true
            let mine = solo ? Set([StreamGamepads.profileController().mapped].compactMap { $0 }) : MappedGamepads.shared.sources
            MappedGamepads.shared.rumble(mine, strength: strength, seconds: seconds)
        }
    }
    private var layerRumble = PadProfiles.Profile.defaultLayerRumble
    private var gyroRumble = false
    private func pulses(_ n: Int) {
        let (s, l) = layerRumble
        for k in 0..<n {
            DispatchQueue.main.asyncAfter(deadline: .now() + Double(k) * (l + 0.09)) { [weak self] in self?.rumbleMain(strength: s, seconds: l) }
        }
    }

    private func padOut(button b: Int, _ down: Bool) {
        if Routines.capturingOutputs, let i = PadProfiles.Input(rawValue: String(cString: pe_input_name(Int32(b)))) { Routines.shared.recordOutput(.pad(i, down)) }
        if streaming { stream?.padButton(b, down) }
        else if PadFeed.shared.button(b, down) { }     // a Windows game in front: its Wine driver presents it
        else { MacVirtualControllers.shared.button(b, down) }
    }
    private func padOut(axis a: Int, _ v: Int) {
        if Routines.capturingOutputs { Routines.shared.recordOutput(.axis(a, v)) }
        if streaming { stream?.padAxis(a, v) }
        else if PadFeed.shared.axis(a, v) { }
        else { MacVirtualControllers.shared.axis(a, v) }
    }
    /// Rumbles the profile's own controller (the Steam Controller or the macOS controllers it maps).
    /// Rumble a game asked for (a stream's host, a Mac game through the virtual controller), scaled by the profile's
    /// Game rumble setting (0: none). Streams called this without the setting, so 1% or 0% still rumbled fully.
    func rumbleProfileController(strength: Double, seconds: Double) {
        let level = strength * gameRumble
        guard level > 0.01 else { return }
        rumbleMain(strength: level, seconds: seconds)
    }

    func typeText(_ s: String) {
        if streaming { stream?.text(s); return }
        for ch in s {
            let u = Array(String(ch).utf16)
            for down in [true, false] {
                guard let ev = CGEvent(keyboardEventSource: PadEventSource.source(), virtualKey: 0, keyDown: down) else { continue }
                ev.keyboardSetUnicodeString(stringLength: u.count, unicodeString: u)
                ev.post(tap: .cghidEventTap)
            }
        }
    }
    func tapKey(_ k: Int) { key(k, true); key(k, false) }
    func menuChanged(_ m: Int, _ slice: Int) {
        if m == Int(PE_RUMBLE_MENU) { rumbleMain(strong: true); return }
        if m == Int(PE_OVERLAY_MENU) { ControllerOverlay.shared.mappingsButton(down: slice == 1); return }
        if m == Int(PE_OVERLAY_SHOW_MENU) { ControllerOverlay.shared.toggleShown(); return }
        if m == Int(PE_OVERLAY_MAPS_HOLD_MENU) { ControllerOverlay.shared.mappingsHoldButton(down: slice == 1); return }
        if m == Int(PE_OVERLAY_MAPS_TOGGLE_MENU) { ControllerOverlay.shared.mappingsToggleButton(); return }
        if m == Int(PE_OVERLAY_STYLE_MENU) { ControllerOverlay.shared.nextStyle(); return }
        if m == Int(PE_OVERLAY_RECENTER_MENU) { ControllerOverlay.shared.recenter(); return }
        if m >= Int(PE_ROUTINE_MENU), m < Int(PE_ROUTINE_MENU) + Int(PE_ROUTINE_MAX) {
            let n = m - Int(PE_ROUTINE_MENU)
            guard routineIDs.indices.contains(n) else { return }
            Routines.shared.toggleFromController(routineIDs[n])
            return
        }
        if m == Int(PE_HEAD_CENTER_MENU) { PadHeadTracking.shared.recenter(); return }
        if m == Int(PE_HEAD_PRECISE_MENU) { PadHeadTracking.shared.precise = slice == 1; return }
        if m == Int(PE_KEYBOARD_MENU) {
            let held = Set(lastButtons.filter(\.value).compactMap { PadProfiles.Input(rawValue: String(cString: pe_input_name(Int32($0.key)))) })
            OnScreenKeyboard.shared.type = { DesktopPad.shared.typeText($0) }
            OnScreenKeyboard.shared.key = { DesktopPad.shared.tapKey($0) }
            OnScreenKeyboard.shared.toggle(pressed: held)
            return
        }
        guard menus.indices.contains(m) else { return }
        if slice == -2 { RadialHUD.shared.close() }
        else if slice == -1 { RadialHUD.shared.open(menus[m]) }
        else { RadialHUD.shared.update(slice) }
    }
    /// Calibrates the gyro now: here, and inside running Windows games.
    func calibrate() {
        if let e = engine { pe_calibrate(e, Self.now()) } else { PadHUD.shared.show("No gyro profile running", symbol: "gyroscope", force: true) }
        try? NokPaths.ensure(NokPaths.support)
        try? Data(String(Date().timeIntervalSince1970).utf8).write(to: Self.calibrateFile, options: .atomic)
    }
    private var shortcutMonitors: [Any] = []
    func watchShortcut() {
        // Do not keep keyboard monitors alive for an unconfigured shortcut.
        shortcutMonitors.forEach(NSEvent.removeMonitor); shortcutMonitors = []
        guard let shortcut = calibrateShortcut, shortcut.count == 2,
              shortcut[1] != 0 else { return }
        let check: (NSEvent) -> Bool = { e in
            MainActor.assumeIsolated {
                guard let sc = DesktopPad.shared.calibrateShortcut, sc.count == 2, Int(e.keyCode) == sc[0],
                      Int(e.modifierFlags.intersection([.command, .option, .control, .shift]).rawValue) == sc[1] else { return false }
                DesktopPad.shared.calibrate(); return true
            }
        }
        if let g = NSEvent.addGlobalMonitorForEvents(matching: .keyDown, handler: { e in _ = check(e) }) { shortcutMonitors.append(g) }
        if let l = NSEvent.addLocalMonitorForEvents(matching: .keyDown, handler: { e in check(e) ? nil : e }) { shortcutMonitors.append(l) }
    }
    /// A profile linked to a connected controller.
    /// The profile of the controller in use, its own (the Controllers panel's choice, or a rule by its name from
    /// before), for apps with no profile of their own choosing.
    func linkedProfile(_ all: [PadProfiles.Profile], profiles: inout [String: String]) -> (String, PadProfiles.Profile)? {
        let devices = ControllerDevices.shared
        for c in devices.connected { if let id = devices.ownProfile(c) { profiles[c.key] = id } }
        guard let k = controllerInUse(profiles), let id = profiles[k], let p = all.first(where: { $0.id == id }) else { return nil }
        return (devices.remembered(k)?.name ?? "This controller", p)
    }

    // MARK: Which controller

    /// Profiles particular controllers get in the context in front (empty: none).
    private var controllerProfiles: [String: String] = [:]
    /// The controller last pressed (a remembered controller's key).
    private var currentController: String?
    /// Where the controllers were last used (not Nokcandu itself): the Controllers panel says what each gets there.
    /// Uses another profile where the one in use comes from (`played`): the stream, Everywhere, the game, the app
    /// or the Mac. Returns false where it can't (a profile chosen for one controller).
    @discardableResult
    func switchPlayed(to profileID: String, games: [InstalledGame]) -> Bool {
        guard let played else { return false }
        switch played.kind {
        case .stream(_, let sid):
            guard var p = StreamsModel.shared.profile(sid) else { return false }
            p.controller.profileID = profileID
            StreamsModel.shared.setProfile(p)
        case .everywhere: everywhereID = profileID
        case .mac: self.profileID = profileID
        case .app(let bundle): rules[bundle] = profileID
        case .game(let gid):
            guard let g = games.first(where: { $0.id == gid }), let c = KeyRemap.gameContents(for: g) else { return false }
            do { try PadProfiles.set(.profile(profileID), contents: c) } catch { return false }
            ChangeHistory.note(g, "Controller profile: \(PadProfiles.profiles().first { $0.id == profileID }?.name ?? "a profile")", undo: .setting(GameDetailView.Tab.controls.rawValue))
            NotificationCenter.default.post(name: .padProfilesChanged, object: nil)
            Task.detached(priority: .utility) { PadProfiles.refreshRoutes(games) }
        case .other: return false
        }
        evaluate(force: true)
        return true
    }

    /// The last game or app in front that wasn't Nokcandu (nil: none since Nokcandu started, so the Mac's settings).
    private var lastOutside: (game: InstalledGame?, bundleID: String, appName: String?)?
    /// The stream's window was the last thing played in front.
    private var lastWasStream = false

    /// The profile one game or app gets with the settings as they are now (streams aside): Everywhere, the game's
    /// choice for the controller in use, the game's profile, the app's rule, the controller's own profile, the Mac's.
    struct Resolution {
        var chosen: PadProfiles.Profile?
        var kind = PlayedKind.other
        var status = ""
        var place = "On the Mac"
        var controllerProfiles: [String: String] = [:]
    }
    func resolve(game g: InstalledGame?, bundleID id: String, appName: String?, all: [PadProfiles.Profile]) -> Resolution {
        var r = Resolution()
        if !enabled { r.status = "All profiles off" }
        else if let id = everywhereID, let p = all.first(where: { $0.id == id }) {
            r.chosen = p; r.kind = .everywhere; r.status = "Everywhere: \(p.name)"; r.place = "Everywhere"
        } else if let g {
            r.place = g.name
            // The game's choice for the controller in use comes first, then the game's profile.
            let choices = KeyRemap.gameContents(for: g).map { PadProfiles.controllerChoices(contents: $0) } ?? [:]
            r.controllerProfiles = choices
            if let k = controllerInUse(choices), let pid = choices[k], let p = all.first(where: { $0.id == pid }) {
                r.chosen = p; r.status = "\(g.name): \(p.name) (for \(ControllerDevices.shared.remembered(k)?.name ?? "this controller"))"
            } else {
                r.chosen = Self.profile(for: g, all: all); r.kind = .game(g.id)
                r.status = r.chosen.map { "\(g.name): \($0.name)" } ?? "\(g.name): controller as it is"
            }
        } else if let rule = rules[id] {
            r.place = appName ?? ""
            if rule == "off" { r.status = "Off for \(appName ?? "this app")" }
            else if let p = all.first(where: { $0.id == rule }) { r.chosen = p; r.kind = .app(id); r.status = "\(appName ?? "This app"): \(p.name)" }
        } else if on, let linked = linkedProfile(all, profiles: &r.controllerProfiles) {
            r.chosen = linked.1; r.status = "\(linked.0): \(linked.1.name)"
        } else if on, let p = profileID.flatMap({ pid in all.first { $0.id == pid } }) {
            r.chosen = p; r.kind = .mac; r.status = "Mac: \(p.name)"
        } else { r.status = on ? "Mac: no profile chosen" : "Waiting for a game" }
        return r
    }

    struct PadContext {
        var game: (name: String, contents: URL?, profileID: String?)?
        var appName: String?, appRule: String?, everywhere: String?, macDefault: String?
        var macOn: Bool, enabled: Bool
    }
    private(set) var lastContext: PadContext?

    /// The controller whose profile applies: the one last pressed while it's connected and drives player 1, else
    /// the first connected that does.
    private func controllerInUse(_ profiles: [String: String]) -> String? {
        let devices = ControllerDevices.shared
        let drivers = devices.connected.filter { c in c.kind == .gamepad && (devices.roster.controller(c.key)?.seat.explicit ?? 1) == 1 }
        if let k = currentController, drivers.contains(where: { $0.key == k }) { return k }
        return drivers.first?.key
    }
    /// A controller was pressed: with another profile for it here, that profile takes over.
    private func controllerUsed(_ source: String) {
        guard !controllerProfiles.isEmpty, !streaming, everywhereID == nil,
              let key = ControllerDevices.shared.cachedKey(forSource: source), key != currentController else { return }
        let before = controllerProfiles[controllerInUse(controllerProfiles) ?? ""]
        currentController = key
        if controllerProfiles[key] != before { evaluate(force: true) }
    }
    /// Whether a source's input goes into the profile: player 1's controllers. On the Mac that's every controller
    /// not set to another player; in a Windows game, the ones that are player 1 there (the others are players of
    /// their own, whose Windows driver applies their profile, so their presses mustn't also type player 1's keys).
    private func drivesProfile(_ source: String) -> Bool {
        if streaming { return true }
        let devices = ControllerDevices.shared
        guard let key = devices.cachedKey(forSource: source) else { return true }
        if let n = devices.roster.controller(key)?.seat.explicit { return n == 1 }
        // Only what the game's driver reported: a guess could silence player 1's own controller.
        if gamePID != 0, let n = devices.windowsPlayers[key] { return n == 1 }
        return true
    }
    /// Input Nokcandu can't put down to a listed controller is not the controller in use when another controller
    /// must stay apart from player 1's profile (one running its own profile, or one set to another player) and the
    /// controller in use already has identified input of its own: it is a copy of a controller read another way, or
    /// that other controller not yet told apart. Sending it to the profile in use made one press type both profiles'
    /// keys, and a controller set to Player 2 with no profile type player 1's (GitHub issue 22), so it is held back.
    /// With every controller on player 1, nothing changes: unlisted input goes to player 1's profile as before.
    private func unidentifiedBesideOthers(_ source: String) -> Bool {
        let devices = ControllerDevices.shared
        guard !streaming, devices.cachedKey(forSource: source) == nil else { return false }
        let seats = MacControllerSeats.shared
        let main = seats.mainKey ?? controllerInUse(controllerProfiles)
        let connected = devices.connected.filter { $0.kind == .gamepad }.map {
            UnidentifiedInput.Other(key: $0.key, runsOwnProfile: seats.running[$0.key] != nil, player: devices.roster.controller($0.key)?.seat.explicit)
        }
        let others = feed.mainControllers().map { String(describing: ObjectIdentifier($0)) } + Array(MappedGamepads.shared.sources) + ["steam"]
        let identified = main.map { m in others.contains { $0 != source && devices.cachedKey(forSource: $0) == m } } ?? false
        guard UnidentifiedInput.holdsBack(streaming: streaming, controllerInUse: main, inUseHasIdentifiedInput: identified, connected: connected) else { return false }
        if !strayLogged.contains(source) {
            strayLogged.insert(source)
            ControllerLog.add("Input from a controller not told apart was left out of player 1's profile while another controller is set apart (\(source))")
        }
        return true
    }
    private var strayLogged: Set<String> = []
    /// A controller's player or profile changed in the Controllers panel.
    func controllersChanged() {
        sourceState = PadSourceState(); lastButtons = [:]; lastAxes = [:]
        if let e = engine { pe_release_all(e, Self.now()) }
        attach()
        evaluate(force: true)
    }
    nonisolated static func now() -> Double { ProcessInfo.processInfo.systemUptime }

    private var napGuard: NSObjectProtocol?
    func attach() {
        // Timers only while a controller is connected and a profile applies.
        MappedGamepads.shared.excluded = feed.devices
        if mappedToken == nil {
            mappedToken = MappedGamepads.shared.listen { source, held, axes in MainActor.assumeIsolated { DesktopPad.shared.readMapped(source, held, axes) } }
            _ = MappedGamepads.shared.listenMotion { source, g, a in
                MainActor.assumeIsolated {
                    let runtime = DesktopPad.shared
                    if MacControllerSeats.shared.owns(source) { MacControllerSeats.shared.motion(source, gyro: g, accel: a); return }
                    if runtime.unidentifiedBesideOthers(source) { return }
                    guard !runtime.steamSource, let e = runtime.engine else { return }
                    if runtime.streaming, runtime.stream?.otherControllersAsPlayers == true, StreamGamepads.profileController().mapped != source { return }
                    pe_gyro(e, g[0], g[1], g[2], DesktopPad.now()); pe_accel(e, a[0], a[1], a[2], DesktopPad.now())
                    // The virtual controller takes GameController's axes (SDL's, the inverse of GameControllerMotion).
                    MacVirtualControllers.shared.motion(gyro: (Double(g[0]), Double(-g[2]), Double(g[1])), accel: (Double(-a[0]), Double(a[2]), Double(-a[1])))
                }
            }
            // The touchpad of a PlayStation controller Nokcandu reads itself (taken from macOS, or a licensed one).
            _ = MappedGamepads.shared.listenTouch { source, touches in
                MainActor.assumeIsolated {
                    let runtime = DesktopPad.shared
                    if MacControllerSeats.shared.owns(source) { MacControllerSeats.shared.touches(source, touches); return }
                    guard !runtime.steamSource, runtime.engine != nil else { return }
                    if runtime.streaming, runtime.stream?.otherControllersAsPlayers == true, StreamGamepads.profileController().mapped != source { return }
                    for (f, t) in touches.prefix(2).enumerated() { runtime.touchpad(finger: f, down: t.down, x: t.x, y: t.y) }
                }
            }
        }
        let any = steamSource || GCController.controllers().contains { $0.extendedGamepad != nil } || feed.anyConnected || !MappedGamepads.shared.isEmpty
        if !any, let e = engine { pe_release_all(e, Self.now()); sourceState = PadSourceState() }
        // While a profile is mapping a controller, macOS must not nap Nokcandu behind the game: App Nap
        // stretches timers and delays callbacks, which is felt as late or uneven input.
        let mapping = engine != nil && any
        if mapping, napGuard == nil {
            napGuard = ProcessInfo.processInfo.beginActivity(options: [.userInitiatedAllowingIdleSystemSleep, .latencyCritical],
                                                             reason: "Mapping a controller for the app in front")
        } else if !mapping, let guardToken = napGuard { ProcessInfo.processInfo.endActivity(guardToken); napGuard = nil }
        if engine != nil && any && timer == nil {
            let t = Timer(timeInterval: 0.004, repeats: true) { _ in MainActor.assumeIsolated { DesktopPad.shared.tick() } }
            RunLoop.main.add(t, forMode: .common)
            timer = t
        } else if (engine == nil || !any), let t = timer { t.invalidate(); timer = nil }
        feed.attachGamepads()
        applySystemGestures()
        if steamSource {
            SteamControllerUSB.shared.listen(steamReaderID) { [weak self] state in self?.readSteam(state) }
            // Another controller with a profile of its own here: a press on it switches to that profile.
            if !controllerProfiles.isEmpty {
                for c in feed.mainControllers() {
                    let sourceID = String(describing: ObjectIdentifier(c))
                    c.extendedGamepad?.valueChangedHandler = { pad, _ in MainActor.assumeIsolated { DesktopPad.shared.read(pad, source: sourceID) } }
                }
            }
            return
        }
        SteamControllerUSB.shared.remove(steamReaderID)
        // The Steam Controller has a profile of its own here: it's read, so a press on it switches to that profile.
        if let k = ControllerDevices.shared.connected.first(where: { $0.vendorID == Controllers.Family.valve.vendorID })?.key, controllerProfiles[k] != nil {
            SteamControllerUSB.shared.listen(steamWakeID) { [weak self] state in self?.readSteam(state) }
        } else { SteamControllerUSB.shared.remove(steamWakeID) }
        let hasMain = !feed.mainControllers().isEmpty || !MappedGamepads.shared.isEmpty
        if hadMainController && !hasMain, let e = engine {
            pe_release_main(e, Self.now()); sourceState = PadSourceState(); lastButtons = [:]; lastAxes = [:]
        }
        hadMainController = hasMain
        consume(sourceState.retain(Set(feed.mainControllers().map { String(describing: ObjectIdentifier($0)) }).union(headStickActive ? ["head-motion"] : []).union([Self.touchpadSource]).union(MappedGamepads.shared.sources)))
        // A stream reads the controllers it sends as themselves (every one without a profile; players two and up
        // with Multiple controllers): only the ones the profile maps are read here.
        let streamRoute = streaming ? stream : nil
        let first = StreamGamepads.profileController()
        for c in feed.mainControllers() {
            guard let gp = c.extendedGamepad else { continue }
            if let route = streamRoute, !route.profileReadsController(isPlayerOne: first.gc === c) { continue }
            let sourceID = String(describing: ObjectIdentifier(c))
            gp.valueChangedHandler = { pad, _ in
                ControllerReportDiagnostics.shared.record("gc:\(sourceID):buttons", label: "GameController · changed values")
                MainActor.assumeIsolated { DesktopPad.shared.read(pad, source: sourceID) }
            }
            if let m = c.motion {
                if m.sensorsRequireManualActivation { m.sensorsActive = true }
                PadMotionHandlers.set(c) { motion in
                    ControllerReportDiagnostics.shared.record("gc:\(sourceID):motion", label: "GameController · motion callbacks")
                    let r = motion.rotationRate
                    let a = motion.hasGravityAndUserAcceleration ? motion.gravity : motion.acceleration
                    MainActor.assumeIsolated {
                        let runtime = DesktopPad.shared
                        let timingStart = runtime.diagnosticsEnabled ? DesktopPad.now() : nil
                        defer { runtime.finishTiming("Motion handling", started: timingStart) }
                        runtime.diagnostic("motion callbacks")
                        if runtime.diagnosticsEnabled {
                            runtime.lastGyroReceipt = DesktopPad.now()
                            if r.x.isFinite && r.y.isFinite && r.z.isFinite && (r.x != 0 || r.y != 0 || r.z != 0) {
                                runtime.diagnostic("nonzero rotation samples")
                            }
                        }
                        if MacControllerSeats.shared.owns(sourceID) {
                            MacControllerSeats.shared.motion(sourceID, gyro: GameControllerMotion.gyro(r.x, r.y, r.z), accel: GameControllerMotion.acceleration(a.x, a.y, a.z))
                            return
                        }
                        if runtime.unidentifiedBesideOthers(sourceID) { return }
                        guard !runtime.steamSource, let e = runtime.engine else { return }
                        MacVirtualControllers.shared.motion(gyro: (r.x, r.y, r.z), accel: (a.x, a.y, a.z))
                        let g = GameControllerMotion.gyro(r.x, r.y, r.z), acc = GameControllerMotion.acceleration(a.x, a.y, a.z)
                        pe_gyro(e, g[0], g[1], g[2], DesktopPad.now())
                        pe_accel(e, acc[0], acc[1], acc[2], DesktopPad.now())
                    }
                }
            }
            nonisolated(unsafe) let watched = c
            PadGC.watchTouchpads(c) {
                MainActor.assumeIsolated { if !DesktopPad.shared.steamSource { DesktopPad.shared.sampleTouchpad(watched) } }
            }
        }
        // The controllers the stream sends as themselves: their handlers are the stream's again.
        streamRoute?.rearmOtherPlayers()
    }

    /// Home/Guide, Create/Share/Capture and Options: a profile that maps one gets it from macOS's own shortcuts.
    /// While Nokcandu's own window is in front, every one is Nokcandu's, so the editor's test, Assign by pressing
    /// and the Controllers panel see each press (macOS kept the Switch Pro's Capture for screenshots, so it
    /// could never be assigned by pressing it: GitHub issue 17). Asked again after every change that can alter
    /// them: another app in front, another profile, an edited one.
    private func applySystemGestures() {
        let gestureEngine = engine
        let nokcanduInFront = NSWorkspace.shared.frontmostApplication?.processIdentifier == getpid()
        PadGC.systemGestures(GCController.controllers()) { i in
            nokcanduInFront || (gestureEngine.map { pe_input_bound($0, pe_input_named(i.rawValue)) } ?? false)
        }
    }

    private var mappedToken: UUID?
    private let steamWakeID = UUID()
    /// A controller macOS doesn't know, read with its community mapping (MappedGamepads): like any other.
    private func readMapped(_ source: String, _ held: Set<PadProfiles.Input>?, _ axes: [Int: Int]) {
        // A controller running its own profile at the same time: its input is its own.
        if MacControllerSeats.shared.owns(source) { dropSource(source); MacControllerSeats.shared.readMapped(source, held, axes); return }
        if held != nil, unidentifiedBesideOthers(source) { dropSource(source); return }
        guard held == nil || drivesProfile(source) else { dropSource(source); return }
        if let held, !held.isEmpty { controllerUsed(source) }
        guard engine != nil, !steamSource else { return }
        if streaming, stream?.otherControllersAsPlayers == true, StreamGamepads.profileController().mapped != source { return }
        guard let held else { consume(sourceState.retain(sourceState.sourceNames.subtracting([source]))); return }
        if OnScreenKeyboard.shared.isOpen {
            OnScreenKeyboard.shared.handle(held, stick: CGPoint(x: Double(axes[0] ?? 0) / 32767, y: -Double(axes[1] ?? 0) / 32767))
            return
        }
        var buttons = Set(held.map { Int(pe_input_named($0.rawValue)) })
        touchpadClick(&buttons)
        consume(sourceState.update(source: source, buttons: buttons, axes: axes))
    }
    private func read(_ g: GCExtendedGamepad, source: String) {
        let timingStart = diagnosticsEnabled ? Self.now() : nil
        defer { finishTiming("Controller handling", started: timingStart) }
        diagnostic("controller callbacks")
        if let c = g.controller { ControllerDevices.shared.gameControllerMoved(c) }
        // macOS's copy of a controller Nokcandu reads from its own reports (its handler can outlive the takeover's
        // start): the same presses arrive under "owned:…", so this copy counts for nothing (GitHub issue 22).
        if let c = g.controller, ControllerDevices.shared.isTakenCopy(c) {
            dropSource(source); return
        }
        // A controller running its own profile at the same time: its input is its own.
        if MacControllerSeats.shared.owns(source) { dropSource(source); MacControllerSeats.shared.read(g, source: source); return }
        if unidentifiedBesideOthers(source) { dropSource(source); return }
        guard drivesProfile(source) else { dropSource(source); return }
        if !controllerProfiles.isEmpty, PadGC.state(g).buttons.contains(where: \.1) { controllerUsed(source) }
        guard engine != nil, !steamSource else { return }
        if let c = g.controller { sampleTouchpad(c) }
        let (buttons, axes) = PadGC.state(g)
        if OnScreenKeyboard.shared.isOpen {
            OnScreenKeyboard.shared.handle(Set(buttons.filter(\.1).map(\.0)), stick: CGPoint(x: Double(g.leftThumbstick.xAxis.value), y: Double(g.leftThumbstick.yAxis.value)))
            return
        }
        var held = Set(buttons.filter(\.1).map { Int(pe_input_named($0.0.rawValue)) })
        touchpadClick(&held)
        let values = Dictionary(uniqueKeysWithValues: axes.map { (Int($0.0), Int(max(-32768, min(32767, $0.1 * 32767)))) })
        consume(sourceState.update(source: source, buttons: held, axes: values))
    }
    /// A controller that isn't player 1's: whatever it held in the profile is let go.
    private func dropSource(_ source: String) {
        guard sourceState.sourceNames.contains(source) else { return }
        consume(sourceState.retain(sourceState.sourceNames.subtracting([source])))
    }
    private func readSteam(_ report: SteamControllerReport.State?) {
        if let r = report, !r.buttons.isEmpty { controllerUsed("steam") }
        guard steamSource, let e = engine else { return }
        let state = report?.labeled(as: steamLabels)
        guard gestureRecorder == nil else { return }
        guard runtimePID == frontPID else { evaluate(); return }
        guard let state else {
            resetVelocity()
            resetAdvancedTouch()
            steamRightMotion.reset()
            steamLeftMotion.reset()
            edgeFeels = [PadEdgeFeel(), PadEdgeFeel()]; edgeGlides = [PadEdgeGlide(), PadEdgeGlide()]
            steamZones[0].reset(); steamZones[1].reset(); steamTaps = [PadSteamTap(), PadSteamTap()]; steamTapInputs = [nil, nil]; steamZoneClicks = [PadSteamZoneRouter(), PadSteamZoneRouter()]
            pe_release_main(e, Self.now()); sourceState = PadSourceState(); lastButtons = [:]; lastAxes = [:]
            PadHeadTracking.shared.refreshActivation(); return
        }
        if OnScreenKeyboard.shared.isOpen {
            OnScreenKeyboard.shared.handle(state.buttons, stick: CGPoint(x: Double(state.stick.x), y: Double(state.stick.y)))
            return
        }
        let now = Self.now()
        for side in 0..<2 {
            let settings = side == 0 ? steamLeftSettings : steamRightSettings
            SteamControllerUSB.shared.touchFeedback(side: side, down: side == 0 ? state.leftTouch : state.rightTouch, strength: settings.touchFeedback ?? 0)
        }
        let touchRequired = steamLeftSettings.gyroWhileTouched == true || steamRightSettings.gyroWhileTouched == true
        let gyroTouch = (steamLeftSettings.gyroWhileTouched == true && state.leftTouch) || (steamRightSettings.gyroWhileTouched == true && state.rightTouch)
        pe_gyro_touch(e, touchRequired, gyroTouch)
        let touch = steamLeftSettings.normalizedTouch(x: state.leftPad.x, y: state.leftPad.y)
        pe_touch(e,0,state.leftTouch && steamLeftSettings.mode == .existing,touch.x,touch.y,now)
        advancedTouch(0,down:state.leftTouch,pad:state.leftPad,settings:steamLeftSettings,engine:e,now:now)
        advancedTouch(1,down:state.rightTouch,pad:state.rightPad,settings:steamRightSettings,engine:e,now:now)
        // Taps and zones count a touch once it presses hard enough (pads that report pressure, if a pressure is needed).
        let reportsPressure = SteamControllerUSB.shared.model == .steam2026
        let firm = [steamPressure[0].counts(touching: state.leftTouch, pressure: reportsPressure ? Double(state.leftPressure) : nil, needed: steamLeftSettings.pressureNeeded),
                    steamPressure[1].counts(touching: state.rightTouch, pressure: reportsPressure ? Double(state.rightPressure) : nil, needed: steamRightSettings.pressureNeeded)]
        steamPadZones(0, down: firm[0], pad: state.leftPad, settings: steamLeftSettings, engine: e, now: now)
        steamPadZones(1, down: firm[1], pad: state.rightPad, settings: steamRightSettings, engine: e, now: now)
        if steamLeftSettings.mode != .existing {
            let motion = steamLeftMotion.touch(down: state.leftTouch, x: Double(state.leftPad.x+1)/2, y: Double(1-state.leftPad.y)/2, at: now, settings: steamLeftSettings)
            steamPadMouse(motion, side: 0)
        }
        for side in 0..<2 {
            let pad = side == 0 ? state.leftPad : state.rightPad
            edgeGlideMouse(edgeGlides[side].touch(down: side == 0 ? state.leftTouch : state.rightTouch, x: Double(pad.x), y: Double(pad.y), at: now,
                                                  settings: side == 0 ? steamLeftSettings : steamRightSettings))
        }
        for side in 0..<2 {
            let settings = side == 0 ? steamLeftSettings : steamRightSettings
            guard settings.mode == .velocityStick else { continue }
            let pad = side == 0 ? state.leftPad : state.rightPad
            steamVelocity[side].touch(down: side == 0 ? state.leftTouch : state.rightTouch, x: Double(pad.x), y: Double(pad.y), at: now, settings: settings)
        }
        let baseAxes = state.mappingAxes(left: steamLeftSettings, right: steamRightSettings)
        let axes = steamAxes(baseAxes, state: state)
        var buttons = state.buttons
        for side in 0..<2 {
            let settings = side == 0 ? steamLeftSettings : steamRightSettings
            guard settings.mode == .dial else { steamDials[side].reset(); continue }
            let pad = side == 0 ? state.leftPad : state.rightPad
            let steps = steamDials[side].update(down: side == 0 ? state.leftTouch : state.rightTouch, x: Double(pad.x), y: Double(pad.y), settings: settings)
            guard steps != 0 else { continue }
            wheel(steps)
            if let strength = settings.dialHaptic, strength > 0 { SteamControllerUSB.shared.tick(side: side, strength: strength) }
        }
        for side in 0..<2 {
            let pad = side == 0 ? state.leftPad : state.rightPad, touching = side == 0 ? state.leftTouch : state.rightTouch
            let settings = side == 0 ? steamLeftSettings : steamRightSettings
            let bound: (PadProfiles.Input) -> Bool = { pe_input_bound(e, pe_input_named($0.rawValue)) }
            let tapTouch = firm[side]
            // A touch kept still on a zone that has something set holds that zone (a tap alone is a quick press).
            let holdZone: (Double, Double) -> Double? = { x, y in
                guard let layout = settings.zoneLayout, let z = layout.zone(x: x, y: y, rotation: settings.rotation),
                      bound(PadProfiles.Input.padZoneTap(side, z)) else { return nil }
                return 0.2
            }
            // Buttons mode holds the zone under the finger instead (steamPadZones): no taps on top of it.
            switch steamTaps[side].update(down: tapTouch && settings.mode != .gestures && settings.mode != .buttons, x: Double(pad.x), y: Double(pad.y), at: now,
                                          holdAfter: holdZone, shortest: (settings.shortestTapMS ?? 0) / 1000) {
            case .press:
                let input = PadSteamZoneRouter.tap(side: side, x: steamTaps[side].startX, y: steamTaps[side].startY, settings: settings, bound: bound)
                steamTapInputs[side] = input; pe_pad_zone(e, pe_input_named(input.rawValue), true, now)
            case .release: releaseTap(side, engine: e, now: now)
            case .none: break
            }
            // A click in a zone that has something set goes to that zone instead of the pad's own click.
            let clickButton = state.padClick(side)
            let routed = steamZoneClicks[side].click(side: side, down: state.buttons.contains(clickButton), touching: touching,
                                                    x: Double(pad.x), y: Double(pad.y), settings: settings, bound: bound)
            if let c = routed.change { pe_pad_zone(e, pe_input_named(c.input.rawValue), c.down, now) }
            if routed.suppress { buttons.remove(clickButton) }
        }
        if steamRightSettings.mode != .existing {
            let motion = steamRightMotion.touch(down: state.rightTouch, x: Double(state.rightPad.x+1)/2, y: Double(1-state.rightPad.y)/2, at: now, settings: steamRightSettings)
            if state.rightTouch || !motion.isEmpty {
                PadTrace.shared.add(String(format: "pad t=%.6f touch=%d x=%.5f y=%.5f -> %.3f,%.3f (%d,%d) layer=%d noise=%.5f", now, state.rightTouch ? 1 : 0, Double(state.rightPad.x), Double(state.rightPad.y), motion.fx, motion.fy, motion.x, motion.y, steamPadLayer, steamRightMotion.noiseLevel))
            }
            steamPadMouse(motion, side: 1)
        }
        let held = Set(buttons.map { Int(pe_input_named($0.rawValue)) })
        lastSteamReport = (state, held, baseAxes)
        consume(sourceState.update(source: "steam-usb", buttons: held, axes: axes))
        let g = state.sdlGyro, acc = state.sdlAcceleration
        pe_gyro(e,g[0],g[1],g[2],now)
        pe_accel(e,acc[0],acc[1],acc[2],now)
    }

    /// A PlayStation controller's touchpad finger (0 or 1), touching or lifted, at x, y 0…1 (y down): from macOS
    /// (GameController) or from the controller's own reports.
    /// Each GameController touchpad's fingers as last passed on, so only changes go to the profile.
    private var gcTouches: [ObjectIdentifier: [ReportPadState.Touch]] = [:]
    /// A GameController controller's touchpad, read as it is now: on its handlers, before its buttons (so a click
    /// lands in the zone under the finger) and on the 4 ms timer (in case macOS skips a handler in the background).
    func sampleTouchpad(_ c: GCController) {
        let sourceID = String(describing: ObjectIdentifier(c))
        if MacControllerSeats.shared.owns(sourceID) { MacControllerSeats.shared.sampleTouchpad(c, source: sourceID); return }
        guard engine != nil, let now = PadGC.touches(c) else { return }
        let id = ObjectIdentifier(c), before = gcTouches[id]
        guard now != before else { return }
        gcTouches[id] = now
        for (f, t) in now.prefix(2).enumerated() where before.map({ $0.indices.contains(f) ? $0[f] != t : true }) ?? true {
            // A finger that stays up (or only its resting position changed while up) needs nothing.
            if !t.down, before.map({ $0.indices.contains(f) && !$0[f].down }) == true { continue }
            touchpad(finger: f, down: t.down, x: t.x, y: t.y)
        }
    }

    func touchpad(finger: Int, down: Bool, x: Float, y: Float) {
        guard let e = engine else { return }
        let settings = steamLeftSettings
        // "Existing touchpad settings" (just its click, mouse, scrolling, four zones): the engine's own touchpad.
        guard PadTouchpadSurface.isUsed(settings) else { pe_touch(e, Int32(finger), down, x, y, Self.now()); return }
        if settings.mode == .existing { pe_touch(e, Int32(finger), down, x, y, Self.now()) }
        // Every other behavior works the touchpad like a Steam Controller trackpad (its first finger).
        guard finger == 0, gestureRecorder == nil else { return }
        applyTouchpad(touchpadSurface.touch(down: down, x: x, y: y, at: Self.now(), settings: settings) { i in pe_input_bound(e, pe_input_named(i.rawValue)) })
    }

    // MARK: A PlayStation touchpad as a trackpad

    private var touchpadSurface = PadTouchpadSurface()
    /// The stick the touchpad drives, as a source of its own beside the controller (the further pushed wins).
    static let touchpadSource = "touchpad"
    private var touchpadStickSent = false
    private func applyTouchpad(_ out: PadTouchpadSurface.Output) {
        guard let e = engine, !out.isEmpty else { return }
        let now = Self.now()
        for (input, down) in out.inputs { pe_pad_zone(e, pe_input_named(input.rawValue), down, now) }
        if !out.motion.isEmpty { move(out.motion.x, out.motion.y, fine: CGVector(dx: out.motion.fx, dy: out.motion.fy)) }
        if out.wheel != 0 { wheel(out.wheel) }
        if let a = out.absolute, !pe_menu_absolute(e, a.x, a.y) { absoluteMouse(x: a.x, y: a.y, region: steamLeftSettings.region ?? PadMouseRegion()) }
        if let v = out.stick {
            let right = steamLeftSettings.touchpadRightStick == true
            func axis(_ f: Double) -> Int { Int(max(-32768, min(32767, f * 32767))) }
            let moved = v.x != 0 || v.y != 0
            guard moved || touchpadStickSent else { return }
            touchpadStickSent = moved
            consume(sourceState.update(source: Self.touchpadSource, buttons: [], axes: moved ? [right ? 2 : 0: axis(v.x), right ? 3 : 1: axis(-v.y)] : [:]))
        }
    }
    /// The touchpad's click: a click in a zone that has something set does that zone's instead (Zones), so the
    /// touchpad's own click is held back from the profile meanwhile.
    private func touchpadClick(_ held: inout Set<Int>) {
        let settings = steamLeftSettings
        guard let e = engine, PadTouchpadSurface.isUsed(settings) else { return }
        let click = Int(pe_input_named(PadProfiles.Input.touchpad.rawValue))
        let r = touchpadSurface.click(held.contains(click), settings: settings) { i in pe_input_bound(e, pe_input_named(i.rawValue)) }
        let now = Self.now()
        for (input, down) in r.inputs { pe_pad_zone(e, pe_input_named(input.rawValue), down, now) }
        if r.suppress { held.remove(click) }
    }
    /// Everything the touchpad holds is let go (a new profile or layer settings, the controller gone).
    private func resetTouchpad() {
        let up = touchpadSurface.reset()
        if let e = engine { for i in up { pe_pad_zone(e, pe_input_named(i.rawValue), false, Self.now()) } }
        if touchpadStickSent { touchpadStickSent = false; consume(sourceState.update(source: Self.touchpadSource, buttons: [], axes: [:])) }
    }

    private func releaseTap(_ side: Int, engine e: OpaquePointer, now: Double) {
        let input = steamTapInputs[side] ?? .padTap(side)
        steamTapInputs[side] = nil
        pe_pad_zone(e, pe_input_named(input.rawValue), false, now)
    }

    private func steamPadMouse(_ motion: PadSteamTrackpad.Motion, side: Int) {
        guard !motion.isEmpty else { return }
        let settings = side == 0 ? steamLeftSettings : steamRightSettings
        if motion.x != 0 || motion.y != 0 {
            _ = SteamControllerUSB.shared.movementFeedback(side: side, dx: motion.x, dy: motion.y, strength: settings.movementFeedback ?? 0, rate: settings.hapticRate ?? 40, spacingMS: settings.hapticSpacingMS ?? 1, followsMovement: settings.hapticFollowsMovement ?? true)
        }
        move(motion.x, motion.y, fine: CGVector(dx: motion.fx, dy: motion.fy))
    }

    private func consume(_ changes: PadSourceState.Changes) {
        guard let e = engine else { return }
        let now = Self.now()
        for (i, down) in changes.buttons { lastButtons[i] = down; pe_button(e, Int32(i), down, now) }
        for (a, v) in changes.axes { lastAxes[a] = v; pe_axis(e, Int32(a), Int32(v), now) }
        PadHeadTracking.shared.refreshActivation()
    }

    // MARK: Keys and mouse to macOS

    private func key(_ k: Int, _ down: Bool) {
        if Routines.capturingOutputs { Routines.shared.recordOutput(.key(k, down)) }
        if streaming { stream?.key(k, down); return }
        guard let ev = CGEvent(keyboardEventSource: PadEventSource.source(), virtualKey: CGKeyCode(k), keyDown: down) else { return }
        diagnostic(down ? "key down" : "key up")
        flags = keyboardState.update(k, down: down)
        if !PadKeyboardState.modifier(k).isEmpty { ev.type = .flagsChanged }
        // The held modifiers plus the key's own (Fn and keypad on arrows), or ⌃↑ and ⌃← / ⌃→ don't reach Mission Control.
        ev.flags = flags.union(PadKeyboardState.keyFlags(k))
        PadEventSource.mark(ev)
        ev.post(tap: .cghidEventTap)
        if held.key(k, down: down) { saveHeld() }
    }

    // MARK: Released after a crash

    /// What's held down in macOS right now, saved as it changes (after the event is posted, off the main thread) so
    /// the next launch can release it if Nokcandu stops without doing so.
    private var held = HeldOutputsJournal()
    private let heldQueue = DispatchQueue(label: "nokcandu.held-outputs", qos: .utility)
    /// A controller running its own profile at the same time (MacControllerSeats) holds or lets go of a key or
    /// mouse button: kept with the rest, so a crash never leaves it held.
    func journalKey(_ k: Int, _ down: Bool) { if held.key(k, down: down) { saveHeld() } }
    func journalMouse(_ b: Int, _ down: Bool) { if held.mouse(b, down: down) { saveHeld() } }
    private func saveHeld() {
        let data = held.data()
        heldQueue.async { try? data.write(to: HeldOutputsJournal.file, options: .atomic) }
    }
    /// At launch: release what the last run left held, and say so.
    private func releaseLeftHeld() {
        let left = HeldOutputsJournal.read(try? Data(contentsOf: HeldOutputsJournal.file))
        try? FileManager.default.removeItem(at: HeldOutputsJournal.file)
        guard !left.isEmpty else { return }
        for k in left.keys {
            guard let ev = CGEvent(keyboardEventSource: PadEventSource.source(), virtualKey: CGKeyCode(k), keyDown: false) else { continue }
            if !PadKeyboardState.modifier(k).isEmpty { ev.type = .flagsChanged; ev.flags = [] }
            PadEventSource.mark(ev); ev.post(tap: .cghidEventTap)
        }
        for b in left.mouseButtons {
            let type: CGEventType = b == 0 ? .leftMouseUp : b == 1 ? .rightMouseUp : .otherMouseUp
            guard let ev = CGEvent(mouseEventSource: PadEventSource.source(), mouseType: type, mouseCursorPosition: cursor,
                                   mouseButton: CGMouseButton(rawValue: UInt32(b)) ?? .center) else { continue }
            PadEventSource.mark(ev); ev.post(tap: .cghidEventTap)
        }
        ControllerLog.add("Released \(left.keys.count) key(s) and \(left.mouseButtons.count) mouse button(s) the last run left held (it stopped without releasing them)")
    }
    private var cursor: CGPoint { CGEvent(source: nil)?.location ?? .zero }
    private func mouse(_ b: Int, _ down: Bool) {
        if Routines.capturingOutputs { Routines.shared.recordOutput(.mouse(b, down)) }
        if streaming { stream?.mouseButton(b, down); return }
        let target = absolutePointer == nil ? (PadCapture.shared.targetPID ?? 0) : 0
        let wineTarget = target == 0 || target == gamePID ? gamePID : 0
        let available = absolutePointer == nil && wineTarget > 0 && PadSocketFolder.candidates("nokcandu-pad-\(getuid())-\(wineTarget).sock.buttons")
            .contains { (try? String(contentsOfFile: $0, encoding: .utf8)) == "1\n" }
        // Keep a CGEvent-delivered hold on its original route too.
        if !mouseState.held.contains(b), socketMouseState.route(button: b, down: down, target: wineTarget, available: available, send: { pid, button, pressed in
            sendToGame(kind: 2, code: Int16(button), dx: 0, dy: 0, down: pressed, target: pid)
        }) { diagnostic(down ? "Wine mouse button down" : "Wine mouse button up"); return }
        let point = absolutePointer ?? (target > 0 ? PadCapture.shared.point(for: target) : cursor)
        if down && point == nil { return }
        guard let output = mouseState.event(button: b, down: down, target: target,
                                            point: point ?? cursor, flags: flags) else { return }
        diagnostic(down ? "mouse button down" : "mouse button up")
        if output.target > 0 { output.event.postToPid(output.target) }
        else { output.event.post(tap: .cghidEventTap) }
        if held.mouse(b, down: down) { saveHeld() }
    }
    /// The real mouse or trackpad moved this recently (seconds of uptime): it takes priority over the controller.
    private var lastRealMouse: TimeInterval = 0
    private var mouseMonitor: Any?
    func watchRealMouse() {
        guard mouseMonitor == nil else { return }
        mouseMonitor = NSEvent.addGlobalMonitorForEvents(matching: [.mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged]) { e in
            // Only a real device's movement (PadEventSource.isHardwareMovement): not ours, not another app's.
            guard let event = e.cgEvent, PadEventSource.isHardwareMovement(event, processID: getpid()) else { return }
            MainActor.assumeIsolated {
                let runtime = DesktopPad.shared
                runtime.lastRealMouse = ProcessInfo.processInfo.systemUptime
                runtime.absolutePointer = nil
                PadTrace.shared.add(String(format: "realmouse %.1f,%.1f", e.deltaX, e.deltaY))
                if runtime.runtimePID == runtime.frontPID, let engine = runtime.engine {
                    _ = pe_menu_mouse(engine, e.deltaX, e.deltaY)
                }
            }
        }
    }

    // Explicit development opt-in; aggregate only, no device or application identifiers.
    private let traceMouse = ProcessInfo.processInfo.environment["NOKCANDU_TRACE_PAD_MOUSE"] == "1"
    private var traceCounts = [String: Int]()
    private var traceLast = 0.0
    private func traceMovement(_ route: String, dx: Int, dy: Int) {
        diagnostic("mouse: " + route)
        if route != "desktop-pointer" { PadTrace.shared.add("move \(route) \(dx),\(dy)") }
        guard traceMouse else { return }
        traceCounts[route, default: 0] += 1
        let now = Self.now()
        guard now - traceLast >= 1 else { return }
        NSLog("Nokcandu pad mouse routes=%@ latestDelta=%d,%d held=%@", String(describing: traceCounts), dx, dy, String(describing: buttonsDown.sorted()))
        traceCounts.removeAll(keepingCapacity: true); traceLast = now
    }

    /// The pointer as Nokcandu last placed it (between pixels), so consecutive moves add up exactly instead
    /// of each starting from wherever macOS has got to; dropped when anything else moves the pointer.
    private var pointerContinuity = PadPointerContinuity()
    private var windowCache: (pid: pid_t, rect: CGRect?, at: Double) = (0, nil, -1)
    private var screenBounds: (rect: CGRect, at: Double) = (.null, -1)

    /// `fine`: the exact movement, when the source has it (trackpads); games still get whole pixels.
    private func move(_ dx: Int, _ dy: Int, fine: CGVector? = nil) {
        let fx = fine.map { Double($0.dx) } ?? Double(dx), fy = fine.map { Double($0.dy) } ?? Double(dy)
        // Headphone mouse output uses this same picker; engine-generated gyro,
        // stick and touchpad mouse output is intercepted before its output sink.
        if let engine, pe_menu_mouse(engine, fx, fy) { PadTrace.shared.add("move menu"); return }
        if Routines.capturingOutputs, dx != 0 || dy != 0 { Routines.shared.recordOutput(.move(dx, dy)) }
        if fx != 0 || fy != 0 { absolutePointer = nil }
        let whole = dx != 0 || dy != 0
        if streaming { PadTrace.shared.add("move stream \(dx),\(dy)"); if whole { stream?.mouseMove(dx, dy) }; return }
        if let pid = PadCapture.shared.targetPID {
            // Wine's own helper can deliver explicit relative motion directly.
            // Posting a CGEvent instead can be swallowed by its raw-mouse hook.
            // code=1 requests capture; older helpers ignore it and retain their ordinary path.
            guard whole else { return }
            if pid == gamePID, sendToGame(kind: 3, code: 1, dx: dx, dy: dy) {
                traceMovement("captured-wine-socket", dx: dx, dy: dy); return
            }
            guard let point = PadCapture.shared.point(for: pid),
                  let event = PadMouseEvent.movement(at: point, dx: dx, dy: dy, heldButtons: buttonsDown, flags: flags) else { return }
            traceMovement("captured-process", dx: dx, dy: dy)
            event.postToPid(pid)
            return
        }
        if ProcessInfo.processInfo.systemUptime - lastRealMouse < 0.3 { traceMovement("hardware-priority", dx: dx, dy: dy); return }      // the real mouse is aiming
        if gamePID > 0 {
            if !whole { return }
            if sendToGame(kind: 3, code: 0, dx: dx, dy: dy) { traceMovement("wine-socket", dx: dx, dy: dy); return }
        }
        traceMovement("desktop-pointer", dx: dx, dy: dy)
        let now = Self.now(), actual = cursor
        // Continue from where Nokcandu put the pointer while macOS shows it there or hasn't caught up with
        // the latest moves yet; anything else moving it starts afresh from the real position.
        var p = pointerContinuity.base(actual: actual, at: now, realMouseRecently: now - lastRealMouse <= 0.3)
        p.x += CGFloat(fx); p.y += CGFloat(fy)
        if gamePID > 0 {                                       // keep the pointer inside the game's window
            if windowCache.pid != gamePID || now - windowCache.at > 0.5 { windowCache = (gamePID, gameWindow(gamePID), now) }
            if let w = windowCache.rect { p.x = min(max(p.x, w.minX + 1), w.maxX - 2); p.y = min(max(p.y, w.minY + 28), w.maxY - 2) }
        }
        if now - screenBounds.at > 1 {
            screenBounds = (NSScreen.screens.reduce(CGRect.null) { r, s in
                let f = s.frame, top = NSScreen.screens.first?.frame.maxY ?? f.maxY
                return r.union(CGRect(x: f.minX, y: top - f.maxY, width: f.width, height: f.height))
            }, now)
        }
        let bounds = screenBounds.rect
        p.x = min(max(p.x, bounds.minX), bounds.maxX - 1); p.y = min(max(p.y, bounds.minY), bounds.maxY - 1)
        pointerContinuity.posted(p, at: now)
        PadTrace.shared.add(String(format: "move desktop %.3f,%.3f seen=%.2f,%.2f to=%.2f,%.2f", fx, fy, actual.x, actual.y, p.x, p.y))
        guard let ev = PadMouseEvent.movement(at: p, dx: dx, dy: dy,
                                             heldButtons: buttonsDown, flags: flags) else { return }
        ev.post(tap: .cghidEventTap)
    }
    /// The game's biggest window on screen (Mac screen coordinates, y down).
    private func gameWindow(_ pid: pid_t) -> CGRect? {
        guard let list = CGWindowListCopyWindowInfo([.optionOnScreenOnly, .excludeDesktopElements], kCGNullWindowID) as? [[String: Any]] else { return nil }
        return list.filter { ($0[kCGWindowOwnerPID as String] as? Int32) == pid && ($0[kCGWindowLayer as String] as? Int) == 0 }
            .compactMap { ($0[kCGWindowBounds as String] as? NSDictionary).flatMap { CGRect(dictionaryRepresentation: $0) } }
            .max { $0.width * $0.height < $1.width * $1.height }
    }

    /// Movement straight into the front Nokcandu game (its helper listens while it's in front).
    private func sendToGame(kind: UInt8, code: Int16, dx: Int, dy: Int, down: Bool = false, target: pid_t? = nil) -> Bool {
        if sock < 0 { sock = socket(AF_UNIX, SOCK_DGRAM, 0) }
        guard sock >= 0 else { return false }
        var msg: (UInt8, UInt8, Int16, Int32, Int32) = (kind, down ? 1 : 0, code, Int32(dx), Int32(dy))
        // The helper's private folder; /tmp itself only for a game started before the folder existed.
        for path in PadSocketFolder.candidates("nokcandu-pad-\(getuid())-\(target ?? gamePID).sock") {
            var addr = sockaddr_un(); addr.sun_family = sa_family_t(AF_UNIX)
            _ = withUnsafeMutableBytes(of: &addr.sun_path) { buf in path.utf8CString.withUnsafeBytes { src in memcpy(buf.baseAddress!, src.baseAddress!, min(buf.count - 1, src.count)) } }
            let sent = withUnsafePointer(to: &addr) { a in
                a.withMemoryRebound(to: sockaddr.self, capacity: 1) { sa in
                    withUnsafeBytes(of: &msg) { m in sendto(sock, m.baseAddress, 12, MSG_DONTWAIT, sa, socklen_t(MemoryLayout<sockaddr_un>.size)) }
                }
            }
            if sent == 12 { return true }
        }
        return false
    }

    var headMotionAllowed: Bool {
        guard enabled, trusted, activeID != nil, PadHeadTracking.shared.enabled, let engine,
              runtimePID == frontPID else { return false }
        return !pe_motion_paused(engine)
    }
    func headMotionAllowed(settings: PadHeadMotionSettings) -> Bool {
        guard headMotionAllowed, let engine else { return false }
        let layer = Int(pe_active_layer(engine))
        let name = layerNames.indices.contains(layer) ? layerNames[layer] : nil
        let held = Set(lastButtons.filter(\.value).compactMap { PadProfiles.Input(rawValue: String(cString: pe_input_name(Int32($0.key)))) })
        return settings.permitsMotion(held: held, layer: name)
    }
    func releaseHeadStick() {
        headDirection(nil)
        guard headStickActive else { return }
        headStickActive = false
        consume(sourceState.update(source: "head-motion", buttons: [], axes: [:]))
    }
    func headStick(_ x: Double, _ y: Double, right: Bool) {
        guard headMotionAllowed else { releaseHeadStick(); return }
        headStickActive = true
        let a = right ? 2 : 0
        consume(sourceState.update(source: "head-motion", buttons: [], axes: [a:Int(max(-1,min(1,x))*32767),a+1:Int(max(-1,min(1,y))*32767)]))
    }
    /// Headphone motion as a radial menu: the direction held now (an index into the eight, clockwise from up), or
    /// none. One at a time, through the mapping engine like any input.
    private var headHeld: PadProfiles.Input?
    func headDirection(_ i: Int?) {
        let next = i.flatMap { PadProfiles.Input.headDirections.indices.contains($0) ? PadProfiles.Input.headDirections[$0] : nil }
        let want = headMotionAllowed ? next : nil
        guard want != headHeld, let engine else { return }
        let now = Self.now()
        if let old = headHeld { pe_pad_zone(engine, pe_input_named(old.rawValue), false, now) }
        if let want { pe_pad_zone(engine, pe_input_named(want.rawValue), true, now) }
        headHeld = want
    }
    func headMovement(_ dx: Int, _ dy: Int) {
        guard headMotionAllowed else { return }
        move(dx, dy)
    }

    func stop() {
        SteamControllerUSB.shared.remove(steamReaderID)
        PadHeadTracking.shared.configure(profileID: nil, settings: nil)
        keepGyroBias()
        if let e = engine { pe_release_all(e, Self.now()); pe_destroy(e) }; engine = nil
        MacControllerSeats.shared.stopAll()
        timer?.invalidate(); timer = nil; feed.stop()
        PadCapture.shared.stop()
    }

    // MARK: Routines

    /// Routines send their keys, mouse and controller through the same paths as profiles: to the front stream, a
    /// Windows game's controller, or macOS.
    func routineKey(_ k: Int, _ down: Bool) { key(k, down) }
    func routineMouse(_ b: Int, _ down: Bool) { mouse(b, down) }
    func routineMove(_ dx: Int, _ dy: Int) { move(dx, dy) }
    /// In a stream in front: the host's pointer to where this Mac screen point falls in the picture. Recording
    /// starts with this, so a routine recorded in a stream begins from a position it can return to.
    func alignStreamPointer(_ p: CGPoint) {
        guard streaming, let s = stream, let f = s.pictureFraction(forScreenPoint: p) else { return }
        s.absoluteMouse(f)
    }
    /// The pointer to a spot on the screen. In a stream, the host's pointer goes to the same spot of the picture
    /// (the stream sends exact positions even while it holds the mouse); in a game Nokcandu holds the mouse for,
    /// only relative movement applies.
    func routineMoveTo(_ p: CGPoint) {
        if Routines.capturingOutputs { Routines.shared.recordOutput(.moveTo(p.x, p.y)) }
        if streaming { alignStreamPointer(p); return }
        guard PadCapture.shared.targetPID == nil else { return }
        absolutePointer = nil
        let now = Self.now()
        CGWarpMouseCursorPosition(p)
        pointerContinuity.posted(p, at: now)
        if let ev = PadMouseEvent.movement(at: p, dx: 0, dy: 0, heldButtons: buttonsDown, flags: flags) { ev.post(tap: .cghidEventTap) }
    }
    func routineWheel(_ n: Int) { wheel(n) }
    func routinePad(button b: Int, _ down: Bool) { padOut(button: b, down) }
    func routinePad(axis a: Int, _ v: Int) { padOut(axis: a, v) }

    private func wheel(_ n: Int) {
        if Routines.capturingOutputs { Routines.shared.recordOutput(.scroll(n)) }
        if streaming { stream?.wheel(n); return }
        CGEvent(scrollWheelEvent2Source: PadEventSource.source(), units: .line, wheelCount: 1, wheel1: Int32(n), wheel2: 0, wheel3: 0)?.post(tap: .cghidEventTap)
    }
    /// Sideways: + right, − left (macOS's second wheel is + left).
    private func hwheel(_ n: Int) {
        if streaming { stream?.hwheel(n); return }
        CGEvent(scrollWheelEvent2Source: PadEventSource.source(), units: .line, wheelCount: 2, wheel1: 0, wheel2: Int32(-n), wheel3: 0)?.post(tap: .cghidEventTap)
    }
}

private extension String { var nilIfEmptyPad: String? { isEmpty ? nil : self } }
