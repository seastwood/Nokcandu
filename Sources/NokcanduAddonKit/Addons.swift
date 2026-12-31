import AppKit
import Combine
import GameController
import Metal
import SwiftUI
import NokcanduCore

// The boundary between the app and its first-party addons (docs/plugin-architecture.md, section 6). Both sides link
// this module from the one shared library (libNokcanduCore.dylib), so the types and the statics below exist once.
// The app never names an addon's types, and an addon never names the app's: the app talks to an addon through
// `NokcanduAddon` (and `StreamsAddon`), and an addon reaches the remapper through `RemapperServices`.

public extension Notification.Name {
    /// Controller profiles were saved, added or removed.
    static let padProfilesChanged = Notification.Name("nokcandu.padProfilesChanged")
}

/// An addon's entry point: the bundle's principal class (`NSPrincipalClass`) conforms to it.
@MainActor public protocol NokcanduAddon: AnyObject {
    /// Made once, when the bundle is loaded (only after the addon is turned on).
    init()
    /// The addon was turned on, or the app started with it on.
    func start()
    /// The addon was turned off. Its code stays loaded until the app quits (Swift code can't be unloaded safely);
    /// it stops its timers, watchers and windows.
    func stop()
    /// The app is quitting (after any "end the stream first?" question was answered).
    func appWillTerminate()
}

/// What the app shows of Streams and asks of it.
@MainActor public protocol StreamsAddon: NokcanduAddon {
    /// The Streams sidebar, detail page, menu bar section and Stream menu.
    func sidebar() -> AnyView
    func detail() -> AnyView
    func menuBarSection() -> AnyView
    func commands() -> AnyView
    /// Brings the running stream's window to the front.
    func showStream()
    /// Ends the running stream, and with `quitApp` the app on the host too.
    func endStream(quitApp: Bool)
    /// Selects the running stream's host and profile in the Streams page.
    func selectRunningStream()
    /// Asked when the app is about to quit: false when no stream is running (quit now); true when one is being
    /// ended, and `done` runs once it has (or after a timeout).
    func endStreamBeforeQuit(then done: @escaping () -> Void) -> Bool
    /// The controller profile a stream profile uses: nil when there's no such stream profile, .some(nil) for the
    /// controller as it is.
    func controllerProfileID(streamProfile id: String) -> String??
    /// Changes the controller profile a stream profile uses; false when there's no such stream profile.
    @discardableResult func setControllerProfileID(_ profileID: String?, streamProfile id: String) -> Bool
    /// Adds a line to the stream log.
    func log(_ line: String)
    /// Pages for the UI check (`--ui-check`).
    func uiCheckPages() -> [(String, AnyView)]
}

/// The running stream, as the app shows it (the bar at the bottom of the window, the profile chosen for a stream).
public struct RunningStream: Equatable, Sendable {
    public let hostID: String
    public let profileID: String
    /// "Profile — Host".
    public let name: String
    public init(hostID: String, profileID: String, name: String) { self.hostID = hostID; self.profileID = profileID; self.name = name }
}

/// The loaded addons and what they publish. Set and updated on the main thread.
@MainActor public final class Addons: ObservableObject {
    public static let shared = Addons()
    /// Streams, once it's turned on and loaded (it stays loaded when turned off again, but is then nil here).
    @Published public internal(set) var streams: StreamsAddon?
    /// The running stream, or nil. Streams sets it.
    @Published public var runningStream: RunningStream?
    /// What the app provides to addons; set by the app before it loads any.
    public var remapper: RemapperServices!

    /// Called by the loader.
    public func setStreams(_ s: StreamsAddon?) { streams = s; if s == nil { runningStream = nil } }
    /// Adds a line to the stream log, if Streams is loaded.
    public func streamLog(_ line: String) { streams?.log(line) }
}

/// Where the remapper sends a profile's output while a stream window is in front (implemented by the stream window).
@MainActor public protocol StreamPadRoute: AnyObject {
    /// The Nokcandu profile the stream uses, or nil for the controller as it is.
    var profileID: String? { get }
    /// Refreshes the shared routing snapshot when Use Everywhere/profile definitions change.
    @discardableResult func refreshControllerProfile(profiles: [PadProfiles.Profile]) -> Bool
    /// The stream window is the key window of the active app.
    var isFront: Bool { get }
    /// With a profile and Multiple controllers on: only the first controller goes through the profile (player
    /// one); the others are sent to the host as themselves, players two and up.
    var otherControllersAsPlayers: Bool { get }
    /// Whether the profile reads this macOS controller; when false the stream reads it and sends it as itself.
    func profileReadsController(isPlayerOne: Bool) -> Bool
    /// Points the controllers the stream sends as themselves back at the stream (after the profile's were set up).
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
    /// The stream's window and its frames, while it's shown and drawn with Metal; nil otherwise. The controller
    /// overlay and on-screen notes draw into these frames instead of a window above a full-screen stream.
    var frames: (overlays: StreamFrameOverlays, window: NSWindow)? { get }
    /// Whether the profile's keys, mouse, scrolling and text go to this route. When false they're posted on the
    /// Mac as usual (to the app in front). A link connector without Tsuki's desktop-input half says false.
    var sendsKeysAndMouse: Bool { get }
}

public extension StreamPadRoute {
    var sendsKeysAndMouse: Bool { true }
}

/// Something drawn over each of a stream's frames (the controller overlay, notes), in the frame's own render pass.
public typealias StreamFrameOverlay = (_ encoder: MTLRenderCommandEncoder, _ target: MTLTexture) -> Void

/// A stream's frames, for drawing over them.
public protocol StreamFrameOverlays: AnyObject {
    var metalDevice: MTLDevice { get }
    /// Sets or (nil) removes one overlay: "controller" (the controller overlay), "notes", "stats" (the statistics).
    func setOverlay(_ o: StreamFrameOverlay?, key: String)
}

/// The controller state of one macOS controller, as the remapper reads it.
public typealias GamepadState = (buttons: [(PadProfiles.Input, Bool)], axes: [(Int32, Float)])

/// What the remapper provides to Streams: its profiles, the controllers it reads, their feedback and the overlay.
@MainActor public protocol RemapperServices: AnyObject {
    // Profiles
    /// Controller profiles are on (Settings › Profiles).
    var profilesEnabled: Bool { get }
    /// The profile used everywhere, if one is.
    var everywhereProfileID: String? { get }
    /// Fires before either of the two above changes.
    var profileSettingsWillChange: AnyPublisher<Void, Never> { get }
    /// The saved profiles with any unsaved edits applied.
    func editedProfiles(_ saved: [PadProfiles.Profile]) -> [PadProfiles.Profile]
    /// The stream window in front, which gets a profile's output.
    var streamRoute: StreamPadRoute? { get set }
    /// Works out again which profile applies where (after a stream window opens, closes or changes profile).
    func reevaluateProfiles()
    /// Releases the keys, buttons and controller state a profile holds in the stream.
    func releaseStreamProfileOutputs()
    /// Rumbles the controllers that feed the profile.
    func rumbleProfileController(strength: Double, seconds: Double)

    // Controllers
    /// Player one: a controller set to Player 1 in the Controllers panel, else the first one (macOS's, or one
    /// Nokcandu reads itself, by its source key).
    func playerOneController() -> (gc: GCController?, mapped: String?)
    func seat(forSource source: String) -> ControllerRoster.Seat
    /// Controllers Nokcandu reads itself (ones macOS doesn't know), by source key.
    var mappedSources: Set<String> { get }
    var mappedMotionSources: Set<String> { get }
    func startMappedControllers()
    func listenMapped(_ f: @escaping (String, Set<PadProfiles.Input>?, [Int: Int]) -> Void) -> UUID
    func stopListeningMapped(_ id: UUID?)
    func listenMappedMotion(_ f: @escaping (String, [Float], [Float]) -> Void) -> UUID
    func stopListeningMappedMotion(_ id: UUID?)
    func rumbleMapped(_ sources: Set<String>, strength: Double, seconds: Double)
    /// One motion handler per macOS controller, shared with the DSU server.
    func setMotionHandler(_ c: GCController, _ handler: ((GCMotion) -> Void)?)
    func watchTouchpads(_ c: GCController, _ changed: @escaping () -> Void)
    func touches(_ c: GCController) -> [ReportPadState.Touch]?
    func gamepadState(_ g: GCExtendedGamepad) -> GamepadState

    // Feedback
    func hasTriggerRumble(_ c: GCController?) -> Bool
    func triggerRumble(_ c: GCController, left: Bool, strength: Double, seconds: Double)
    func rumble(_ controllers: [GCController], strength: Double, seconds: Double)
    func light(_ hex: String?, _ controllers: [GCController])
    /// A DualSense Nokcandu reads itself (controller takeover).
    var takeoverHasDualSense: Bool { get }
    func setTakeoverDualSenseTriggers(left: [UInt8]?, right: [UInt8]?)
    /// The host sets the DualSense's triggers (the remapper's own trigger effects step aside).
    var hostControlsDualSenseTriggers: Bool { get set }

    // Overlay
    /// What the remapper draws over a stream's picture (for the stream page's note on what adds delay).
    func pictureExtras() -> [String]
}
