import AppKit
import CoreMotion
import Network
import SwiftUI
import NokcanduCore
import NokcanduAddonKit

/// Experimental profile-selected source: the Mac's headphones (AirPods and the like) or opentrack-format UDP (a phone
/// app such as SmoothTrack, opentrack itself, or another head tracker). Does not change pairing or audio configuration.
@MainActor
final class PadHeadTracking: ObservableObject {
    static let shared = PadHeadTracking()
    @Published private(set) var enabled = false
    @Published private(set) var status = "Not started"
    @Published private(set) var profileID: String?
    private var settings: PadHeadMotionSettings?
    private var motionActive = false
    /// Held by a "Precise head motion while held" button: head motion moves about a third as far.
    var precise = false
    static let preciseScale = 0.3
    /// Refresh after input/layer transitions too, even if no headphone sample arrives between them.
    @discardableResult func refreshActivation() -> Bool {
        let active = enabled && settings.map { DesktopPad.shared.headMotionAllowed(settings: $0) } == true
        if active != motionActive {
            resetTransforms(); motionActive = active
        }
        return active
    }
    func configure(profileID: String?, settings: PadHeadMotionSettings?) {
        let next = settings?.included == true ? settings?.normalized : nil
        guard self.profileID != profileID || self.settings != next else { return }
        let sourceChanged = self.profileID != profileID || self.settings?.enabled != next?.enabled
            || self.settings?.source != next?.source || self.settings?.udpPort != next?.udpPort
        self.profileID = profileID; self.settings = next
        resetTransforms(); lastPID = nil
        if profileID == nil { precise = false }
        if sourceChanged { setEnabled(profileID != nil && next?.enabled == true) }
    }
    func retry() {
        guard profileID != nil, settings?.enabled == true else { return }
        setEnabled(true)
    }
    private var manager: CMHeadphoneMotionManager?
    private var udp: NWListener?
    private var senders: [NWConnection] = []
    private var lastUDP: (yaw: Double, pitch: Double, time: Double)?
    private var sessionID = UUID()
    private var transform = PadHeadMotion()
    private var stickTransform = PadHeadStick()
    /// Where the head points for the overlay's head-motion picture, active or not.
    private var shownTransform = PadHeadStick()
    private var directions = PadHeadDirections()
    private var poseFilter = PadHeadPoseFilter()
    private var lastPID: pid_t?
    /// The source going away (headphones disconnected, out of the ear, taken off; a phone app stopping): nothing held
    /// stays held. macOS tells us when headphones disconnect; if updates just stop, the watchdog lets go after half a
    /// second.
    private let link = HeadphoneLink()
    private var watchdog: Timer?
    private var lastSample = 0.0, lostSince: Double?
    static let silence = 0.5
    /// Settling after a start, a restart or the source coming back: the centre is taken once the head has been
    /// still for a moment (putting earbuds in, the head is usually turned or tipped), up to a few seconds; nothing
    /// is pressed or moved until then.
    private var settlingSince: Double?, stillSince: Double?
    static let stillFor = 0.4, settleAtMost = 3.0, stillRate = 0.35   // seconds, seconds, radians a second

    private func resetTransforms() {
        transform.recenter(); stickTransform.recenter(); shownTransform.recenter(); directions.reset(); poseFilter.reset()
        DesktopPad.shared.releaseHeadStick()
    }

    /// True while settling: the sample only keeps the centre unset. `rate`: how fast the head turns (radians a second).
    private func settling(rate: Double, now: Double) -> Bool {
        guard let since = settlingSince else { return false }
        if rate < Self.stillRate { stillSince = stillSince ?? now } else { stillSince = nil }
        resetTransforms()
        if now - since > Self.settleAtMost || (stillSince.map { now - $0 >= Self.stillFor } ?? false) {
            settlingSince = nil; stillSince = nil          // the next sample is the centre
        }
        return true
    }

    private func lose(_ why: String) {
        guard lostSince == nil else { return }
        lostSince = CACurrentMediaTime()
        resetTransforms()
        HeadMotionOverlay.shared.moved(nil)
        status = why
    }

    private func stopSources() {
        manager?.stopDeviceMotionUpdates(); manager?.delegate = nil; manager = nil
        udp?.cancel(); udp = nil
        senders.forEach { $0.cancel() }; senders = []
        lastUDP = nil
    }

    private func setEnabled(_ on: Bool) {
        sessionID = UUID()
        watchdog?.invalidate(); watchdog = nil; lostSince = nil; lastSample = 0
        settlingSince = on ? CACurrentMediaTime() : nil; stillSince = nil
        stopSources()
        enabled = false; motionActive = false; resetTransforms(); lastPID = nil
        HeadMotionOverlay.shared.moved(nil)
        guard on else { status = "Off"; return }
        let session = sessionID
        let silent = settings?.source == .openTrack ? "No opentrack packets for a moment: waiting for them" : "Headphone motion stopped: waiting for it"
        watchdog = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.sessionID == session, self.lastSample > 0,
                      CACurrentMediaTime() - self.lastSample > Self.silence else { return }
                self.lose(silent)
            }
        }
        if settings?.source == .openTrack { startUDP(port: settings?.udpPort ?? 4242, session: session) }
        else { startHeadphones(session: session) }
    }

    private func startHeadphones(session: UUID) {
        guard Bundle.main.object(forInfoDictionaryKey: "NSMotionUsageDescription") != nil else {
            status = "Requires a packaged build with a motion permission description"; return
        }
        // Construct/access CoreMotion only for an explicitly opted-in active profile.
        let manager = CMHeadphoneMotionManager()
        self.manager = manager
        guard manager.isDeviceMotionAvailable else { status = "No compatible headphone motion available"; return }
        enabled = true; status = "Waiting for headphone motion"
        link.disconnected = { [weak self] in
            guard let self, self.sessionID == session else { return }
            self.lose("Headphones disconnected: waiting for them")
        }
        manager.delegate = link
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, error in
            MainActor.assumeIsolated {
                guard let self, self.enabled, self.sessionID == session else { return }
                guard let motion, error == nil else {
                    self.setEnabled(false); self.status = "Headphone motion stopped or permission unavailable"; return
                }
                let r = motion.rotationRate
                self.sample(yaw: motion.attitude.yaw, pitch: motion.attitude.pitch, rate: (r.x * r.x + r.y * r.y + r.z * r.z).squareRoot(),
                            time: motion.timestamp, source: "Headphone motion")
            }
        }
    }

    /// opentrack-format UDP on `port`, from any sender (a phone on the network, or opentrack on this Mac). Only while
    /// a profile using it is active.
    private func startUDP(port: Int, session: UUID) {
        guard let p = NWEndpoint.Port(rawValue: UInt16(clamping: port)) else { status = "Choose a UDP port from 1024 to 65535"; return }
        let params = NWParameters.udp
        params.allowLocalEndpointReuse = true
        guard let listener = try? NWListener(using: params, on: p) else { status = "Couldn't listen on UDP port \(port) (another app may be using it)"; return }
        udp = listener
        enabled = true; status = "Waiting for opentrack packets on UDP port \(port)"
        listener.stateUpdateHandler = { [weak self] state in
            guard case .failed(let error) = state else { return }
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self, self.sessionID == session else { return }
                self.stopSources(); self.enabled = false
                self.status = "Couldn't listen on UDP port \(port): \(error.localizedDescription)"
            } }
        }
        listener.newConnectionHandler = { [weak self] connection in
            DispatchQueue.main.async { MainActor.assumeIsolated {
                guard let self, self.sessionID == session else { connection.cancel(); return }
                // A few senders at most (a phone that changed address, opentrack restarting): the oldest goes.
                if self.senders.count >= 4 { self.senders.removeFirst().cancel() }
                self.senders.append(connection)
                connection.start(queue: .main)
                self.receive(connection, session: session)
            } }
        }
        listener.start(queue: .main)
    }

    private func receive(_ connection: NWConnection, session: UUID) {
        connection.receiveMessage { [weak self] data, _, _, error in
            MainActor.assumeIsolated {
                guard let self, self.sessionID == session, self.enabled else { return }
                if let data, let pose = OpenTrackPacket.parse(data) {
                    let now = CACurrentMediaTime()
                    var rate = 0.0
                    if let last = self.lastUDP, now > last.time {
                        let dy = atan2(sin(pose.yaw - last.yaw), cos(pose.yaw - last.yaw)), dp = pose.pitch - last.pitch
                        rate = (dy * dy + dp * dp).squareRoot() / max(0.001, now - last.time)
                    }
                    self.lastUDP = (pose.yaw, pose.pitch, now)
                    self.sample(yaw: pose.yaw, pitch: pose.pitch, rate: rate, time: now, source: "opentrack")
                }
                if error == nil { self.receive(connection, session: session) }
            }
        }
    }

    /// One head pose from either source (radians; yaw positive to the left, pitch positive up).
    private func sample(yaw rawYaw: Double, pitch rawPitch: Double, rate: Double, time: Double, source: String) {
        let now = CACurrentMediaTime()
        lastSample = now
        if lostSince != nil { lostSince = nil; settlingSince = now; stillSince = nil }
        if settling(rate: rate, now: now) { return }
        guard let settings, settings.enabled else { return }
        let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
        if lastPID != pid { resetTransforms(); lastPID = pid }
        let active = refreshActivation()
        // Adaptive smoothing filters the pose itself; the transforms then follow it directly.
        var yaw = rawYaw, pitch = rawPitch, smoothing = settings.smoothing
        if settings.adaptive { (yaw, pitch) = poseFilter.filter(yaw: rawYaw, pitch: rawPitch, at: time, response: settings.smoothing); smoothing = 1 }
        let fine = precise ? Self.preciseScale : 1
        if settings.output == .mouse {
            let (x, y) = transform.sample(yaw: yaw, pitch: pitch, sensitivity: settings.sensitivity * fine, deadZone: settings.deadZone,
                                          smoothing: smoothing, active: active, curve: settings.curve, now: time)
            if x != 0 || y != 0 { DesktopPad.shared.headMovement(settings.invertX ? -x : x, settings.invertY ? -y : y) }
        } else if settings.output == .directions {
            let (x, y) = stickTransform.sample(yaw: yaw, pitch: pitch, range: settings.stickRange, deadZone: settings.deadZone,
                                               smoothing: smoothing, active: active, settleTime: settings.settleTime ?? 0,
                                               settleBelow: settings.selectAt * 0.8, now: time)
            let pick = active ? directions.update(x: settings.invertX ? -x : x, y: settings.invertY ? y : -y,
                                                  sectors: settings.sectors, selectAt: settings.selectAt) : nil
            if !active { directions.reset() }
            DesktopPad.shared.headDirection(pick)
        } else {
            var (x, y) = stickTransform.sample(yaw: yaw, pitch: pitch, range: settings.stickRange, deadZone: settings.deadZone,
                                               smoothing: smoothing, active: active, settleTime: settings.settleTime ?? 0,
                                               settleBelow: 0.2, now: time)
            x = PadHeadCurve.stick(x, curve: settings.curve) * fine; y = PadHeadCurve.stick(y, curve: settings.curve) * fine
            if active { DesktopPad.shared.headStick(settings.invertX ? -x : x, settings.invertY ? -y : y, right: settings.output == .rightStick) }
            else { DesktopPad.shared.releaseHeadStick() }
        }
        if HeadMotionOverlay.shared.wanted {
            let range = settings.output == .mouse ? 0.35 : settings.stickRange
            let (sx, sy) = shownTransform.sample(yaw: yaw, pitch: pitch, range: range, deadZone: settings.deadZone, smoothing: 1, active: true,
                                                 settleTime: settings.output == .mouse ? 0 : settings.settleTime ?? 0,
                                                 settleBelow: settings.output == .directions ? settings.selectAt * 0.8 : 0.2, now: time)
            // The picture's y is up; the stick's is down.
            HeadMotionOverlay.shared.moved(.init(x: settings.invertX ? -sx : sx, y: settings.invertY ? sy : -sy,
                dead: settings.output == .directions ? settings.selectAt : min(1, settings.deadZone / max(0.001, range)),
                active: active, output: settings.output, sectors: settings.sectors))
        }
        let status = motionActive ? "\(source) active" : "\(source) paused / waiting for activation"
        if self.status != status { self.status = status }
    }
    func recenter() { resetTransforms() }
}

struct PadHeadTrackingSettings: View {
    @ObservedObject private var head = PadHeadTracking.shared
    var body: some View {
        Section("Headphone motion") {
            Text("Add AirPods / Headphones using Add Device in a controller profile. Its output, sensitivity and response are saved with that profile and run only while it is active.")
                .font(.caption).foregroundStyle(.secondary)
            Text(head.status).font(.caption)
        }
    }
}

struct PadHeadProfileSettings: View {
    /// Optional: the centre slowly follows the head while it stays inside, so only deliberate turns count.
    @ViewBuilder var settleControls: some View {
        Toggle("Recentre slowly while in the dead zone", isOn: Binding(get: { settings.settleTime != nil }, set: { settings.settleTime = $0 ? 3 : nil }))
        if let t = settings.settleTime {
            SettledSlider(value: Binding(get: { t }, set: { settings.settleTime = $0 }), in: 0.5...10, step: 0.5) { Text("Follows within") }
            Text(String(format: "While your head stays in %@, the centre follows it over about %.1f s: slow drift and shifting how you sit fade away, and only a quicker, deliberate turn reaches the edge.", settings.output == .directions ? "the dead zone (the inner circle, inside \"Turn to pick\")" : "the dead zone (the middle)", t))
                .font(.caption).foregroundStyle(.secondary)
        }
    }
    @Binding var settings: PadHeadMotionSettings
    let profileID: String
    let layers: [String]
    let family: Controllers.Family?
    let remove: () -> Void
    let editStick: (Int) -> Void
    var editInput: (PadProfiles.Input) -> AnyView = { _ in AnyView(EmptyView()) }
    @ObservedObject private var head = PadHeadTracking.shared
    var body: some View {
        Section("Head Motion") {
            Toggle("Use head motion in this profile", isOn: $settings.enabled)
            Picker("Source", selection: $settings.source) {
                ForEach(PadHeadMotionSettings.Source.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            if settings.source == .openTrack {
                HStack {
                    Text("UDP port")
                    TextField("4242", value: $settings.udpPort, format: .number.grouping(.never)).frame(width: 70).multilineTextAlignment(.trailing)
                }
                Text("Send opentrack-format UDP to this Mac's address on this port: from a head-tracking phone app (SmoothTrack, for example), from opentrack's \"UDP over network\" output, or from another tracker. Nokcandu listens only while this profile is active.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Text("Head motion can move the mouse, feed this profile’s left/right stick mappings, or work as its own radial menu: each direction you turn to is an input you can set to anything (keys, mouse buttons, macros, layers, with tap, hold and toggle). Requires compatible motion-capable headphones selected by macOS and Motion permission. Adding this source opts this profile in; it starts when this profile becomes active. This does not create a Windows controller or change audio settings.")
                .font(.caption).foregroundStyle(.secondary)
            if settings.enabled {
                Picker("Head motion controls",selection:$settings.output) {
                    ForEach(PadHeadMotionSettings.Output.allCases,id: \.self) { Text($0.title).tag($0) }
                }
                if settings.output == .directions {
                    Picker("Directions", selection: $settings.sectors) { Text("4").tag(4); Text("8").tag(8) }.pickerStyle(.segmented)
                    SettledSlider(value: $settings.stickRange, in: 0.05...1) { Text("Head turn for the edge") }
                    Text(String(format: "Edge of the menu: %.0f°", settings.stickRange * 180 / Double.pi)).font(.caption)
                    SettledSlider(value: $settings.selectAt, in: 0.15...0.9) { Text("Turn to pick") }
                    Text(String(format: "A direction is held once you turn %.0f° (%.0f%% of the way out), and let go when you come back.", settings.selectAt * settings.stickRange * 180 / Double.pi, settings.selectAt * 100))
                        .font(.caption).foregroundStyle(.secondary)
                    settleControls
                    Text("Show it with the controller overlay: Controls → 3D Overlay → Headphone motion picture.").font(.caption).foregroundStyle(.secondary)
                    ForEach(PadHeadDirections.inputs(settings.sectors), id: \.self) { i in
                        DisclosureGroup(i.title(family)) { editInput(i) }.disclosureGroupStyle(WholeRowDisclosureStyle())
                    }
                } else if settings.output != .mouse {
                    Text("Uses the selected stick’s settings and active layer: map its directions to WASD or other keys, macros and actions. For a held radial menu, choose the same stick in the menu, bind a controller button to open it while held, and turn your head to select. Physical stick input combines with head motion; the stronger deflection wins. This is input to Nokcandu’s mapping engine, not a new gamepad.").font(.caption).foregroundStyle(.secondary)
                    Button("Edit \(settings.output == .rightStick ? "right" : "left") stick mappings") { editStick(settings.output == .rightStick ? 1 : 0) }
                    SettledSlider(value:$settings.stickRange,in:0.05...1) { Text("Head turn for full stick") }
                    settleControls
                    Text(String(format:"Full deflection: %.0f°",settings.stickRange*180/Double.pi)).font(.caption)
                }
                Picker("Activate head motion", selection: $settings.activation) {
                    ForEach(PadHeadMotionSettings.Activation.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                if settings.activation == .whileHeld {
                    Picker("Hold button", selection: $settings.activationButton) {
                        ForEach(PadProfiles.Input.padButtons) { Text($0.title(family)).tag($0) }
                    }
                    Text("Adds headphone motion while this button is physically held. Controller gyro and this button’s other mappings continue normally. Set the button to Nothing if you want it only for activation.").font(.caption).foregroundStyle(.secondary)
                } else if settings.activation == .inLayer {
                    Picker("Active layer", selection: $settings.activationLayer) {
                        Text("Choose a layer…").tag("")
                        if !settings.activationLayer.isEmpty && !layers.contains(settings.activationLayer) {
                            Text("Missing: \(settings.activationLayer)").tag(settings.activationLayer)
                        }
                        ForEach(layers, id: \.self) { Text($0).tag($0) }
                    }
                    Text("Headphone motion is inactive outside this layer. Use an ordinary Hold Layer or Toggle Layer button to enter it; controller gyro keeps its existing layer settings.").font(.caption).foregroundStyle(.secondary)
                }
                if settings.output == .mouse { SettledSlider(value: $settings.sensitivity, in: 100...5000) { Text("Sensitivity") } }
                SettledSlider(value: $settings.smoothing, in: 0.05...1) { Text("Response") }
                Toggle("Adaptive smoothing", isOn: $settings.adaptive)
                Text(settings.adaptive ? "Steady when your head is still, and no lag on quick turns (One Euro filter). Response sets how steady it is at rest." : "Off: Response smooths every movement the same.")
                    .font(.caption).foregroundStyle(.secondary)
                if settings.output != .directions {
                    SettledSlider(value: $settings.curve, in: PadHeadCurve.range) { Text("Response curve") }
                    Text(settings.curve <= 1.001 ? "Linear: head motion maps one to one." : String(format: "%.1f: small head motions are finer and big ones go further.", settings.curve))
                        .font(.caption).foregroundStyle(.secondary)
                }
                SettledSlider(value: $settings.deadZone, in: 0...0.01) { Text("Dead zone") }
                Toggle("Invert left / right", isOn: $settings.invertX)
                Toggle("Invert up / down", isOn: $settings.invertY)
            }
            Text("Map a button to Recenter head motion, or to Precise head motion while held (about a third as far, for fine aiming). Gyro off while held pauses controller and headset motion together. Mouse output uses the foreground application’s capture rule. Hardware and audio coexistence need testing.")
                .font(.caption).foregroundStyle(.secondary)
            if head.profileID == profileID {
                Text(head.status).font(.caption)
                Button("Recenter Head Motion") { head.recenter() }.disabled(!head.enabled)
                if !head.enabled && settings.enabled { Button("Retry Head Motion") { head.retry() } }
            } else {
                Text("This profile is not currently active. Its head motion source is saved for when you use it.").font(.caption).foregroundStyle(.secondary)
            }
            Button("Remove Head Motion", role: .destructive, action: remove)
        }
    }
}

/// Tells the head tracker when macOS reports the headphones disconnected.
final class HeadphoneLink: NSObject, CMHeadphoneMotionManagerDelegate, @unchecked Sendable {
    @MainActor var disconnected: (() -> Void)?
    nonisolated func headphoneMotionManagerDidDisconnect(_ manager: CMHeadphoneMotionManager) {
        DispatchQueue.main.async { MainActor.assumeIsolated { self.disconnected?() } }
    }
    nonisolated func headphoneMotionManagerDidConnect(_ manager: CMHeadphoneMotionManager) {}
}
