import AppKit
import GameController
import Network
import NokcanduCore

/// What the DualSense's adaptive triggers do outside a stream, and the DSX bridge.
///
/// Who decides, first to last: a stream's host (StreamInput sets the triggers itself while a stream does; this
/// stays out of the way), a Windows game mod talking DSX (while it keeps sending, and for `gameHold` after),
/// then the controller profile in use (its own setting, or its layer's). With none of these, triggers are normal.
@MainActor
final class DualSenseEffects: ObservableObject {
    static let shared = DualSenseEffects()

    // MARK: Profile

    /// The profile's setting for the layer that's on (DesktopPad keeps this current); nil: none.
    private var profileTriggers: PadAdaptiveTriggers?
    func setProfile(_ t: PadAdaptiveTriggers?) {
        let t = (t?.isOff ?? true) ? nil : t
        guard t != profileTriggers else { return }
        profileTriggers = t
        refresh()
    }

    /// A stream's host is setting the triggers (StreamInput): leave them to it until it stops.
    var hostControls = false { didSet { if !hostControls && oldValue { shown = [:]; refresh() } } }

    // MARK: Applying

    /// The effect each trigger has now (index 0 left, 1 right) per controller, so the same one isn't sent again.
    private var shown: [ObjectIdentifier: [StreamAdaptiveTrigger]] = [:]
    /// What the game set through DSX, per DualSense (by its position among connected DualSense controllers).
    private var game: [Int: (left: StreamAdaptiveTrigger?, right: StreamAdaptiveTrigger?, at: Date)] = [:]
    /// A game that stops sending gives the triggers back to the profile after this long.
    static let gameHold: TimeInterval = 10
    private var holdTimer: Timer?
    private var watching = false

    /// DualSense controllers macOS has (a copy of one Nokcandu took over is left out: GameController can't reach it).
    private var dualSenses: [GCDualSenseGamepad] {
        GCController.controllers().filter { !ControllerTakeover.shared.isTakenOver(category: $0.productCategory) }
            .compactMap { $0.extendedGamepad as? GCDualSenseGamepad }
    }

    func refresh() {
        watchControllers()
        guard !hostControls else { return }
        let now = Date()
        func effects(_ n: Int) -> [StreamAdaptiveTrigger] {
            let g = game[n].flatMap { now.timeIntervalSince($0.at) < Self.gameHold ? $0 : nil }
            return [g?.left ?? profileTriggers?.left.effect ?? .off, g?.right ?? profileTriggers?.right.effect ?? .off]
        }
        let pads = dualSenses
        for (n, ds) in pads.enumerated() { set(ds, effects(n)) }
        // DualSense controllers Nokcandu reads itself come after macOS's, and get their effects in its reports.
        if ControllerTakeover.shared.hasDualSense {
            let e = effects(pads.count)
            ControllerTakeover.shared.setDualSenseTriggers(left: e[0].rawEffect, right: e[1].rawEffect)
        }
    }

    /// Sends the current effects again (a controller was taken from macOS or handed back).
    func resync() { shown = [:]; refresh() }

    private func set(_ ds: GCDualSenseGamepad, _ effects: [StreamAdaptiveTrigger]) {
        let id = ObjectIdentifier(ds)
        guard shown[id] != effects else { return }
        shown[id] = effects
        Self.apply(effects[0], to: ds.leftTrigger)
        Self.apply(effects[1], to: ds.rightTrigger)
    }

    static func apply(_ e: StreamAdaptiveTrigger, to t: GCDualSenseAdaptiveTrigger) {
        func ten(_ z: [Float]) -> (Float, Float, Float, Float, Float, Float, Float, Float, Float, Float) {
            let v = (z + Array(repeating: 0, count: 10)).map { min(1, max(0, $0)) }
            return (v[0], v[1], v[2], v[3], v[4], v[5], v[6], v[7], v[8], v[9])
        }
        switch e {
        case .off: t.setModeOff()
        case .feedback(let z): t.setModeFeedback(resistiveStrengths: .init(values: ten(z)))
        case .feedbackFrom(let s, let k): t.setModeFeedbackWithStartPosition(s, resistiveStrength: k)
        case .weapon(let s, let e, let k): t.setModeWeaponWithStartPosition(s, endPosition: e, resistiveStrength: k)
        case .vibration(let z, let f): t.setModeVibration(amplitudes: .init(values: ten(z)), frequency: f)
        case .vibrationFrom(let s, let a, let f): t.setModeVibrationWithStartPosition(s, amplitude: a, frequency: f)
        }
    }

    /// New or reconnected controllers get the current effects (a reconnected controller starts normal).
    private func watchControllers() {
        guard !watching else { return }
        watching = true
        for name in [NSNotification.Name.GCControllerDidConnect, .GCControllerDidDisconnect] {
            NotificationCenter.default.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { DualSenseEffects.shared.shown = [:]; DualSenseEffects.shared.refresh() }
            }
        }
    }

    // MARK: DSX bridge

    /// On in Controller Settings (off by default): listens for DSX messages from Windows game mods.
    static let enabledKey = "dsxBridge"
    @Published private(set) var bridgeStatus = "Off"
    @Published private(set) var lastMessage: Date?
    private var listener: NWListener?
    private var connections: [ObjectIdentifier: NWConnection] = [:]
    private let netQueue = DispatchQueue(label: "nokcandu.dsx", qos: .userInitiated)
    /// Light bar colours DSX set, to put back when it stops.
    private var lit = false

    var bridgeOn: Bool {
        get { UserDefaults.standard.bool(forKey: Self.enabledKey) }
        set { UserDefaults.standard.set(newValue, forKey: Self.enabledKey); objectWillChange.send(); newValue ? startBridge() : stopBridge() }
    }

    /// At launch.
    func start() {
        watchControllers()
        if bridgeOn { startBridge() }
    }

    private func startBridge() {
        guard listener == nil else { return }
        let params = NWParameters.udp
        params.allowLocalEndpointReuse = false
        // Only this Mac: the bridge never listens on the network.
        params.requiredLocalEndpoint = NWEndpoint.hostPort(host: .ipv4(.loopback), port: NWEndpoint.Port(rawValue: DSXMessage.port)!)
        params.acceptLocalOnly = true
        let l: NWListener
        do { l = try NWListener(using: params) } catch {
            bridgeStatus = "Couldn't listen on 127.0.0.1:\(DSXMessage.port) (\(error.localizedDescription))"; return
        }
        l.stateUpdateHandler = { state in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                let me = DualSenseEffects.shared
                switch state {
                case .ready: me.bridgeStatus = "Listening on 127.0.0.1:\(DSXMessage.port)"
                case .failed(let e):
                    me.bridgeStatus = Self.portInUse(e) ? "Port \(DSXMessage.port) is in use by another app; quit it (DSX for Mac, say) and turn this on again" : "Stopped (\(e.localizedDescription))"
                    me.listener?.cancel(); me.listener = nil
                default: break
                }
            } }
        }
        l.newConnectionHandler = { c in
            DispatchQueue.main.async { MainActor.assumeIsolated { DualSenseEffects.shared.accept(c) } }
        }
        listener = l
        bridgeStatus = "Starting…"
        l.start(queue: netQueue)
        ControllerLog.add("DSX bridge: listening on 127.0.0.1:\(DSXMessage.port)")
    }

    private static func portInUse(_ e: NWError) -> Bool { if case .posix(let c) = e { return c == .EADDRINUSE }; return false }

    private func stopBridge() {
        listener?.cancel(); listener = nil
        for c in connections.values { c.cancel() }
        connections = [:]
        game = [:]; holdTimer?.invalidate(); holdTimer = nil
        if lit { PadFeedback.shared.light(nil, GCController.controllers()); lit = false }
        bridgeStatus = "Off"
        refresh()
    }

    private func accept(_ c: NWConnection) {
        // A few senders at most (one per game); the oldest goes when there are too many.
        if connections.count >= 8, let oldest = connections.first { oldest.value.cancel(); connections[oldest.key] = nil }
        connections[ObjectIdentifier(c)] = c
        c.stateUpdateHandler = { state in
            if case .cancelled = state { DispatchQueue.main.async { MainActor.assumeIsolated { DualSenseEffects.shared.connections[ObjectIdentifier(c)] = nil } } }
            if case .failed = state { c.cancel() }
        }
        c.start(queue: netQueue)
        Self.receive(c)
    }

    private nonisolated static func receive(_ c: NWConnection) {
        c.receiveMessage { data, _, _, error in
            if let data, !data.isEmpty {
                let messages = DSXMessage.parse(data)
                DispatchQueue.main.async { MainActor.assumeIsolated { DualSenseEffects.shared.handle(messages) } }
                // DSX answers each message; some mods wait for it before sending more.
                let reply = #"{"Status":"DSX Received UDP Instructions","TimeReceived":"\#(ISO8601DateFormatter().string(from: Date()))","isControllerConnected":true,"BatteryLevel":100}"#
                c.send(content: Data(reply.utf8), completion: .idempotent)
            }
            if error == nil { receive(c) } else { c.cancel() }
        }
    }

    private func handle(_ messages: [DSXMessage]) {
        guard listener != nil, !messages.isEmpty else { return }
        lastMessage = Date()
        let pads = dualSenses.compactMap(\.controller)
        for m in messages {
            switch m {
            case .trigger(let c, let right, let effect, let mode):
                guard let effect else {
                    ControllerLog.add("DSX bridge: trigger mode \(mode) has no equivalent on macOS; left as it is")
                    continue
                }
                var g = game[c] ?? (nil, nil, Date())
                if right { g.right = effect } else { g.left = effect }
                g.at = Date()
                game[c] = g
            case .light(let c, let r, let g, let b):
                guard pads.indices.contains(c) else { continue }
                PadFeedback.shared.light(String(format: "#%02X%02X%02X", r, g, b), [pads[c]]); lit = true
            case .rumble(let c, let light, let heavy):
                guard pads.indices.contains(c) else { continue }
                PadFeedback.shared.rumble([pads[c]], strength: max(light, heavy), seconds: 0.2)
            }
        }
        refresh()
        // When the game goes quiet, the profile's triggers (or normal) come back.
        holdTimer?.invalidate()
        holdTimer = Timer.scheduledTimer(withTimeInterval: Self.gameHold + 0.5, repeats: false) { _ in
            MainActor.assumeIsolated {
                let me = DualSenseEffects.shared
                me.game = [:]
                if me.lit { PadFeedback.shared.light(nil, GCController.controllers()); me.lit = false }
                me.refresh()
            }
        }
    }
}
