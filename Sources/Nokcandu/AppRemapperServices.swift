import AppKit
import Combine
import GameController
import NokcanduCore
import NokcanduAddonKit

/// What the remapper provides to the Streams addon (`RemapperServices`, in NokcanduAddonKit). Each member forwards to
/// the app's own controller, profile and feedback code, which the addon can't name.
@MainActor final class AppRemapperServices: RemapperServices {
    static let shared = AppRemapperServices()

    // Profiles
    var profilesEnabled: Bool { DesktopPad.shared.enabled }
    var everywhereProfileID: String? { DesktopPad.shared.everywhereID }
    var profileSettingsWillChange: AnyPublisher<Void, Never> { DesktopPad.shared.objectWillChange.eraseToAnyPublisher() }
    func editedProfiles(_ saved: [PadProfiles.Profile]) -> [PadProfiles.Profile] { PadProfileEdits.shared.profiles(saved) }
    var streamRoute: StreamPadRoute? {
        get { DesktopPad.shared.streamWindow }
        set { DesktopPad.shared.streamWindow = newValue }
    }
    func reevaluateProfiles() { DesktopPad.shared.evaluate(force: true) }
    func releaseStreamProfileOutputs() { DesktopPad.shared.releaseStreamProfileOutputs() }
    func rumbleProfileController(strength: Double, seconds: Double) {
        DesktopPad.shared.rumbleProfileController(strength: strength, seconds: seconds)
    }

    // Controllers
    func playerOneController() -> (gc: GCController?, mapped: String?) { Self.playerOne() }
    /// A controller set to Player 1 in the Controllers panel is player one; else the first macOS knows, else the
    /// first Nokcandu reads itself.
    static func playerOne() -> (gc: GCController?, mapped: String?) {
        let devices = ControllerDevices.shared
        let pads = GCController.controllers().filter { $0.extendedGamepad != nil }
        if let c = pads.first(where: { devices.seat(forSource: String(describing: ObjectIdentifier($0))) == .player(1) }) { return (c, nil) }
        if let m = MappedGamepads.shared.sources.sorted().first(where: { devices.seat(forSource: $0) == .player(1) }) { return (nil, m) }
        if let c = pads.first { return (c, nil) }
        return (nil, MappedGamepads.shared.sources.sorted().first)
    }
    func seat(forSource source: String) -> ControllerRoster.Seat { ControllerDevices.shared.seat(forSource: source) }
    var mappedSources: Set<String> { MappedGamepads.shared.sources }
    var mappedMotionSources: Set<String> { MappedGamepads.shared.motionSources }
    func startMappedControllers() { MappedGamepads.shared.start() }
    func listenMapped(_ f: @escaping (String, Set<PadProfiles.Input>?, [Int: Int]) -> Void) -> UUID { MappedGamepads.shared.listen(f) }
    func stopListeningMapped(_ id: UUID?) { MappedGamepads.shared.stopListening(id) }
    func listenMappedMotion(_ f: @escaping (String, [Float], [Float]) -> Void) -> UUID { MappedGamepads.shared.listenMotion(f) }
    func stopListeningMappedMotion(_ id: UUID?) { MappedGamepads.shared.stopListeningMotion(id) }
    func rumbleMapped(_ sources: Set<String>, strength: Double, seconds: Double) {
        MappedGamepads.shared.rumble(sources, strength: strength, seconds: seconds)
    }
    func setMotionHandler(_ c: GCController, _ handler: ((GCMotion) -> Void)?) { PadMotionHandlers.set(c, handler: handler) }
    func watchTouchpads(_ c: GCController, _ changed: @escaping () -> Void) { PadGC.watchTouchpads(c, changed) }
    func touches(_ c: GCController) -> [ReportPadState.Touch]? { PadGC.touches(c) }
    func gamepadState(_ g: GCExtendedGamepad) -> GamepadState { PadGC.state(g) }

    // Feedback
    func hasTriggerRumble(_ c: GCController?) -> Bool { PadFeedback.hasTriggerRumble(c) }
    func triggerRumble(_ c: GCController, left: Bool, strength: Double, seconds: Double) {
        PadFeedback.shared.triggerRumble(c, left: left, strength: strength, seconds: seconds)
    }
    func rumble(_ controllers: [GCController], strength: Double, seconds: Double) {
        PadFeedback.shared.rumble(controllers, strength: strength, seconds: seconds)
    }
    func light(_ hex: String?, _ controllers: [GCController]) { PadFeedback.shared.light(hex, controllers) }
    var takeoverHasDualSense: Bool { ControllerTakeover.shared.hasDualSense }
    func setTakeoverDualSenseTriggers(left: [UInt8]?, right: [UInt8]?) {
        ControllerTakeover.shared.setDualSenseTriggers(left: left, right: right)
    }
    var hostControlsDualSenseTriggers: Bool {
        get { DualSenseEffects.shared.hostControls }
        set { DualSenseEffects.shared.hostControls = newValue }
    }

    // Overlay
    func pictureExtras() -> [String] {
        var out: [String] = []
        let overlay = ControllerOverlay.shared.settings
        if overlay.mode == .onScreen, AppFeatures.current.contains(.profiles) {
            out.append("the controller overlay")
            if overlay.headMotion.shown { out.append("the head-motion picture") }
        }
        if AppFeatures.current.contains(.profiles), PadHUD.enabled || PadHUD.automaticCalibration,
           !PadNotificationPreferences.holdWhilePlaying() {
            out.append("layer, gyro and calibration notes")
        }
        return out
    }
}
