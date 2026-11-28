import AppKit
import CoreMotion
import SwiftUI
import NokcanduCore

/// Experimental profile-selected source. Does not change pairing or audio configuration.
@MainActor
final class PadHeadTracking: ObservableObject {
    static let shared = PadHeadTracking()
    @Published private(set) var enabled = false
    @Published private(set) var status = "Not started"
    @Published private(set) var profileID: String?
    private var settings: PadHeadMotionSettings?
    private var motionActive = false
    /// Refresh after input/layer transitions too, even if no headphone sample arrives between them.
    @discardableResult func refreshActivation() -> Bool {
        let active = enabled && settings.map { DesktopPad.shared.headMotionAllowed(settings: $0) } == true
        if active != motionActive {
            transform.recenter(); stickTransform.recenter(); motionActive = active
            DesktopPad.shared.releaseHeadStick()
        }
        return active
    }
    func configure(profileID: String?, settings: PadHeadMotionSettings?) {
        let next = settings?.included == true ? settings?.normalized : nil
        guard self.profileID != profileID || self.settings != next else { return }
        let sourceChanged = self.profileID != profileID || self.settings?.enabled != next?.enabled
        self.profileID = profileID; self.settings = next
        transform.recenter(); stickTransform.recenter(); DesktopPad.shared.releaseHeadStick(); lastPID = nil
        if sourceChanged { setEnabled(profileID != nil && next?.enabled == true) }
    }
    func retry() {
        guard profileID != nil, settings?.enabled == true else { return }
        setEnabled(true)
    }
    private var manager: CMHeadphoneMotionManager?
    private var sessionID = UUID()
    private var transform = PadHeadMotion()
    private var stickTransform = PadHeadStick()
    /// Where the head points for the overlay's head-motion picture, active or not.
    private var shownTransform = PadHeadStick()
    private var directions = PadHeadDirections()
    private var lastPID: pid_t?
    /// Headphones going away (disconnected, out of the ear, taken off): nothing held stays held. macOS tells us when
    /// they disconnect; if updates just stop, the watchdog lets go after half a second.
    private let link = HeadphoneLink()
    private var watchdog: Timer?
    private var lastSample = 0.0, lostSince: Double?
    static let silence = 0.5
    /// Settling after a start, a restart or the headphones coming back: the centre is taken once the head has been
    /// still for a moment (putting earbuds in, the head is usually turned or tipped), up to a few seconds; nothing
    /// is pressed or moved until then.
    private var settlingSince: Double?, stillSince: Double?
    static let stillFor = 0.4, settleAtMost = 3.0, stillRate = 0.35   // seconds, seconds, radians a second

    /// True while settling: the sample only keeps the centre unset.
    private func settling(_ motion: CMDeviceMotion, now: Double) -> Bool {
        guard let since = settlingSince else { return false }
        let r = motion.rotationRate, rate = (r.x * r.x + r.y * r.y + r.z * r.z).squareRoot()
        if rate < Self.stillRate { stillSince = stillSince ?? now } else { stillSince = nil }
        transform.recenter(); stickTransform.recenter(); shownTransform.recenter(); directions.reset()
        DesktopPad.shared.releaseHeadStick()
        if now - since > Self.settleAtMost || (stillSince.map { now - $0 >= Self.stillFor } ?? false) {
            settlingSince = nil; stillSince = nil          // the next sample is the centre
        }
        return true
    }

    private func lose(_ why: String) {
        guard lostSince == nil else { return }
        lostSince = CACurrentMediaTime()
        transform.recenter(); stickTransform.recenter(); shownTransform.recenter(); directions.reset()
        DesktopPad.shared.releaseHeadStick()
        HeadMotionOverlay.shared.moved(nil)
        status = why
    }

    private func setEnabled(_ on: Bool) {
        sessionID = UUID()
        watchdog?.invalidate(); watchdog = nil; lostSince = nil; lastSample = 0
        settlingSince = on ? CACurrentMediaTime() : nil; stillSince = nil
        manager?.stopDeviceMotionUpdates(); manager?.delegate = nil; manager = nil
        enabled = false; motionActive = false; transform.recenter(); stickTransform.recenter(); shownTransform.recenter(); DesktopPad.shared.releaseHeadStick(); lastPID = nil
        HeadMotionOverlay.shared.moved(nil)
        guard on else { status = "Off"; return }
        guard Bundle.main.object(forInfoDictionaryKey: "NSMotionUsageDescription") != nil else {
            status = "Requires a packaged build with a motion permission description"; return
        }
        // Construct/access CoreMotion only for an explicitly opted-in active profile.
        let manager = CMHeadphoneMotionManager()
        self.manager = manager
        guard manager.isDeviceMotionAvailable else { status = "No compatible headphone motion available"; return }
        enabled = true; status = "Waiting for headphone motion"
        let session = sessionID
        link.disconnected = { [weak self] in
            guard let self, self.sessionID == session else { return }
            self.lose("Headphones disconnected: waiting for them")
        }
        manager.delegate = link
        watchdog = Timer.scheduledTimer(withTimeInterval: 0.2, repeats: true) { [weak self] _ in
            MainActor.assumeIsolated {
                guard let self, self.sessionID == session, self.lastSample > 0,
                      CACurrentMediaTime() - self.lastSample > Self.silence else { return }
                self.lose("Headphone motion stopped: waiting for it")
            }
        }
        manager.startDeviceMotionUpdates(to: .main) { [weak self] motion, error in
            MainActor.assumeIsolated {
                guard let self, self.enabled, self.sessionID == session else { return }
                guard let motion, error == nil else {
                    self.setEnabled(false); self.status = "Headphone motion stopped or permission unavailable"; return
                }
                let now = CACurrentMediaTime()
                self.lastSample = now
                if self.lostSince != nil { self.lostSince = nil; self.settlingSince = now; self.stillSince = nil }
                if self.settling(motion, now: now) { return }
                guard let settings = self.settings, settings.enabled else { return }
                let pid = NSWorkspace.shared.frontmostApplication?.processIdentifier
                if self.lastPID != pid { self.transform.recenter(); self.stickTransform.recenter(); self.shownTransform.recenter(); DesktopPad.shared.releaseHeadStick(); self.lastPID = pid }
                let active = self.refreshActivation()
                if settings.output == .mouse {
                    let (x, y) = self.transform.sample(yaw: motion.attitude.yaw, pitch: motion.attitude.pitch,
                        sensitivity: settings.sensitivity, deadZone: settings.deadZone, smoothing: settings.smoothing, active: active)
                    if x != 0 || y != 0 { DesktopPad.shared.headMovement(settings.invertX ? -x : x, settings.invertY ? -y : y) }
                } else if settings.output == .directions {
                    let (x, y) = self.stickTransform.sample(yaw: motion.attitude.yaw, pitch: motion.attitude.pitch,
                        range: settings.stickRange, deadZone: settings.deadZone, smoothing: settings.smoothing, active: active,
                        settleTime: settings.settleTime ?? 0, settleBelow: settings.selectAt * 0.8, now: motion.timestamp)
                    let pick = active ? self.directions.update(x: settings.invertX ? -x : x, y: settings.invertY ? y : -y,
                                                               sectors: settings.sectors, selectAt: settings.selectAt) : nil
                    if !active { self.directions.reset() }
                    DesktopPad.shared.headDirection(pick)
                } else {
                    let (x,y) = self.stickTransform.sample(yaw:motion.attitude.yaw,pitch:motion.attitude.pitch,
                        range:settings.stickRange,deadZone:settings.deadZone,smoothing:settings.smoothing,active:active,
                        settleTime:settings.settleTime ?? 0,settleBelow:0.2,now:motion.timestamp)
                    if active { DesktopPad.shared.headStick(settings.invertX ? -x:x,settings.invertY ? -y:y,right:settings.output == .rightStick) }
                    else { DesktopPad.shared.releaseHeadStick() }
                }
                if HeadMotionOverlay.shared.wanted {
                    let range = settings.output == .mouse ? 0.35 : settings.stickRange
                    let (sx, sy) = self.shownTransform.sample(yaw: motion.attitude.yaw, pitch: motion.attitude.pitch,
                        range: range, deadZone: settings.deadZone, smoothing: 1, active: true,
                        settleTime: settings.output == .mouse ? 0 : settings.settleTime ?? 0,
                        settleBelow: settings.output == .directions ? settings.selectAt * 0.8 : 0.2, now: motion.timestamp)
                    // The picture's y is up; the stick's is down.
                    HeadMotionOverlay.shared.moved(.init(x: settings.invertX ? -sx : sx, y: settings.invertY ? sy : -sy,
                        dead: settings.output == .directions ? settings.selectAt : min(1, settings.deadZone / max(0.001, range)),
                        active: active, output: settings.output, sectors: settings.sectors))
                }
                let status = self.motionActive ? "Headphone motion active" : "Headphone motion paused / waiting for activation"
                if self.status != status { self.status = status }
            }
        }
    }
    func recenter() { transform.recenter(); stickTransform.recenter(); shownTransform.recenter(); directions.reset(); DesktopPad.shared.releaseHeadStick() }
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
        Section("AirPods / Headphones") {
            Toggle("Use head motion in this profile", isOn: $settings.enabled)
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
                    Text("Show it with the controller overlay: Settings → Controller overlay → Headphone motion picture.").font(.caption).foregroundStyle(.secondary)
                    ForEach(PadHeadDirections.inputs(settings.sectors), id: \.self) { i in
                        DisclosureGroup(i.title(family)) { editInput(i) }
                    }
                } else if settings.output != .mouse {
                    Text("Uses the selected stick’s settings and active layer: map its directions to WASD or other keys, macros and actions. For a held radial menu, choose the same stick in the menu, bind a controller button to open it while held, and turn your head to select. Physical stick input combines with head motion; the stronger deflection wins. This is input to Nokcandu’s mapping engine, not a new Windows gamepad.").font(.caption).foregroundStyle(.secondary)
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
                SettledSlider(value: $settings.deadZone, in: 0...0.01) { Text("Dead zone") }
                Toggle("Invert left / right", isOn: $settings.invertX)
                Toggle("Invert up / down", isOn: $settings.invertY)
            }
            Text("Gyro off while held pauses controller and headset motion together. Mouse output uses the foreground application’s capture rule. Hardware and audio coexistence need testing.")
                .font(.caption).foregroundStyle(.secondary)
            if head.profileID == profileID {
                Text(head.status).font(.caption)
                Button("Recenter Head Motion") { head.recenter() }.disabled(!head.enabled)
                if !head.enabled && settings.enabled { Button("Retry Headphone Motion") { head.retry() } }
            } else {
                Text("This profile is not currently active. Its headphone source is saved for when you use it.").font(.caption).foregroundStyle(.secondary)
            }
            Button("Remove Headphone Source", role: .destructive, action: remove)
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
