import SwiftUI
import AppKit
import NokcanduCore
import NokcanduAddonKit

/// Editing a controller profile: a picture of the controller (click a button, stick or the gyro), layers, what
/// the selected part does, and a live test that shows what the game would get.
struct ControllerProfileEditor: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    @State var profile: PadProfiles.Profile
    let all: [PadProfiles.Profile]
    let onChange: (PadProfiles.Profile) -> Void
    /// Shown inside the Profiles tab (no Done button; stacks when narrow).
    var embedded = false
    /// The profile page's own part of the header: a line saying where the profile is used, and its actions in
    /// three sizes (all of them, the main two with a menu, one menu), the largest that fits beside the title.
    struct PageHeader {
        var subtitle: String
        var subtitleHelp: String
        var full: AnyView
        var medium: AnyView
        var compact: AnyView
    }
    let page: PageHeader?

    @State var layerIndex = 0
    /// The layers shown as a map of how they connect, in place of the tabs (remembered for every profile).
    @AppStorage("controllerLayerMap") var showLayerMap = false
    @State var selection: Part = .input(.a)
    @State private var undoStack: [PadProfiles.Profile] = []
    @State private var redoStack: [PadProfiles.Profile] = []
    @State private var lastUndoPush = 0.0
    @State private var undoing = false
    @State var family: Controllers.Family?
    /// Not observed here: the live test updates many times a second, and redrawing the whole editor would close any open menu.
    @State var tester = PadTester()
    /// "Assign by pressing": a controller button, then the key it should be.
    @StateObject var assigner = AssignByPressing()
    @State private var newLayerName = ""
    @State private var addingLayer = false
    @State private var renamingLayer = false
    @State var layerImportError: String?
    /// Custom controller layouts (GitHub issue 23): which one this profile's picture uses.
    @ObservedObject var layoutStore = ControllerLayoutStore.shared
    /// A layout file dropped on the picture, waiting for the user's answer.
    @State var droppedLayout: PendingLayoutImport?
    @State var droppedLayoutError: String?
    /// Edit Layout (`ControllerLayoutEditor.swift`): the custom layout being corrected (nil: not editing), its undo
    /// steps, the change that goes on (typing, a drag), and waiting for a press on the controller.
    @State var layoutDraft: ControllerLayout?
    @State var layoutEditBase: ControllerLayout?
    @State var layoutUndo: [ControllerLayout] = []
    @State var layoutUndoKey: String?
    @State var layoutListening = false
    @State var layoutLastPressed: Set<PadProfiles.Input> = []
    @State var layoutEditError: String?
    /// The zone shown in a trackpad's Zones section.
    @State var padZoneShown = 0
    /// The direction shown in a stick's per-direction settings (0 up, 1 down, 2 left, 3 right).
    @State var stickDirectionShown = 0
    /// What the picture writes beside each button (`PadProfiles.LabelMode`), for every profile.
    @AppStorage("pictureLabelMode") var pictureLabels = PadProfiles.LabelMode.hints.rawValue
    /// Compact or schematic (`ControllerPictureStyle`), for every profile. Schematic until a choice is saved.
    @AppStorage("controllerPictureStyle") var pictureStyle = ControllerPictureStyle.schematic.rawValue
    @State var rumbleNote: String?
    /// The settings' column width as dragged (0: automatic, `inspectorWidth`), for every profile.
    @AppStorage("mappingInspectorWidth") var savedInspectorWidth = 0.0
    /// The settings hidden (clicking a control or mapping brings them back), for every profile.
    @AppStorage("mappingInspectorHidden") var settingsHidden = false
    /// Shown or hidden for this editor only, without changing the remembered choice: shown for the mapping check's
    /// pictures, and hidden when an editor opens too narrow for the settings to sit beside the picture.
    @State var settingsShownOverride: Bool?
    /// The settings float over the picture: there isn't room for both side by side (set from the editor's width).
    @State var settingsFloating = false
    @State private var laidOut = false
    /// The settings were hidden because the editor opened too narrow; they come back once there's room.
    @State private var hiddenForWidth = false
    @State private var dragStartWidth: CGFloat?
    /// The live test folded to its header line, and the profile-wide input and routing rows shown (both remembered).
    @AppStorage("mappingTestFolded") var testFolded = false
    @AppStorage("mappingProfileSettingsShown") var profileSettingsShown = false

    enum Part: Hashable {
        case input(PadProfiles.Input), stick(Int), gyro, triggers, deviceInput(String, String), deviceAxis(String, Int)
        case touchpad, tilt, macros, sequences, menus, feedback, headMotion, notifications
        /// A Steam Controller (2026) trackpad (left 0, right 1): its right stick is a real stick, so `stick(1)` is that.
        case steamPad(Int)
    }
    /// The device shown on the left instead of the controller (nil: the controller).
    @State private var shownDevice: String?
    /// What was selected before the bell opened the notification settings, to return to.
    @State private var beforeNotifications: Part = .input(.a)

    init(profile: PadProfiles.Profile, all: [PadProfiles.Profile], embedded: Bool = false,
         settingsPanelOpen: Bool = false, page: PageHeader? = nil, editingLayout: ControllerLayout? = nil, onChange: @escaping (PadProfiles.Profile) -> Void) {
        _profile = State(initialValue: profile)
        // The mapping check's picture of Edit Layout.
        _layoutDraft = State(initialValue: editingLayout)
        _settingsShownOverride = State(initialValue: settingsPanelOpen ? true : nil)
        self.page = page
        self.all = all; self.onChange = onChange; self.embedded = embedded
    }

    /// Everything resolved, for showing what comes from profiles underneath.
    var everything: [PadProfiles.Profile] { all.filter { $0.id != profile.id } + [profile] }
    var merged: (layers: [(name: String, bindings: [PadProfiles.Input: PadProfiles.Binding])], left: PadProfiles.Stick, right: PadProfiles.Stick, gyro: PadProfiles.Gyro, triggers: PadProfiles.Triggers) {
        PadProfiles.merged(profile, all: everything)
    }
    var layerName: String { layerIndex == 0 ? "Base" : profile.layers[layerIndex].name }
    /// What this button does here without a setting of its own: the same layer in profiles underneath, and in a
    /// layer the base layer (a layer only changes what you change in it).
    func inherited(_ i: PadProfiles.Input) -> PadProfiles.Binding? {
        let m = merged
        if let b = m.layers.first(where: { $0.name.caseInsensitiveCompare(layerName) == .orderedSame })?.bindings[i] { return b }
        guard layerIndex > 0 else { return nil }
        return profile.layers[0][i] ?? m.layers.first?.bindings[i]
    }

    /// What every input does in the layer being edited (its own setting, or what it inherits), from one merge.
    /// `fromBase`: the inputs a layer (not Base) takes from the base layer, having no setting of its own in this
    /// layer here or in the profiles underneath; the picture draws those in the base layer's colour.
    var resolvedBindings: (bindings: [PadProfiles.Input: PadProfiles.Binding], fromBase: Set<PadProfiles.Input>) {
        let m = merged
        let layer = m.layers.first { $0.name.caseInsensitiveCompare(layerName) == .orderedSame }?.bindings ?? [:]
        let base = m.layers.first?.bindings ?? [:]
        var out: [PadProfiles.Input: PadProfiles.Binding] = [:]
        var fromBase: Set<PadProfiles.Input> = []
        for i in PadProfiles.Input.allCases {
            if let b = profile.layers[layerIndex][i] ?? layer[i] { out[i] = b; continue }
            guard layerIndex > 0, let b = profile.layers[0][i] ?? base[i] else { continue }
            out[i] = b; fromBase.insert(i)
        }
        return (out, fromBase)
    }

    var inputSource: PadProfiles.ControllerSource { PadProfiles.top(profile, all: everything, \.controllerSource) ?? .automatic }

    var effectiveRouting: PadProfiles.RoutingMode { PadProfiles.top(profile, all: everything, \.routingMode) ?? .legacy }

    var selectedControlRoutes: [String] {
        switch selection {
        case .stick(let n): return [n == 0 ? "lstick" : "rstick"]
        case .gyro: return ["gyro"]
        case .touchpad: return ["touch"]
        case .tilt: return ["tilt"]
        case .triggers: return ["lt", "rt"]
        case .input(let input) where input.isTrigger || input == .ltmid || input == .rtmid: return [input == .lt || input == .ltfull || input == .ltmid ? "lt" : "rt"]
        default: return []
        }
    }

    static let routeTitles = ["lstick": "Left stick", "rstick": "Right stick", "gyro": "Gyro", "touch": "Touchpad", "tilt": "Tilt", "lt": "Left trigger", "rt": "Right trigger"]

    /// One row above the picture: its name (with the explanation behind an (i)), then its menu, which
    /// shortens its own text rather than pushing the row wider than the pane.
    func sourceRow<Control: View>(_ title: String, info: String? = nil, @ViewBuilder control: () -> Control) -> some View {
        HStack(spacing: 6) {
            Text(title).lineLimit(1).fixedSize()
            if let info { InfoButton(info) }
            Spacer(minLength: 4)
            control().labelsHidden().frame(maxWidth: 260, alignment: .trailing)
        }
        // In a wide picture pane the menu stays near its name instead of at the far edge.
        .frame(maxWidth: 560, alignment: .leading)
    }

    /// The picture, layers and tools in their own scrolling pane, with the live test pinned below it as a strip that
    /// folds away. No box of its own: it runs to the window's bottom edge like the settings beside it.
    func picturePane(width: CGFloat) -> some View {
        VStack(spacing: 0) {
            ScrollView {
                // Narrower than the pane by the scroll bar's room and left-aligned, with no fixed trailing padding:
                // an always-shown scroll bar (15 pt) takes its width out of the scroll view, and content as wide as
                // the pane then overflowed it, shifting the picture left and pushing half the scroll bar under the
                // settings beside it. Now it fits with either kind of scroll bar.
                left(max(240, width - Self.scrollInset)).frame(maxWidth: .infinity, alignment: .leading).padding(.top, embedded ? 14 : 4).padding(.bottom, 4)
                    // Clicking the empty space around the picture closes floating settings (controls are buttons and
                    // take their own clicks).
                    .background { Color.clear.contentShape(Rectangle()).onTapGesture { closeSettingsPanel() } }
            }
            .scrollIndicators(.automatic)
            // The scroll bar starts below the header's shadow and ends at the test strip's edge, whole.
            .contentMargins(.top, 6, for: .scrollIndicators)
            Divider()
            testStrip.padding(.trailing, Self.scrollInset)
        }
        .frame(width: width)
        .clipped()
    }

    /// The live test, below the picture whatever is scrolled. Folded, its header still says which controller is
    /// tested and what the game is getting.
    var testStrip: some View {
        VStack(alignment: .leading, spacing: 6) {
            Button { withAnimation(.snappy(duration: 0.2)) { testFolded.toggle() } } label: {
                HStack(spacing: 6) {
                    Image(systemName: "chevron.right").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                        .rotationEffect(.degrees(testFolded ? 0 : 90))
                    Text("Test").font(.headline)
                    if testFolded { PadTestSummary(tester: tester) }
                    Spacer(minLength: 0)
                }
                .contentShape(Rectangle())
            }
            .buttonStyle(.plain)
            .help(testFolded ? "Show the live test" : "Fold the live test away")
            .accessibilityLabel(testFolded ? "Show test" : "Hide test")
            if !testFolded { PadTestView(tester: tester, family: family) }
        }
        .padding(.vertical, 8)
    }

    /// The settings' column: room for their sliders and graphs (380), growing with the window up to 480; the
    /// picture gets the rest. It used to be the other way round, a picture capped at 560/860 and settings that
    /// stretched across the rest of a wide window with nothing to fill it.
    static func inspectorWidth(_ total: CGFloat) -> CGFloat { min(480, max(380, (total * 0.34).rounded())) }
    /// The settings' width, docked or floating (the same panel either way): as dragged (`mappingInspectorWidth`,
    /// 0 until dragged: `inspectorWidth`), 340–720, always leaving 48 pt of the picture beside it to click.
    static func settingsWidth(_ total: CGFloat, saved: Double) -> CGFloat {
        let most = max(240, total - 48)
        guard saved > 0 else { return min(inspectorWidth(total), most) }
        return min(max(340, min(720, CGFloat(saved).rounded())), most)
    }
    /// The narrowest picture pane the settings dock beside. With less room they float over the picture instead
    /// (same width, same place, with a shadow), and the picture keeps this width underneath rather than shrinking:
    /// the change is continuous, nothing jumps. The schematic keeps a wider pane than the compact picture, so its
    /// controller stays large enough for its lines to route (the floating panel may cover its right-hand labels).
    static let compactPictureMinimum: CGFloat = 540, schematicPictureMinimum: CGFloat = 700
    static func pictureMinimum(schematic: Bool) -> CGFloat { schematic ? schematicPictureMinimum : compactPictureMinimum }
    /// The narrowest the schematic is drawn (the first of `MappingCheck.schematicWidths`). Narrower, only possible in
    /// an editor too narrow for even `schematicPictureMinimum`, the compact picture is shown instead; the saved
    /// view choice is unchanged.
    static let narrowestSchematic: CGFloat = 564
    /// Whether the schematic is the chosen picture (Edit Layout always shows the compact one).
    var schematicChosen: Bool { pictureStyle == ControllerPictureStyle.schematic.rawValue && !editingLayout }
    /// The picture pane's trailing inset, clear of its scroll bar.
    static let scrollInset: CGFloat = 18
    /// Widest the compact picture is drawn (its controls grow with it up to `ControllerPicture.maxScale`); beyond
    /// it, it stays centred. The schematic's columns use more width; its controller stops at
    /// `MappingSchematicView.widestPicture`.
    static let widestCompact: CGFloat = 600, widestSchematic: CGFloat = 1100
    /// Where the picture pane and the settings go in an editor `total` wide: the pane's width, the settings' width
    /// (0 when hidden) and whether they float over the picture.
    static func panes(total: CGFloat, settings shown: Bool, saved: Double, minimum: CGFloat = compactPictureMinimum) -> (picture: CGFloat, settings: CGFloat, floating: Bool) {
        guard shown else { return (total, 0, false) }
        let w = settingsWidth(total, saved: saved)
        let room = total - w - 1
        if room >= minimum { return (room, w, false) }
        return (min(total, minimum), w, true)
    }

    /// The picture's selection, opening the settings when a control or mapping is clicked (and they were hidden).
    var revealingSelection: Binding<Part> {
        Binding(get: { selection }, set: { part in selection = part; revealSettings() })
    }
    var settingsShown: Bool { settingsShownOverride ?? !settingsHidden }
    func setSettingsShown(_ shown: Bool) {
        hiddenForWidth = false
        withAnimation(.snappy(duration: 0.28)) { settingsShownOverride = nil; settingsHidden = !shown }
    }
    func revealSettings() { if !settingsShown { setSettingsShown(true) } }
    func toggleSettings() { setSettingsShown(!settingsShown) }
    /// A click beside the controller: closes the settings when they float over it.
    func closeSettingsPanel() {
        guard settingsFloating, settingsShown else { return }
        setSettingsShown(false)
    }

    /// What the profile-wide input, emulation and routing are, for the folded section's title.
    var profileSettingsSummary: String {
        [inputSource == .steamUSB ? "Steam Controller read directly" : "Automatic input",
         PadProfiles.top(profile, all: everything, \.presentAs)?.title ?? "No emulated controller",
         effectiveRouting.title].joined(separator: " · ")
    }

    func left(_ width: CGFloat) -> some View {
        VStack(alignment: .leading, spacing: 10) {
            DisclosureGroup(isExpanded: $profileSettingsShown) {
                VStack(alignment: .leading, spacing: 10) {
                    sourceRow("Controller input", info: inputSource == .steamUSB
                              ? "Nokcandu reads the Steam Controller itself — the original (2015) by cable, wireless receiver or Bluetooth, and the 2026 one by cable, Puck or Bluetooth — so its trackpads (as a mouse, trackball, dial or stick), back buttons, pad clicks, trackpad haptics and, on the 2026 one, Grip Sense and stick touch can be mapped. Games still get the controller as their Emulated controller (below) sets.\n\nWhile it's read, the controller's built-in desktop mouse and keyboard are switched off and motion is turned on, so only this profile acts. Its own mode comes back when Nokcandu lets go. No pairing or firmware change is made. Plug in the cable before choosing this to prefer USB."
                              : "The controllers macOS recognizes. For a Steam Controller (2015 or 2026), choose “Steam Controller, read directly” to map its trackpads and use their haptics.") {
                        Picker("Controller input", selection: Binding(get: { inputSource }, set: { profile.controllerSource = $0 })) {
                            Text("Automatic (controllers macOS recognizes)").tag(PadProfiles.ControllerSource.automatic)
                            Text("Steam Controller, read directly (trackpads, haptics)").tag(PadProfiles.ControllerSource.steamUSB)
                        }
                    }
                    sourceRow("Emulated controller", info: "The controller games see instead of the one you hold, with this profile's mappings. Games get that controller's name, maker and reports, so they treat it as that controller and show its button prompts. Works with any controller macOS and SDL recognize as a gamepad (8BitDo, Xbox, PlayStation, Switch, Steam Controller and others); wheels and flight sticks keep their own identity.\n\nXbox controller: an XInput controller, for most games.\nDualShock 4 and Switch Pro Controller: imitated in full (reports, start-up handshake, calibration, motion, the DualShock 4's touchpad, rumble), for games and emulators that support them. Like the real ones they aren't XInput controllers.\n\nWhere it applies: streams with Emulated controller type set to Automatic, games in a connected game launcher (Nokcandu-Launcher) that support it, and Mac apps and games as a virtual controller once macOS allows it (Apple's virtual-device entitlement). On the Mac the real controller stays visible too, so a game that reads every controller may see both.") {
                        Picker("Emulated controller", selection: Binding(get: { PadProfiles.top(profile, all: everything, \.presentAs) }, set: { profile.presentAs = $0 })) {
                            Text("None").tag(PresentedController?.none)
                            ForEach(PresentedController.allCases, id: \.self) { c in Text(c.title).tag(Optional(c)) }
                        }
                    }
                    if PadProfiles.top(profile, all: everything, \.presentAs) != nil, let why = MacVirtualControllers.unavailableReason {
                        Text("Streams see it now. Mac apps: \(why)").font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    }
                    sourceRow("Routing", info: "What the game or app receives. Standard: your mappings, and anything you left alone works as usual. “Only what this profile maps” hides the controller’s own input from the game; “Mappings and the controller itself” sends both, which can make a button act twice. “The controller itself” switches mappings off. The Buttons choices do the same for buttons only, and “Choose for each control” lets you decide control by control: select a button, stick, trigger or the gyro to set it.\n\nMac apps and CrossOver games: with “Only what this profile maps”, Nokcandu hides a DualShock 4, DualSense, Xbox or Switch Pro controller from the game (Controller Settings → Controller ownership), so only your mappings reach it; otherwise the game also reads the controller itself. A layer can route differently: select the layer to set its own.") {
                        Picker("Routing", selection: Binding(get: { effectiveRouting }, set: { profile.routingMode = $0 })) {
                            ForEach(PadProfiles.RoutingMode.shown, id: \.self) { Text($0.title).tag($0) }
                        }
                    }
                    DisclosureGroup("Local co-op: other players") {
                        VStack(alignment: .leading, spacing: 6) {
                            ForEach(2...4, id: \.self) { n in
                                sourceRow("Player \(n)") {
                                    Picker("Player \(n)", selection: Binding(get: { PadProfiles.player(n, of: profile, all: everything) }, set: { choice in
                                        var list = PadProfiles.top(profile, all: everything, \.players) ?? []
                                        while list.count < n - 1 { list.append(list.last ?? .asIs) }
                                        list[n - 2] = choice
                                        while let last = list.last, last == .asIs, list.count > 0 { list.removeLast() }
                                        profile.players = list.isEmpty ? nil : list
                                    })) {
                                        Text("Their controller as it is").tag(PadProfiles.PlayerChoice.asIs)
                                        Text("This profile too").tag(PadProfiles.PlayerChoice.same)
                                        ForEach(everything.filter { $0.id != profile.id }, id: \.id) { q in Text(q.name).tag(PadProfiles.PlayerChoice.profile(q.id)) }
                                    }
                                }
                            }
                            Text("Each controller is its own player, in the order they connect: the first uses this profile. “As it is” leaves a player's controller alone, as its own type. Players after 4 follow player 4. Applies to a connected game launcher's games; streams send other players as they are, and Mac apps get separate players with the Mac virtual controller.")
                                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        }.padding(.top, 4)
                    }
                }.padding(.top, 6)
            } label: {
                // The profile-wide rows, folded by default so the picture starts near the top; the title says
                // what they're set to.
                HStack(spacing: 8) {
                    Text("Input & Routing").font(.headline)
                    if !profileSettingsShown {
                        Text(profileSettingsSummary).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                    }
                }
                .help(profileSettingsSummary)
            }
            layerBar
            // Hidden while editing a layout, which is about the controller's picture only.
            if !editingLayout, !devicesBinding.wrappedValue.isEmpty || headSourceBinding.wrappedValue {
                DeviceStrip(mainTitle: inputSource == .steamUSB ? "Steam Controller" : "Controller", devices: devicesBinding, hasHead: headSourceBinding, shown: $shownDevice, selection: $selection, part: .chips)
            }
            if selection == .headMotion {
                VStack(spacing: 12) {
                    Image(systemName: "airpodspro").font(.system(size: 68))
                    Text("AirPods / Headphones").font(.headline)
                    Text("Head motion → " + headSettingsBinding.wrappedValue.output.title).foregroundStyle(.secondary)
                    Text("A separate input source in this profile. Compatible headphones are selected by macOS.")
                        .font(.caption).foregroundStyle(.secondary).multilineTextAlignment(.center)
                }.frame(width: width, height: 230)
            } else if let id = shownDevice, let i = devicesBinding.wrappedValue.firstIndex(where: { $0.id == id }) {
                DevicePanel(device: devicesBinding[i], tester: tester, family: family, selection: revealingSelection,
                            mapped: { k in let key = "dev.\(id).\(k)"; return profile.layers[layerIndex][key: key] != nil || inheritedDevice(key) != nil },
                            label: { k in let key = "dev.\(id).\(k)"; return shortLabel(profile.layers[layerIndex][key: key] ?? inheritedDevice(key)) },
                            remove: { removeDevice(id) })
                    .frame(width: width)
            } else {
                // Worked out once per change to the profile: the picture redraws many times a second while a
                // controller is in use, and resolving the profile for every button each time kept a core busy.
                let (resolved, fromBase) = resolvedBindings
                let colors = profile.layers.indices.map { layerColor($0) }
                let stickFromBase = (0..<2).map { stickInheritedFromBase($0) }
                let layoutID = layoutStore.layoutID(for: profile)
                if editingLayout {
                    layoutEditBar
                } else {
                    HStack(alignment: .top) {
                        AssignBar(assign: assigner, title: { t in
                            switch t {
                            case .input(let i): return i.title(family)
                            case .stick(let s, let d): return (s == 0 ? "Left stick " : "Right stick ") + ["up", "down", "left", "right"][d]
                            }
                        }, tint: colors[layerIndex])
                        if let layoutID {
                            Spacer(minLength: 8)
                            Button { beginLayoutEdit(layoutID) } label: { Label("Edit Layout", systemImage: "pencil.and.outline") }
                                .controlSize(.small)
                                .help("Correct this custom layout: which button each region is (swap two placed the wrong way round), their names, places and sizes")
                        }
                    }
                }
                // Edit Layout shows the regions as they are, in the compact view (each named by its control).
                let schematic = schematicChosen && width >= Self.narrowestSchematic
                let custom = layoutDraft.map { layoutStore.loadedDraft($0) } ?? layoutStore.loaded(layoutID)
                let layoutFamily = custom.map { $0.layout.buttonStyle?.family }
                let picture = editingLayout
                    ? ControllerPicture(family: layoutFamily ?? family, selection: revealingSelection, tester: tester,
                                        mapped: { _ in true }, label: { i in i.title(layoutFamily ?? family) },
                                        stickLabel: { s in s == 0 ? "Left stick" : "Right stick" }, tint: colors[layerIndex],
                                        captions: true, custom: custom, layoutMove: { t, r, began in moveLayoutControl(t, to: r, began: began) })
                    : ControllerPicture(family: layoutFamily ?? family, selection: revealingSelection, tester: tester,
                                  mapped: { i in resolved[i] != nil },
                                  label: { i in pictureLabel(resolved[i]) }, stickLabel: { s in stickLabel(s) },
                                  stickDeadzone: { s in (layerStick(s) ?? baseStick(s)).deadzone },
                                  steamPad: { side in inputSource == .steamUSB ? PadProfiles.steamTrackpad(side, profile: profile, all: everything, layer: layerIndex > 0 ? layerName : nil) : nil },
                                  tint: colors[layerIndex],
                                  targetTint: { i in switchTarget(resolved[i]).map { colors[$0] } },
                                  inheritedTint: { i in fromBase.contains(i) ? colors[0] : nil },
                                  stickInheritedTint: { s in stickFromBase[s] ? colors[0] : nil },
                                  changed: { i in changedInLayer(i) },
                                  stickChanged: { s in stickChangedInLayer(s) }, captions: !schematic, custom: custom)
                Group {
                    if schematic {
                        let w = min(width, Self.widestSchematic)
                        MappingSchematicView(picture: picture, selection: revealingSelection, width: w)
                    } else {
                        let w = min(width, Self.widestCompact)
                        picture.frame(width: w, height: custom.map { $0.height(for: w) } ?? (family == .steam2026 ? Steam2026PictureGeometry.height(for: w) : w * 400 / 560))
                    }
                }
                    .frame(maxWidth: .infinity)
                    // The drawn body and the space beside it: a click there closes the slide-over settings.
                    .contentShape(Rectangle())
                    .onTapGesture { closeSettingsPanel() }
                    // A layout file dropped here: offered for import (and for this profile). Anything else is
                    // handled as a drop anywhere in the window.
                    .dropDestination(for: URL.self) { urls, _ in
                        guard let url = urls.first, ["nokcandu-layout", "json"].contains(url.pathExtension.lowercased()) else {
                            model.handleDrop(urls); return !urls.isEmpty
                        }
                        switch ControllerLayoutStore.read(url) {
                        case .success(let parsed): droppedLayout = PendingLayoutImport(parsed: parsed, existing: layoutStore.layouts.first { $0.id == parsed.layout.id })
                        case .failure(let p): droppedLayoutError = p.message
                        }
                        return true
                    }
                    .onReceive(tester.$pressed) { now in
                        if editingLayout { layoutPressed(now) } else { layoutLastPressed = now }
                        assigner.pressedChanged(now, select: { selection = .input($0) }, assign: assignPressed)
                    }
                    // Another layout chosen while editing one: the edit ends (unsaved).
                    .onChange(of: layoutID) { _, id in if let d = layoutDraft, d.id != id { endLayoutEdit() } }
                    .onReceive(layoutStore.$layouts) { layoutsChanged($0) }
                    .onReceive(tester.$sticks) { now in
                        // On the Steam Controller the right "stick" is its trackpad: only the joystick picks directions.
                        assigner.sticksChanged(now, sticksShown: inputSource == .steamUSB && family != .steam2026 ? [0] : [0, 1],
                                               select: { selection = .stick($0) }, assign: assignPressed)
                    }
                if layerIndex > 0 {
                    let own = PadProfiles.Input.allCases.filter { resolved[$0] != nil && !fromBase.contains($0) }.count + (0..<2).filter { stickChangedInLayer($0) }.count
                    layerColourKey(own: own, inherited: fromBase.count + stickFromBase.filter { $0 }.count)
                        .frame(maxWidth: .infinity)
                }
                ExtraButtons(tester: tester, family: family, selection: revealingSelection,
                             mapped: { i in resolved[i] != nil })
            }
            stuckLayerWarning
        }
        .frame(width: width, alignment: .leading)
        // Folded sections such as Input & Routing open from anywhere on their title row, not just the arrow.
        .disclosureGroupStyle(WholeRowDisclosureStyle())
    }

    // MARK: Devices

    var headSourceBinding: Binding<Bool> {
        Binding(get: { PadProfiles.headMotion(profile, all: everything)?.included == true }, set: { added in
            profile.headMotion = PadHeadMotionSettings(included: added, enabled: added)
            shownDevice = nil; selection = added ? .headMotion : .input(.a)
        })
    }
    var headSettingsBinding: Binding<PadHeadMotionSettings> {
        Binding(get: { PadProfiles.headMotion(profile, all: everything) ?? PadHeadMotionSettings() },
                set: { profile.headMotion = $0 })
    }

    /// The profile's devices (until it sets its own, the ones of the profile it builds on).
    var devicesBinding: Binding<[PadProfiles.Device]> {
        Binding(get: { profile.devices ?? PadProfiles.devices(profile, all: everything) },
                set: { profile.devices = $0.isEmpty && profile.buildsOn.isEmpty ? nil : $0 })
    }
    func inheritedDevice(_ k: String) -> PadProfiles.Binding? {
        let m = PadProfiles.deviceBindings(profile, all: everything)
        if let b = m[layerIndex == 0 ? "base" : layerName.lowercased()]?[k] { return b }
        guard layerIndex > 0 else { return nil }
        return profile.layers[0][key: k] ?? m["base"]?[k]
    }
    func removeDevice(_ id: String) {
        devicesBinding.wrappedValue.removeAll { $0.id == id }
        for l in profile.layers.indices { profile.layers[l].bindings = profile.layers[l].bindings.filter { !$0.key.hasPrefix("dev.\(id).") } }
        shownDevice = nil; selection = .input(.a)
    }
    func deviceBinding(_ k: String) -> Binding<PadProfiles.Binding?> {
        Binding(get: { profile.layers[layerIndex][key: k] }, set: { profile.layers[layerIndex][key: k] = $0 })
    }

    @ViewBuilder func deviceInputInspector(_ id: String, _ k: String) -> some View {
        if let d = devicesBinding.wrappedValue.first(where: { $0.id == id }) {
            let key = d.key(k)
            Section {
                BindingEditor(binding: deviceBinding(key), input: nil, family: family, layers: profile.layers.dropFirst().map(\.name),
                              inLayer: layerIndex > 0, inherited: profile.layers[layerIndex][key: key] == nil ? inheritedDevice(key).map(describe) : nil,
                              sameTitle: d.isGamepad && d.joined == true ? "As the controller's" : "As it is")
            } header: {
                InspectorTitle(title: d.inputTitle(k, family: family), subtitle: d.name + (layerIndex > 0 ? " · \(layerName) layer" : ""), symbol: "button.programmable")
            } footer: {
                Text(d.isGamepad && d.joined == true
                     ? "Left as it is, it does what the same button on the main controller does."
                     : "Left as it is, games get it from the device itself, as usual. Set it to something here and they get that instead.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder func deviceAxisInspector(_ id: String, _ n: Int) -> some View {
        if let i = devicesBinding.wrappedValue.firstIndex(where: { $0.id == id }) {
            let d = devicesBinding.wrappedValue[i]
            let a = Binding<PadProfiles.DeviceAxis>(get: { devicesBinding.wrappedValue[i].axis(n) },
                                                   set: { v in var list = devicesBinding.wrappedValue; list[i].setAxis(n, v); devicesBinding.wrappedValue = list })
            Section {
                Picker("Moves", selection: a.mode) { ForEach(PadProfiles.AxisMode.allCases, id: \.self) { Text($0.title).tag($0) } }
                switch a.wrappedValue.mode {
                case .stick:
                    Picker("Which", selection: Binding(get: { a.wrappedValue.target ?? .lx }, set: { var v = a.wrappedValue; v.target = $0; a.wrappedValue = v })) {
                        ForEach(PadProfiles.AxisTarget.allCases, id: \.self) { Text($0.title(family)).tag($0) }
                    }
                case .mouse:
                    Picker("Direction", selection: Binding(get: { a.wrappedValue.vertical == true }, set: { var v = a.wrappedValue; v.vertical = $0 ? true : nil; a.wrappedValue = v })) {
                        Text("Left and right").tag(false); Text("Up and down").tag(true)
                    }
                    slider("Speed", Binding(get: { a.wrappedValue.speed ?? 1500 }, set: { var v = a.wrappedValue; v.speed = $0; a.wrappedValue = v }), 100...6000, "%.0f /s")
                    slider("Curve", Binding(get: { a.wrappedValue.curve ?? 1.5 }, set: { var v = a.wrappedValue; v.curve = $0; a.wrappedValue = v }), 0.5...4, "%.2f",
                           info: "1 is straight; higher starts slower for fine control and still reaches full speed.")
                case .off: EmptyView()
                }
            } header: {
                InspectorTitle(title: d.axisTitle(n, family: family), subtitle: d.name, symbol: "slider.horizontal.3")
            } footer: {
                if a.wrappedValue.mode == .stick {
                    Text("Several axes can move the same stick or trigger: they add up — two pedals as one rudder (one of them inverted), for example.")
                        .font(.caption).foregroundStyle(.secondary)
                } else if a.wrappedValue.mode == .off && !(d.isGamepad && d.joined == true) {
                    Text("Games still get this axis from the device itself unless it's set to something.").font(.caption).foregroundStyle(.secondary)
                }
            }
            Section("Response") {
                Toggle("Rests at one end (a pedal or throttle)", isOn: Binding(get: { a.wrappedValue.restsAtEnd == true }, set: { var v = a.wrappedValue; v.restsAtEnd = $0 ? true : nil; a.wrappedValue = v }))
                Toggle("Invert", isOn: Binding(get: { a.wrappedValue.invert == true }, set: { var v = a.wrappedValue; v.invert = $0 ? true : nil; a.wrappedValue = v }))
                slider("Dead zone", Binding(get: { a.wrappedValue.deadzone ?? 0.05 }, set: { var v = a.wrappedValue; v.deadzone = $0; a.wrappedValue = v }), 0...0.5, "%.2f",
                       info: "How far it moves before it counts. Raise it if it drifts.")
                slider("Pressed at", Binding(get: { a.wrappedValue.pressAt ?? 0.5 }, set: { var v = a.wrappedValue; v.pressAt = $0; a.wrappedValue = v }), 0.1...0.95, "%.0f%%", scale: 100,
                       info: "How far it's pushed to count as the button press below.")
            }
            ForEach(a.wrappedValue.restsAtEnd == true || (d.isGamepad && n >= 4) ? ["a\(n)p"] : ["a\(n)p", "a\(n)n"], id: \.self) { k in
                Section(d.inputTitle(k, family: family)) {
                    BindingEditor(binding: deviceBinding(d.key(k)), input: nil, family: family, layers: profile.layers.dropFirst().map(\.name),
                                  inLayer: layerIndex > 0, inherited: profile.layers[layerIndex][key: d.key(k)] == nil ? inheritedDevice(d.key(k)).map(describe) : nil,
                                  sameTitle: "Nothing")
                }
            }
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: embedded ? 0 : 12) {
            if embedded {
                // The top band: the panes below start at its edge, so the settings hang from it.
                header.padding(.horizontal, 16).padding(.top, 10).padding(.bottom, 12).headerBand(edge: true)
            } else {
                header
            }
            // One settings panel at the right edge. With room for the picture beside it, it's docked (a divider
            // between them); with less, it floats over the picture with a shadow, in the same place at the same
            // width, while the picture keeps its minimum width underneath. Resizing the window moves between the
            // two continuously; hiding or showing the panel slides it and lets the picture grow into the space.
            GeometryReader { geo in
                let total = geo.size.width
                let minimum = Self.pictureMinimum(schematic: schematicChosen)
                let layout = Self.panes(total: total, settings: settingsShown, saved: savedInspectorWidth, minimum: minimum)
                ZStack(alignment: .topLeading) {
                    picturePane(width: layout.picture)
                    if settingsShown {
                        settingsPanel(total: total, width: layout.settings, floating: layout.floating)
                            .frame(maxWidth: .infinity, maxHeight: .infinity, alignment: .trailing)
                            .transition(.move(edge: .trailing))
                    }
                }
                .frame(width: total, height: geo.size.height, alignment: .topLeading)
                .onChange(of: Self.settingsWidth(total, saved: savedInspectorWidth) + minimum + 1 > total, initial: true) { _, floating in
                    settingsFloating = floating
                }
                // Too narrow for the settings beside even the compact picture (whatever the view, so changing the
                // view never hides or shows them).
                .onChange(of: Self.settingsWidth(total, saved: savedInspectorWidth) + Self.compactPictureMinimum + 1 > total, initial: true) { _, tooNarrow in
                    // Opened in a window too narrow for both: start with the picture alone (the remembered choice
                    // is kept); a click on a control slides the settings out.
                    if !laidOut {
                        laidOut = true
                        if tooNarrow && settingsShownOverride == nil { settingsShownOverride = false; hiddenForWidth = true }
                    } else if !tooNarrow && hiddenForWidth {
                        hiddenForWidth = false
                        if settingsShownOverride == false { settingsShownOverride = nil }
                    }
                }
            }
            .padding(.leading, embedded ? 16 : 0)
            if !embedded {
                HStack {
                    Text("Changes are saved as you make them and apply on the next press, even while playing.")
                        .font(.caption).foregroundStyle(.secondary)
                    Spacer()
                    Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
                }
            }
        }
        // Embedded, the panes run to the window's right and bottom edges, their scroll bars at the edge (the grouped
        // settings form insets its own content).
        .padding(embedded ? [] : .all, 20)
        .frame(minWidth: embedded ? 420 : 1020, minHeight: embedded ? 500 : 720)
        // Never wider than offered: something that can't shrink is cut off at the right instead of pushing the
        // whole editor out of both sides.
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear {
            family = PadProfiles.controllerLabelFamily(profile, all: everything, connected: PadGC.connectedFamily())
            tester.selectSource(inputSource)
            configureTesterPads(profile)
            tester.start(profile: PadProfiles.compile(profile, all: everything), devices: PadProfiles.devices(profile, all: everything))
        }
        .onChange(of: layerIndex) { _, _ in configureTesterPads(profile) }
        // Set here as well as by the test view, which isn't there while the test is folded.
        .onChange(of: family, initial: true) { _, f in tester.steamLabels = f; tester.family = f }

        .onDisappear {
            PadProfileEdits.shared.flush(PadProfileEdits.scope(profileID: profile.id))
            tester.stop()
        }
        .environment(\.padExtras, PadExtras(macros: PadProfiles.collected(profile, all: everything, \.macros).map { ($0.id, $0.name) },
                                              menus: PadProfiles.collected(profile, all: everything, \.menus).map { ($0.id, $0.name) },
                                              routines: Routines.shared.list.map { ($0.id, $0.name) }))
        .environment(\.hintIcons, HintIconLibrary(icons: profile.hintIcons ?? [:], add: { icon in
            HintIconStore.shared.register(icons: [[icon.id: icon]])
            profile.hintIcons = (profile.hintIcons ?? [:]).merging([icon.id: icon]) { a, _ in a }
        }))
        .onChange(of: profile) { old, p in
            // Images no hint uses any more go (they'd only make the profile bigger).
            if p.hintIcons != nil, p.usedHintIcons() != p.hintIcons { profile.hintIcons = p.usedHintIcons(); return }
            HintIconStore.shared.register([p])
            // Undo: one step per burst of changes (dragging a slider is one change).
            if !undoing {
                let t = ProcessInfo.processInfo.systemUptime
                if t - lastUndoPush > 0.8 { undoStack.append(old); if undoStack.count > 100 { undoStack.removeFirst() }; redoStack = [] }
                lastUndoPush = t
            }
            undoing = false
            PadProfileEdits.shared.submit(p, persist: onChange)
            tester.selectSource(inputSource)
            configureTesterPads(p)
            family = PadProfiles.controllerLabelFamily(p, all: everything, connected: PadGC.connectedFamily())
            tester.reload(PadProfiles.compile(p, all: everything), devices: PadProfiles.devices(p, all: all.filter { $0.id != p.id } + [p]))
        }
        .sheet(isPresented: Binding(get: { addingLayer || renamingLayer }, set: { if !$0 { addingLayer = false; renamingLayer = false } })) {
            VStack(alignment: .leading, spacing: 16) {
                Text(renamingLayer ? "Rename Layer" : "New Layer").font(.headline)
                Text(renamingLayer ? "Buttons that switch to it follow the new name." : "Give a button this layer while held, or switch it on/off, in the base layer to reach it.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                LayerNameField(text: $newLayerName) { finishLayer() }
                    .frame(height: 24)
                HStack {
                    Spacer()
                    Button("Cancel", role: .cancel) { addingLayer = false; renamingLayer = false }
                        .keyboardShortcut(.cancelAction)
                    Button(renamingLayer ? "Rename" : "Add") { finishLayer() }
                        .keyboardShortcut(.defaultAction)
                        .disabled(newLayerName.trimmingCharacters(in: .whitespacesAndNewlines).isEmpty)
                }
            }
            .padding(24).frame(width: 400)
        }
    }

    /// The test follows the layer being edited, so a layer's own pad settings can be tried as they are set.
    func configureTesterPads(_ p: PadProfiles.Profile) {
        let all = everything.filter { $0.id != p.id } + [p]
        let layer = layerIndex > 0 && p.layers.indices.contains(layerIndex) ? p.layers[layerIndex].name : nil
        tester.configureSteamPads(left: PadProfiles.steamTrackpad(0, profile: p, all: all, layer: layer), right: PadProfiles.steamTrackpad(1, profile: p, all: all, layer: layer))
    }

    // MARK: Header and layers

    /// Two lines however wide the window: the title (with where the profile is used under it) and the page's
    /// actions, then the editor's controls. Narrower, the actions and the less-used view settings fold into menus
    /// instead of wrapping onto more lines; nothing is removed.
    var header: some View {
        VStack(alignment: .leading, spacing: 10) {
            if let page {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { titleBlock(page); Spacer(minLength: 12); page.full }
                    HStack(spacing: 12) { titleBlock(page); Spacer(minLength: 12); page.medium }
                    HStack(spacing: 12) { titleBlock(page); Spacer(minLength: 12); page.compact }
                    VStack(alignment: .leading, spacing: 8) { titleBlock(page); page.compact }
                }
            } else {
                headerTitle
            }
            ViewThatFits(in: .horizontal) {
                HStack(spacing: 12) { undoRedo; labelsPicker; viewPicker; showPicker; buildsOnMenu; Spacer(minLength: 0); settingsToggle }
                HStack(spacing: 10) { undoRedo; viewPicker; viewOptionsMenu; buildsOnMenu; Spacer(minLength: 0); settingsToggle }
                HStack(spacing: 10) { undoRedo; viewPicker; viewOptionsMenu(withBuildsOn: true); Spacer(minLength: 0); settingsToggle }
            }
        }
    }

    func titleBlock(_ page: PageHeader) -> some View {
        VStack(alignment: .leading, spacing: 2) {
            headerTitle
            // Its ideal width is small so the actions beside it decide the fit; it takes what's left and truncates.
            Text(page.subtitle).font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
                .frame(minWidth: 80, idealWidth: 140, maxWidth: .infinity, alignment: .leading)
                .help(page.subtitleHelp)
        }
    }

    @ViewBuilder var headerTitle: some View {
        TextField("Name", text: $profile.name).textFieldStyle(.plain).font(.title2.bold()).frame(minWidth: 160, maxWidth: 320)
    }

    var undoRedo: some View {
        ControlGroup {
            // While editing a layout, Undo steps back through the layout's changes (the profile doesn't change).
            Button { if editingLayout { undoLayoutEdit(); return }; guard let last = undoStack.popLast() else { return }; redoStack.append(profile); undoing = true; profile = last } label: { Image(systemName: "arrow.uturn.backward") }
                .disabled(editingLayout ? layoutUndo.isEmpty : undoStack.isEmpty).keyboardShortcut("z", modifiers: .command).help("Undo")
            Button { guard let next = redoStack.popLast() else { return }; undoStack.append(profile); undoing = true; profile = next } label: { Image(systemName: "arrow.uturn.forward") }
                .disabled(redoStack.isEmpty || editingLayout).keyboardShortcut("z", modifiers: [.command, .shift]).help("Redo")
        }
        .fixedSize()
    }
    /// The Labels menu's choice: a built-in diagram (and its button names), or a custom layout.
    enum PictureChoice: Hashable { case family(Controllers.Family?), layout(String) }
    var familyBinding: Binding<PictureChoice> {
        Binding(get: { layoutStore.layoutID(for: profile).map { .layout($0) } ?? .family(family) }, set: { choice in
            switch choice {
            case .family(let f):
                family = f; profile.controllerLabels = f?.rawValue ?? "xbox"
                // Where the connected controller has a layout of its own, choosing a built-in diagram says so.
                profile.controllerLayout = layoutStore.controllersLayoutID != nil ? PadProfiles.Profile.builtInLayout : nil
            case .layout(let id):
                // The controller's own layout needs no choice of the profile's; another one does.
                profile.controllerLayout = id == layoutStore.controllersLayoutID ? nil : id
            }
        })
    }
    @ViewBuilder var familyChoices: some View {
        Text("Xbox").tag(PictureChoice.family(nil))
        Text("PlayStation").tag(PictureChoice.family(.playstation))
        Text("Nintendo").tag(PictureChoice.family(.nintendo))
        Text("Steam Controller (2015)").tag(PictureChoice.family(.valve))
        Text("Steam Controller (2026)").tag(PictureChoice.family(.steam2026))
        if !layoutStore.layouts.isEmpty {
            Divider()
            ForEach(layoutStore.layouts) { l in Text(l.name).tag(PictureChoice.layout(l.id)) }
        }
    }
    static let labelsHelp = "Button names and diagram style for this profile only. Other profiles keep their own choice. Custom layouts (Settings › Controllers › Layouts) are listed below the built-in ones; drop a layout file on the picture to import one."
    /// Imports a layout dropped on the picture, and uses it for this profile if asked.
    func importDropped(_ p: PendingLayoutImport, use: Bool) {
        do {
            _ = try layoutStore.save(p.parsed.layout)
            if use { profile.controllerLayout = p.parsed.layout.id }
        } catch { droppedLayoutError = "Couldn't save the layout: \(error.localizedDescription)" }
    }
    static let showHelp = "What the controller picture writes beside each button: what it's mapped to, your hints, or both. A button without a hint shows what it's mapped to."
    var showBinding: Binding<PadProfiles.LabelMode> {
        Binding(get: { PadProfiles.LabelMode(rawValue: pictureLabels) ?? .hints }, set: { pictureLabels = $0.rawValue })
    }
    var labelsPicker: some View {
        Picker("Labels", selection: familyBinding) { familyChoices }.fixedSize().help(Self.labelsHelp)
    }
    var showPicker: some View {
        Picker("Show", selection: showBinding) {
            ForEach(PadProfiles.LabelMode.allCases, id: \.self) { Text($0.title).tag($0) }
        }.fixedSize().help(Self.showHelp)
    }
    var viewPicker: some View {
        Picker("View", selection: Binding(get: { ControllerPictureStyle(rawValue: pictureStyle) ?? .compact }, set: { pictureStyle = $0.rawValue })) {
            ForEach(ControllerPictureStyle.allCases, id: \.self) { Label($0.title, systemImage: $0.symbol).labelStyle(.iconOnly).tag($0).help($0.title) }
        }
        .pickerStyle(.segmented).labelsHidden().fixedSize()
        .help("Compact: each mapping beside its control. Schematic: the controller with every mapping in a column beside it, each joined to its control by a line. Click a control or a mapping to edit it in either view.")
    }
    /// Labels and Show (and, narrowest, Builds On) in one menu when the toolbar line has no room for them; its
    /// title says what they're set to.
    func viewOptionsMenu(withBuildsOn: Bool = false) -> some View {
        let familyTitle = layoutStore.layoutID(for: profile).flatMap { id in layoutStore.layouts.first { $0.id == id }?.name }
            ?? ["playstation": "PlayStation", "nintendo": "Nintendo", "valve": "Steam Controller (2015)", "steam2026": "Steam Controller (2026)"][family?.rawValue ?? ""] ?? "Xbox"
        return Menu {
            Picker("Labels", selection: familyBinding) { familyChoices }
            Picker("Show", selection: showBinding) {
                ForEach(PadProfiles.LabelMode.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            if withBuildsOn { buildsOnItems(title: true) }
        } label: {
            Label(familyTitle, systemImage: "slider.horizontal.3")
        }
        .fixedSize()
        .help("Labels (\(familyTitle)): \(Self.labelsHelp)\nShow (\((PadProfiles.LabelMode(rawValue: pictureLabels) ?? .hints).title)): \(Self.showHelp)" + (withBuildsOn ? "\nBuilds On: \(buildsOnTitle)" : ""))
        .accessibilityLabel("Labels and display")
    }
    var viewOptionsMenu: some View { viewOptionsMenu() }
    var settingsToggle: some View {
        Toggle(isOn: Binding(get: { settingsShown }, set: { _ in toggleSettings() })) {
            Label("Mapping Settings", systemImage: "sidebar.trailing")
        }
        .toggleStyle(.button).labelStyle(.iconOnly).fixedSize()
        .keyboardShortcut("i", modifiers: [.command, .option])
        .help(settingsShown ? "Hide the mapping settings (⌥⌘I). Clicking a control or mapping shows them again."
                            : "Show the mapping settings (⌥⌘I). Clicking a control or mapping also shows them.")
    }

    /// The mapping settings at the editor's right edge, docked beside the picture or floating over it (a shadow,
    /// and Esc or a click beside the controller closes it). Its left edge is the drag handle.
    func settingsPanel(total: CGFloat, width: CGFloat, floating: Bool) -> some View {
        HStack(spacing: 0) {
            // A lone Divider in an overlay draws horizontally, across the middle of the panel; here it's the edge.
            PaneSplitHandle(
                drag: { dx in
                    let start = dragStartWidth ?? width
                    dragStartWidth = start
                    savedInspectorWidth = Double(Self.settingsWidth(total, saved: Double(start - dx)))
                },
                end: { dragStartWidth = nil },
                reset: { savedInspectorWidth = 0 })
                .zIndex(1)
            panelContent(floating: floating).disclosureGroupStyle(WholeRowDisclosureStyle())
        }
        .frame(width: width + 1)
        .frame(maxHeight: .infinity)
        .background(Color(nsColor: .windowBackgroundColor))
        .clipped()
        .shadow(color: .black.opacity(floating ? 0.22 : 0), radius: 14, x: -3)
        .animation(.easeInOut(duration: 0.2), value: floating)
    }

    func panelContent(floating: Bool) -> some View {
        VStack(spacing: 0) {
            HStack {
                Text(editingLayout ? "Edit Layout" : "Mapping Settings").font(.headline)
                Spacer()
                let close = Button { setSettingsShown(false) } label: {
                    Image(systemName: "xmark.circle.fill").font(.title3).foregroundStyle(.secondary)
                }
                .buttonStyle(.plain)
                .help(floating ? "Hide the mapping settings (Esc, or click beside the controller)" : "Hide the mapping settings (⌥⌘I). Clicking a control or mapping shows them again.")
                .accessibilityLabel("Hide mapping settings")
                if floating { close.keyboardShortcut(.cancelAction) } else { close }
            }
            .padding(.horizontal, 16).padding(.vertical, 9)
            Divider()
            Form {
                if editingLayout { layoutInspector } else { controlRouting; inspector }
            }.formStyle(.grouped).frame(maxHeight: .infinity)
        }
    }

    /// With routing chosen control by control: the selected control's routing, at the top of its settings (above
    /// the picture, these rows moved it down whenever the selection changed).
    @ViewBuilder var controlRouting: some View {
        if effectiveRouting == .selective {
            let buttonRoute: PadProfiles.Input? = {
                if case .input(let input) = selection, PadProfiles.Input.padButtons.contains(input) { return input }
                return nil
            }()
            if buttonRoute != nil || !selectedControlRoutes.isEmpty {
                Section {
                    if let input = buttonRoute {
                        Picker("\(input.title(family)) routing", selection: Binding(get: { profile.buttonRoutes?[input.rawValue] ?? .mapped }, set: { route in
                            if profile.buttonRoutes == nil { profile.buttonRoutes = [:] }; profile.buttonRoutes?[input.rawValue] = route
                        })) {
                            ForEach(PadProfiles.ButtonRoute.allCases, id: \.self) { Text($0.title).tag($0) }
                        }
                    }
                    ForEach(selectedControlRoutes, id: \.self) { control in
                        Picker(Self.routeTitles[control, default: control.capitalized] + " routing", selection: Binding(get: { profile.controlRoutes?[control] }, set: { route in
                            if profile.controlRoutes == nil { profile.controlRoutes = [:] }; profile.controlRoutes?[control] = route
                        })) {
                            Text("As the profile’s routing says").tag(Optional<PadProfiles.ButtonRoute>.none)
                            ForEach(PadProfiles.ButtonRoute.allCases, id: \.self) { Text($0.title).tag(Optional($0)) }
                        }
                    }
                } header: {
                    Text("Routing")
                } footer: {
                    if !selectedControlRoutes.isEmpty {
                        Text("Native gyro and tilt delivery to a game is unverified. Touch routing covers finger movement; touchpad clicks keep their button setting. Native routing leaves macOS device visibility unchanged; it does not create a gyro or virtual gamepad for the target.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                }
            }
        }
    }

    var buildsOnTitle: String {
        let under = profile.buildsOn.compactMap { id in all.first { $0.id == id }?.name }
        return under.isEmpty ? "nothing" : under.joined(separator: ", ")
    }
    @ViewBuilder func buildsOnItems(title: Bool) -> some View {
        let others = all.filter { $0.id != profile.id }
        let items = Group {
            if others.isEmpty { Text("No other profiles yet") }
            ForEach(others) { o in
                Toggle(o.name, isOn: Binding(get: { profile.buildsOn.contains(o.id) }, set: { on in
                    if on { profile.buildsOn.append(o.id) } else { profile.buildsOn.removeAll { $0 == o.id } }
                }))
            }
        }
        if title { Menu("Builds On: " + buildsOnTitle) { items } } else { items }
    }
    var buildsOnMenu: some View {
        Menu("Builds on: " + buildsOnTitle) { buildsOnItems(title: false) }
            .fixedSize()
            .help("Anything this profile doesn't set comes from the profiles it builds on (the last one wins).")
    }

    /// The ways between this profile's layers for the layer map (read from the merged profile, as the controller
    /// does, then placed on this profile's own layers by name).
    var mapLinks: [PadLayerReach.Link] {
        let m = merged.layers
        let own: [Int?] = m.map { entry in
            entry.name == "Base" && m.first?.name == entry.name ? 0
                : profile.layers.indices.first { $0 > 0 && profile.layers[$0].name.caseInsensitiveCompare(entry.name) == .orderedSame }
        }
        return PadLayerReach.links(m).compactMap { l in
            guard let a = own[l.from], let b = own[l.to] else { return nil }
            return PadLayerReach.Link(from: a, to: b, kind: l.kind, back: l.back)
        }
    }
    /// Layers turned on with a toggle that nothing in them turns off again (PadLayerReach.stuck).
    var stuckLayerNames: [String] {
        let m = merged.layers
        return PadLayerReach.stuck(m).compactMap { m.indices.contains($0) ? m[$0].name : nil }
    }

    /// A layer that can be turned on but never off. Below the picture, not above it: it comes and goes as mappings
    /// are edited, and above the picture it moved the controller down and back up.
    @ViewBuilder var stuckLayerWarning: some View {
        if !stuckLayerNames.isEmpty {
            let names = stuckLayerNames
            Label {
                Text("No way out of \(names.map { "“\($0)”" }.joined(separator: ", ")): \(names.count == 1 ? "it's" : "they're") turned on with a toggle, but no button in \(names.count == 1 ? "it" : "them") turns \(names.count == 1 ? "it" : "them") off, goes back to the base layer or to another layer. Give a button in \(names.count == 1 ? "that layer" : "each") its toggle, or Layer → Back to the base layer.")
            } icon: { Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow) }
            .font(.caption).fixedSize(horizontal: false, vertical: true)
        }
    }

    var layerBar: some View {
        VStack(alignment: .leading, spacing: 8) {
            if showLayerMap && profile.layers.count > 1 {
                LayerMapView(names: profile.layers.indices.map { $0 == 0 ? "Base" : profile.layers[$0].name },
                             colors: profile.layers.indices.map(layerColor), links: mapLinks, selection: $layerIndex)
                layerTools
            } else {
                ViewThatFits(in: .horizontal) {
                    HStack(spacing: 12) { layerTabs; Spacer(minLength: 0); layerTools }
                    VStack(alignment: .leading, spacing: 8) { layerTabs; layerTools }
                    VStack(alignment: .leading, spacing: 8) {
                        ScrollView(.horizontal) { layerTabs }.scrollIndicators(.never)
                        layerTools
                    }
                }
            }
        }
        .alert("Couldn’t Import Layer", isPresented: Binding(get: { layerImportError != nil }, set: { if !$0 { layerImportError = nil } })) {
            Button("OK", role: .cancel) { layerImportError = nil }
        } message: { Text(layerImportError ?? "") }
        .alert(droppedLayout.map { $0.existing == nil ? "Import the layout “\($0.parsed.layout.name)”?" : "Replace the layout “\($0.existing!.name)”?" } ?? "",
               isPresented: Binding(get: { droppedLayout != nil }, set: { if !$0 { droppedLayout = nil } }), presenting: droppedLayout) { p in
            Button("Import and Use for This Profile") { importDropped(p, use: true) }
            Button(p.existing == nil ? "Import" : "Replace") { importDropped(p, use: false) }
            Button("Cancel", role: .cancel) {}
        } message: { p in Text(p.message) }
        .alert("Couldn’t Import Layout", isPresented: Binding(get: { droppedLayoutError != nil }, set: { if !$0 { droppedLayoutError = nil } })) {
            Button("OK", role: .cancel) { droppedLayoutError = nil }
        } message: { Text(droppedLayoutError ?? "") }
    }

    /// One compact strip of the layer and picture tools: the layer's colour, the layer map, a new layer, the
    /// layer's menu (duplicate, rename, remove, import), Quick Setup and Add Device. Beside the layer tabs when
    /// there's room, below them when not.
    var layerTools: some View {
        HStack(spacing: 10) {
            layerColorPicker
            Toggle(isOn: $showLayerMap) { Label("Layer Map", systemImage: "point.3.connected.trianglepath.dotted") }
                .toggleStyle(.button).labelStyle(.iconOnly)
                .disabled(profile.layers.count < 2)
                .help("Layer Map\nDraw how the layers connect above the tabs, an arc for every way between two layers, with arrowheads showing one way or both. The tabs work as before.")
            Toggle(isOn: Binding(get: { selection == .notifications }, set: { if $0 { if selection != .notifications { beforeNotifications = selection }; revealingSelection.wrappedValue = .notifications } else if selection == .notifications { selection = beforeNotifications } })) { Label("Notifications", systemImage: "bell") }
                .toggleStyle(.button).labelStyle(.iconOnly)
                .help("Notifications\nChoose which on-screen notes this profile shows, for layer changes and the gyro turning on or off.")
                .accessibilityLabel("Notification settings")
            Button { newLayerName = ""; addingLayer = true } label: { Image(systemName: "plus") }
                .help("Add Layer").disabled(profile.layers.count >= 8)
            Menu {
                Button("Duplicate \(layerIndex == 0 ? "Base" : layerName) as a New Layer") { duplicateLayer() }.disabled(profile.layers.count >= 8)
                if layerIndex > 0 {
                    Button("Rename…") { newLayerName = profile.layers[layerIndex].name; renamingLayer = true }
                    Button("Remove Layer", role: .destructive) { removeLayer() }
                }
                Divider()
                Menu("Import Layer") {
                    ForEach(all.filter { $0.id != profile.id }) { source in
                        Menu(source.name) {
                            ForEach(source.layers) { layer in
                                Button(layer.name) {
                                    do {
                                        profile = try PadProfiles.importingLayer(from: source, layerID: layer.id, into: profile, all: everything)
                                        layerIndex = profile.layers.count - 1
                                    } catch { layerImportError = error.localizedDescription }
                                }
                            }
                        }
                    }
                }
                .disabled(profile.layers.count >= 8 || all.allSatisfy { $0.id == profile.id })
            } label: { Image(systemName: "ellipsis.circle") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help("Layer Options\nDuplicate, rename or remove this layer, or import a layer from another profile (its settings and its macros and radial menus; inherited base settings stay with their original profile).")
            layerRoutingMenu
            Menu {
                Button(swapped(.a, .b) ? "Unswap A and B" : "Swap A and B") { swap(.a, .b) }
                Button(swapped(.x, .y) ? "Unswap X and Y" : "Swap X and Y") { swap(.x, .y) }
                Divider()
                Section("Accessibility") {
                    Button("Every Hold Becomes a Toggle (\(layerIndex == 0 ? "Base" : layerName))") {
                        profile.layers[layerIndex] = PadAccessibility.holdsAsToggles(profile.layers[layerIndex], base: layerIndex == 0)
                    }
                    .help("Press once to hold, press again to let go: for keys, mouse buttons, controller buttons and layer holds.")
                    Button("One Hand: Left (Hold L for the Right Side)") { profile = PadAccessibility.oneHanded(profile, left: true); layerIndex = 0 }
                    Button("One Hand: Right (Hold R for the Left Side)") { profile = PadAccessibility.oneHanded(profile, left: false); layerIndex = 0 }
                }
                Divider()
                Button("Clear \(layerIndex == 0 ? "the Base Layer" : layerName)") { profile.layers[layerIndex].bindings = [:] }
            } label: { Image(systemName: "wand.and.stars") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
            .help("Quick Setup\nSwap buttons (they reach games as each other, Nintendo-style A and B for example), accessibility layouts, or clear the layer.")
            DeviceStrip(mainTitle: "", devices: devicesBinding, hasHead: headSourceBinding, shown: $shownDevice, selection: $selection, part: .addMenu)
        }
        .fixedSize()
    }

    /// What the game receives in the layer shown: in the base layer the profile's routing, in another layer its
    /// own (or the profile's). In the tool strip rather than as a row above the picture, which appeared only for
    /// layers other than the base and moved the controller down when switching to them. Tinted when a layer routes
    /// differently from the profile.
    var layerRoutingMenu: some View {
        let own = layerIndex > 0 && profile.layers.indices.contains(layerIndex) ? profile.layers[layerIndex].routingMode : nil
        return Menu {
            if layerIndex > 0, profile.layers.indices.contains(layerIndex) {
                Picker("\(layerName) routing", selection: Binding(get: { profile.layers[layerIndex].routingMode }, set: { profile.layers[layerIndex].routingMode = $0 })) {
                    Text("As the profile (\(effectiveRouting.title))").tag(PadProfiles.RoutingMode?.none)
                    ForEach(PadProfiles.layerRoutingChoices, id: \.self) { Text($0.title).tag(Optional($0)) }
                }
                .pickerStyle(.inline)
            } else {
                Picker("Routing", selection: Binding(get: { effectiveRouting }, set: { profile.routingMode = $0 })) {
                    ForEach(PadProfiles.RoutingMode.shown, id: \.self) { Text($0.title).tag($0) }
                }
                .pickerStyle(.inline)
            }
        } label: {
            Image(systemName: "arrow.triangle.branch").foregroundStyle(own != nil ? layerColor(layerIndex).layerText : Color.primary)
        }
        .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        .help(layerIndex == 0
              ? "Routing\nWhat the game receives (now \(effectiveRouting.title)). The same setting as in Input & Routing. Another layer can route differently: select it, then choose here."
              : "\(layerName) Routing\nWhat the game receives while this layer is on (now \(own?.title ?? "as the profile, " + effectiveRouting.title)). For example the base layer on “Only what this profile maps” and a layer on “The controller itself”, switched with a button set to hold or toggle that layer. Buttons that change layers keep doing that in every layer, so there's always a way back.")
        .accessibilityLabel("\(layerName) routing")
    }

    func swapped(_ a: PadProfiles.Input, _ b: PadProfiles.Input) -> Bool {
        profile.layers[layerIndex][a]?.press == [.pad(b)] && profile.layers[layerIndex][b]?.press == [.pad(a)]
    }
    func swap(_ a: PadProfiles.Input, _ b: PadProfiles.Input) {
        if swapped(a, b) { profile.layers[layerIndex][a] = nil; profile.layers[layerIndex][b] = nil }
        else { profile.layers[layerIndex][a] = .as(.pad(b)); profile.layers[layerIndex][b] = .as(.pad(a)) }
    }

    func finishLayer() {
        // Default-button and text-field submission can share the same event.
        guard addingLayer || renamingLayer else { return }
        let n = newLayerName.trimmingCharacters(in: .whitespacesAndNewlines)
        guard !n.isEmpty else { return }
        if renamingLayer {
            let old = profile.layers[layerIndex].name
            profile.layers[layerIndex].name = n
            renameLayerReferences(old, to: n)
        } else {
            profile.layers.append(PadProfiles.Layer(name: n))
            layerIndex = profile.layers.count - 1
        }
        addingLayer = false; renamingLayer = false
    }
    func renameLayerReferences(_ old: String, to new: String?) {
        if var head = PadProfiles.headMotion(profile, all: everything), head.activationLayer.caseInsensitiveCompare(old) == .orderedSame {
            head.activationLayer = new ?? ""; profile.headMotion = head
        }
        func fix(_ o: [PadProfiles.Output]) -> [PadProfiles.Output] {
            o.compactMap { x in
                switch x {
                case .layerHold(let n) where n.caseInsensitiveCompare(old) == .orderedSame: return new.map { .layerHold($0) }
                case .layerToggle(let n) where n.caseInsensitiveCompare(old) == .orderedSame: return new.map { .layerToggle($0) }
                default: return x
                }
            }
        }
        for l in profile.layers.indices {
            for (k, b) in profile.layers[l].bindings {
                var c = b
                c.press = fix(b.press); c.tap = fix(b.tap); c.hold = fix(b.hold); c.double = fix(b.double); c.togetherOutputs = fix(b.togetherOutputs)
                profile.layers[l].bindings[k] = c.isEmpty ? nil : c
            }
        }
    }
    func removeLayer() {
        let old = profile.layers[layerIndex].name
        profile.layers.remove(at: layerIndex)
        renameLayerReferences(old, to: nil)
        layerIndex = 0
    }

    /// What a stick does, short enough for the picture (nil: it's a stick, as it is).
    func stickLabel(_ s: Int) -> String? {
        if inputSource == .steamUSB && s == 1 && family != .steam2026 {
            let mode = steamTrackpadBinding(1).wrappedValue.mode
            if mode == .absolute { return "Mouse region" }; if mode == .gestures { return "Gestures" }; if mode != .existing { return mode == .trackball ? "Trackball" : mode == .directions ? "Directions" : mode == .stick ? "Stick" : mode == .velocityStick ? "Mouse-like stick" : mode == .dial ? "Scroll wheel" : "Trackpad mouse" }
        }
        let st = layerStick(s) ?? baseStick(s)
        switch st.mode {
        case .stick: return nil
        case .otherStick: return s == 0 ? "R stick" : "L stick"
        case .mouse: return "Mouse"
        case .flick: return "Flick"
        case .scroll: return "Scroll"
        case .driving: return "Drive"
        case .off: return "Off"
        case .keys: return Self.keyRow(st.keys.map { PadEditorLabel.key($0) })
        case .directions:
            let parts = PadProfiles.Input.stickDirections(s).map { shortLabel($0) ?? "·" }
            return parts.allSatisfy { $0 == "·" } ? "Directions" : Self.keyRow(parts)
        }
    }
    /// Up, down, left, right as one short label: "WSAD", "Arrows", or "W S A D".
    static func keyRow(_ t: [String]) -> String {
        if t == ["Up Arrow", "Down Arrow", "Left Arrow", "Right Arrow"] || t == ["↑", "↓", "←", "→"] { return "Arrows" }
        let short = t.map { $0.replacingOccurrences(of: " Arrow", with: "").replacingOccurrences(of: "Left ", with: "L").replacingOccurrences(of: "Right ", with: "R") }
        // Single keys read like WASD: up, left, down, right.
        return short.allSatisfy { $0.count == 1 } ? [0, 2, 1, 3].map { short[$0] }.joined() : short.map { String($0.prefix(4)) }.joined(separator: " ")
    }
    func shortLabel(_ i: PadProfiles.Input) -> String? { shortLabel(profile.layers[layerIndex][i] ?? inherited(i)) }
    /// A button's label on the picture, as Show says: its hint (and hold hint), its keys, or the hint with the keys.
    func pictureLabel(_ b: PadProfiles.Binding?) -> String? {
        let mapped = shortLabel(b)
        let mode = PadProfiles.LabelMode(rawValue: pictureLabels) ?? .hints
        guard mode != .mapped, let b, let hint = b.mainHint else { return mapped }
        var text = hint
        if let h = b.hint(.hold), h != hint { text += " · ⏱\(h)" }
        if mode == .both, let m = mapped, m != "—" { text += " (\(m))" }
        return text
    }
    /// Everything a button does at once, short: "L⌘+L⌥+E" (a key combination in full), "Gyro + LT" (two at most, then "+2").
    func shortLabel(_ binding: PadProfiles.Binding?) -> String? {
        guard let b = binding else { return nil }
        let group = [b.pressOutputs, b.tap, b.hold, b.togetherOutputs].first { !$0.isEmpty } ?? []
        return PadEditorLabel.join(group, title: shortLabel(output:))
    }
    func shortLabel(output o: PadProfiles.Output) -> String? {
        switch o {
        case .keyToggle, .mouseToggle, .padToggle, .triggerToggle: return o.title(family)
        case .key(let k): return PadEditorLabel.key(k)
        case .mouse(let m): return m == .left ? "LMB" : m == .right ? "RMB" : m == .middle ? "MMB" : m == .back ? "M4" : "M5"
        case .pad(let p): return p.title(family)
        case .trigger(let r): return r ? "RT" : "LT"
        case .wheel(let up): return up ? "Wh↑" : "Wh↓"
        case .hwheel(let r): return r ? "Wh→" : "Wh←"
        case .gyroOn, .gyroOff, .gyroToggle: return "Gyro"
        case .layerHold(let n), .layerToggle(let n): return n.count <= 8 ? n : String(n.prefix(7)) + "…"
        case .layersOff: return "Base"
        case .macro: return "Macro"
        case .menu: return "Menu"
        case .keyboard: return "Kbd"
        case .calibrate: return "Calib"
        case .rumble: return "Rumble"
        case .overlayMappings, .overlayMappingsHold, .overlayMappingsToggle: return "Map"
        case .overlayShowHide: return "3D"
        case .overlayNextStyle: return "Style"
        case .overlayRecenter: return "3D ◎"
        case .recenterHead: return "⊕"
        case .headPrecision: return "Fine"
        case .routine(let id): let n = Routines.shared.routine(id)?.name ?? "Routine"; return n.count <= 8 ? n : String(n.prefix(7)) + "…"
        case .nothing: return "—"
        }
    }

    // MARK: Inspector

    @ViewBuilder var inspector: some View {
        switch selection {
        case .input(let i): inputInspector(i)
        case .stick(let s): stickInspector(s)
        case .gyro: gyroInspector
        case .triggers: triggerInspector
        case .deviceInput(let id, let k): deviceInputInspector(id, k)
        case .deviceAxis(let id, let n): deviceAxisInspector(id, n)
        case .touchpad: touchpadInspector
        case .steamPad(let side): steamTrackpadInspector(side)
        case .tilt: tiltInspector
        case .macros: macrosInspector
        case .sequences: sequencesInspector
        case .menus: menusInspector
        case .feedback: feedbackInspector
        case .notifications: notificationsInspector
        case .headMotion:
            PadHeadProfileSettings(settings: headSettingsBinding, profileID: profile.id, layers: merged.layers.map(\.name), family: family,
                remove: { headSourceBinding.wrappedValue = false }, editStick: { selection = .stick($0) }, editInput: { AnyView(inputEditor($0)) })
        }
    }

    func bindingFor(_ i: PadProfiles.Input) -> Binding<PadProfiles.Binding?> {
        Binding(get: { profile.layers[layerIndex][i] }, set: { profile.layers[layerIndex][i] = $0 })
    }

    @ViewBuilder func inputInspector(_ i: PadProfiles.Input) -> some View {
        let own = profile.layers[layerIndex][i]
        let from = own == nil ? inherited(i) : nil
        Section {
            BindingEditor(binding: bindingFor(i), input: i, family: family, layers: profile.layers.dropFirst().map(\.name),
                          inLayer: layerIndex > 0, inherited: from.map(describe))
        } header: {
            HStack {
                InspectorTitle(title: i.title(family), subtitle: layerIndex > 0 ? "\(layerName) layer" : nil, symbol: i.isTrigger ? "l2.button.roundedtop.horizontal" : "circle.circle")
                Spacer()
                if profile.layers.count > 1 { copyInputMenu(i).font(.callout) }
            }
        }
    }

    func describe(_ b: PadProfiles.Binding) -> String {
        func o(_ x: [PadProfiles.Output]) -> String { x.map { $0.title(family) }.joined(separator: " + ") }
        var parts: [String] = []
        if !b.press.isEmpty { parts.append(o(b.press)) }
        if !b.tap.isEmpty { parts.append("tap: " + o(b.tap)) }
        if !b.hold.isEmpty { parts.append("hold: " + o(b.hold)) }
        if !b.double.isEmpty { parts.append("double tap: " + o(b.double)) }
        if let t = b.together, !b.togetherOutputs.isEmpty { parts.append("with \(t.title(family)): " + o(b.togetherOutputs)) }
        return parts.joined(separator: "; ")
    }

    /// The layer's own stick settings, when it has them.
    func layerStick(_ s: Int) -> PadProfiles.Stick? {
        guard layerIndex > 0 else { return nil }
        let l = profile.layers[layerIndex]
        return (s == 0 ? l.leftStick : l.rightStick) ?? PadProfiles.layerSettings(profile, all: everything)[layerName.lowercased()].flatMap { s == 0 ? $0.left : $0.right }
    }
    func baseStick(_ s: Int) -> PadProfiles.Stick { (s == 0 ? profile.leftStick : profile.rightStick) ?? (s == 0 ? merged.left : merged.right) }
    func stickBinding(_ s: Int) -> Binding<PadProfiles.Stick> {
        if let own = layerStick(s) {
            return Binding(get: { layerStick(s) ?? own }, set: { if s == 0 { profile.layers[layerIndex].leftStick = $0 } else { profile.layers[layerIndex].rightStick = $0 } })
        }
        // In a layer without its own settings, a change gives the layer its own copy: editing a layer must
        // never change the base layer (and with it every other layer) behind the user's back.
        if layerIndex > 0 {
            return Binding(get: { baseStick(s) }, set: { if s == 0 { profile.layers[layerIndex].leftStick = $0 } else { profile.layers[layerIndex].rightStick = $0 } })
        }
        return Binding(get: { baseStick(s) }, set: { if s == 0 { profile.leftStick = $0 } else { profile.rightStick = $0 } })
    }
    @ViewBuilder func layerOwnToggle(_ title: String, has: Bool, set: @escaping (Bool) -> Void) -> some View {
        if layerIndex > 0 {
            Section {
                Toggle(title, isOn: Binding(get: { has }, set: set))
            } footer: {
                Text(has ? "While \(layerName) is on, these settings apply instead of the base layer's." : "Off: the same as the base layer. Changing a setting here turns this on, so the base layer stays as it is.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    @ViewBuilder func stickInspector(_ s: Int) -> some View {
        if inputSource == .steamUSB && s == 1 && family != .steam2026 { steamTrackpadInspector(1) }
        else { joystickInspector(s) }
    }
    @ViewBuilder func joystickInspector(_ s: Int) -> some View {
        let st = stickBinding(s)
        layerOwnToggle("Own stick settings in \(layerName)", has: layerStick(s) != nil) { on in
            let v: PadProfiles.Stick? = on ? baseStick(s) : nil
            if s == 0 { profile.layers[layerIndex].leftStick = v } else { profile.layers[layerIndex].rightStick = v }
        }
        Section {
            Picker("Works as", selection: Binding(get: { st.wrappedValue.mode }, set: { m in
                // Four directions start from the keys it had, so switching over keeps what worked.
                if m == .directions, st.wrappedValue.mode == .keys {
                    for (d, k) in zip(PadProfiles.Input.stickDirections(s), st.wrappedValue.keys) where profile.layers[layerIndex][d] == nil {
                        profile.layers[layerIndex][d] = .as(.key(k))
                    }
                }
                var v = st.wrappedValue; v.mode = m; st.wrappedValue = v
            })) { ForEach(PadProfiles.StickMode.allCases, id: \.self) { Text($0.title(forStick: s)).tag($0) } }
            switch st.wrappedValue.mode {
            case .mouse:
                slider("Speed", st.speed, 200...6000, "%.0f /s")
                axisSliders(x: Binding(get: { st.wrappedValue.xScale ?? 1 }, set: { var v = st.wrappedValue; v.xScale = $0 == 1 ? nil : $0; st.wrappedValue = v }),
                            y: Binding(get: { st.wrappedValue.yScale ?? 1 }, set: { var v = st.wrappedValue; v.yScale = $0 == 1 ? nil : $0; st.wrappedValue = v }))
            case .flick:
                slider("One full turn", st.countsPerTurn, 500...20000, "%.0f", info: "Mouse movement that turns the game's camera all the way round. Flick the stick right: it should turn exactly 90°.")
                slider("Flick time", st.flickTime, 0...0.3, "%.2f s")
            case .scroll:
                slider("Speed", Binding(get: { st.wrappedValue.scrollSpeed ?? 20 }, set: { var v = st.wrappedValue; v.scrollSpeed = $0; st.wrappedValue = v }), 2...80, "%.0f lines/s")
            case .driving:
                slider("Steering", Binding(get: { st.wrappedValue.xScale ?? 1 }, set: { var v = st.wrappedValue; v.xScale = abs($0 - 1) < 0.01 ? nil : ($0 * 20).rounded() / 20; st.wrappedValue = v }), 0.25...1.5, "%.0f%%", scale: 100,
                       info: "How far the game's steering goes at full push. Below 100% keeps steering gentle.")
                slider("Throttle and brake", Binding(get: { st.wrappedValue.yScale ?? 1 }, set: { var v = st.wrappedValue; v.yScale = abs($0 - 1) < 0.01 ? nil : ($0 * 20).rounded() / 20; st.wrappedValue = v }), 0.25...1.5, "%.0f%%", scale: 100,
                       info: "How far the triggers are pulled at full push up or down.")
                Toggle("Swap throttle and brake", isOn: st.invertY)
            case .keys:
                ForEach(0..<4, id: \.self) { k in
                    let key = Binding(get: { st.wrappedValue.keys.indices.contains(k) ? st.wrappedValue.keys[k] : 13 },
                                      set: { v in var x = st.wrappedValue; if x.keys.count < 4 { x.keys = [13, 1, 0, 2] }; x.keys[k] = v; st.wrappedValue = x })
                    HStack {
                        Picker(["Up", "Down", "Left", "Right"][k], selection: key) {
                            ForEach(PadProfiles.keys) { Text($0.title).tag($0.code) }
                        }
                        KeyRecordButton { key.wrappedValue = $0 }
                    }
                }
            default: EmptyView()
            }
        } header: {
            HStack {
                InspectorTitle(title: s == 0 ? "Left Stick" : inputSource == .steamUSB && family != .steam2026 ? "Right Trackpad (as stick)" : "Right Stick", subtitle: nil, symbol: s == 0 ? "l.joystick" : "r.joystick")
                Spacer()
                if profile.layers.count > 1 { copyStickMenu(s).font(.callout) }
            }
        } footer: {
            if st.wrappedValue.mode == .driving {
                Text("Left and right steer with the left stick; push up for the right trigger (throttle) and down for the left trigger (brake or reverse), each in proportion. Steering and throttle have dead zones of their own, so steering never touches the throttle. The real triggers still work too.").font(.caption).foregroundStyle(.secondary)
            } else if st.wrappedValue.mode == .flick {
                Text("Push the stick to the edge to turn to face that way; rotate it around the edge to keep turning. Pairs well with gyro aim.").font(.caption).foregroundStyle(.secondary)
            } else if st.wrappedValue.mode == .directions {
                Text("Each direction works like a button (a key, a mouse button, a controller button, tap and hold, layers…) or scrolls smoothly. Set how far each must be pushed and how wide it is under Directions.").font(.caption).foregroundStyle(.secondary)
            } else if st.wrappedValue.mode == .keys {
                Text("For anything other than keys (scrolling, mouse buttons, different things per direction), choose \"Four directions, each set on its own\".").font(.caption).foregroundStyle(.secondary)
            }
        }
        if st.wrappedValue.mode == .directions {
            fourDirectionsSection(s, st)
            ForEach(Array(PadProfiles.Input.stickDirections(s).enumerated()).filter { st.wrappedValue.direction($0.offset).scrolls != true }.map(\.element), id: \.self) { d in
                Section(PadProfiles.Stick.directionNames[PadProfiles.Input.stickDirections(s).firstIndex(of: d) ?? 0]) {
                    BindingEditor(binding: bindingFor(d), input: d, family: family, layers: profile.layers.dropFirst().map(\.name),
                                  inLayer: layerIndex > 0, inherited: profile.layers[layerIndex][d] == nil ? inherited(d).map(describe) : nil, sameTitle: "Nothing")
                }
            }
        }
        if st.wrappedValue.mode == .mouse {
            Section("Acceleration") {
                Picker("Curve", selection: Binding(get: { CurvePreset.of(st.wrappedValue.curve) }, set: { var v = st.wrappedValue; if let c = $0.value { v.curve = c }; st.wrappedValue = v })) {
                    ForEach(CurvePreset.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                slider("Curve", st.curve, 0.5...4, "%.2f", info: "How speed rises as you push the stick: 1 is straight, higher starts slower for fine aim and still reaches full speed, below 1 is quicker off the centre.")
                CurveGraph(power: st.wrappedValue.curve, deadzone: st.wrappedValue.deadzone, boost: st.wrappedValue.edgeBoost ?? 0)
                    .frame(height: 90)
                slider("Speed up at the edge", Binding(get: { st.wrappedValue.edgeBoost ?? 0 }, set: { var v = st.wrappedValue; v.edgeBoost = $0 < 0.025 ? nil : ($0 * 20).rounded() / 20; st.wrappedValue = v }),
                       0...3, "+%.0f%%", scale: 100, info: "Holding the stick all the way out speeds the turn up over time, for quick turns without making fine aim faster.")
                if (st.wrappedValue.edgeBoost ?? 0) > 0 {
                    slider("Over", Binding(get: { st.wrappedValue.edgeBoostTime ?? 0.4 }, set: { var v = st.wrappedValue; v.edgeBoostTime = $0; st.wrappedValue = v }), 0.05...2, "%.2f s")
                }
            }
            perDirectionResponse(s, st)
        }
        if st.wrappedValue.mode == .scroll {
            Section("Curve") { curveControls(st.curve, deadzone: st.wrappedValue.deadzone) }
            perDirectionResponse(s, st)
        }
        if st.wrappedValue.mode != .off {
            if st.wrappedValue.mode == .stick || st.wrappedValue.mode == .otherStick {
                Section("Speed") {
                    axisSliders(x: Binding(get: { st.wrappedValue.xScale ?? 1 }, set: { var v = st.wrappedValue; v.xScale = $0 == 1 ? nil : $0; st.wrappedValue = v }),
                                y: Binding(get: { st.wrappedValue.yScale ?? 1 }, set: { var v = st.wrappedValue; v.yScale = $0 == 1 ? nil : $0; st.wrappedValue = v }))
                }
            }
            Section("Response") {
                slider("Dead zone", st.deadzone, 0...0.5, "%.2f", info: "How far the stick moves before it counts. Raise it if the stick drifts.")
                slider("Full at", st.outer, 0.5...1, "%.2f", info: "How far out the stick counts as fully pushed.")
                if st.wrappedValue.mode == .stick || st.wrappedValue.mode == .otherStick {
                    slider("Game's dead zone", Binding(get: { st.wrappedValue.antiDeadzone ?? 0 }, set: { var v = st.wrappedValue; v.antiDeadzone = $0 < 0.005 ? nil : $0; st.wrappedValue = v }), 0...0.5, "%.2f",
                           info: "Anti-deadzone. Many games ignore small stick movements with a dead zone of their own, so fine aim does nothing until you push further. Set this to that dead zone and the smallest movement starts just past it. 0 is off.")
                }
                Toggle("Invert up and down", isOn: st.invertY)
            }
        }
        Section {
            slider("Outer ring at", Binding(get: { st.wrappedValue.ring ?? 0.9 }, set: { var v = st.wrappedValue; v.ring = abs($0 - 0.9) < 0.005 ? nil : $0; st.wrappedValue = v }),
                   0.5...1, "%.0f%%", scale: 100, info: "How far out the stick goes before its outer ring counts. It lets go a little inside that, so it doesn't flicker at the edge.")
            inputEditor(PadProfiles.Input.stickRing(s))
        } header: { Text("Outer Ring") } footer: {
            Text("Something extra while the stick is pushed near its edge, on top of what it already does: walk, and hold Shift to run at the edge.").font(.caption).foregroundStyle(.secondary)
        }
        Section {
            ForEach(PadProfiles.Input.stickFlicks(s), id: \.self) { f in
                LabeledContent(["Flick up", "Flick down", "Flick left", "Flick right"][PadProfiles.Input.stickFlicks(s).firstIndex(of: f) ?? 0]) { EmptyView() }
                inputEditor(f)
            }
        } header: { Text("Flicks") } footer: {
            Text("A quick flick out to the edge and straight back (within a quarter of a second) taps what's set for that direction, on top of what the stick already does. Pushing and holding isn't a flick. Nothing is worked out while no flick is set.").font(.caption).foregroundStyle(.secondary)
        }
        Section {
            BindingEditor(binding: bindingFor(s == 0 ? .ls : .rs), input: s == 0 ? .ls : .rs, family: family,
                          layers: profile.layers.dropFirst().map(\.name), inLayer: layerIndex > 0,
                          inherited: profile.layers[layerIndex][s == 0 ? .ls : .rs] == nil ? inherited(s == 0 ? .ls : .rs).map(describe) : nil)
        } header: { Text("Stick Click") } footer: {
            if (s == 0 ? profile.leftStick : profile.rightStick) != nil, !profile.buildsOn.isEmpty {
                Button("Use the Settings of the Profile Underneath") { if s == 0 { profile.leftStick = nil } else { profile.rightStick = nil } }.buttonStyle(.link).font(.caption)
            }
        }
        let touch: PadProfiles.Input = s == 0 ? .lstouch : .rstouch
        let touchOnly = Binding(get: { stickBinding(s).wrappedValue.onlyWhileTouched == true },
                                set: { stickBinding(s).wrappedValue.onlyWhileTouched = $0 ? true : nil })
        if sticksSenseTouch || profile.layers[layerIndex][touch] != nil || touchOnly.wrappedValue {
            // Sticks that feel a resting thumb (Steam Controller 2026, HORIPAD for Steam): an input of its own
            // (a layer, gyro on, a key…), and a guard against drift.
            Section {
                BindingEditor(binding: bindingFor(touch), input: touch, family: family,
                              layers: profile.layers.dropFirst().map(\.name), inLayer: layerIndex > 0,
                              inherited: profile.layers[layerIndex][touch] == nil ? inherited(touch).map(describe) : nil)
                Toggle("Only move while touched", isOn: touchOnly)
                    .help("The stick counts as centred whenever your thumb is off it, so a drifting stick, or a bump while you reach for another button, does nothing.")
            } header: { Text("Stick Touch") } footer: {
                Text("The stick senses your thumb resting on it, without moving or clicking it. Set it to Gyro on to aim with motion only while your thumb is on the stick, or to a layer. Only move while touched stops stick drift.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }

    /// A connected controller whose sticks sense a resting thumb.
    var sticksSenseTouch: Bool {
        family == .steam2026 || ControllerDevices.shared.connected.contains { ReportPadDriver.sensesStickTouch(vendor: $0.vendorID, product: $0.productID) }
    }

    var layerGyro: PadProfiles.Gyro? {
        guard layerIndex > 0 else { return nil }
        return profile.layers[layerIndex].gyro ?? PadProfiles.layerSettings(profile, all: everything)[layerName.lowercased()]?.gyro
    }
    var gyroBinding: Binding<PadProfiles.Gyro> {
        if let own = layerGyro { return Binding(get: { layerGyro ?? own }, set: { profile.layers[layerIndex].gyro = $0 }) }
        // A change made in a layer becomes that layer's own (see stickBinding).
        if layerIndex > 0 { return Binding(get: { profile.gyro ?? merged.gyro }, set: { profile.layers[layerIndex].gyro = $0 }) }
        return Binding(get: { profile.gyro ?? merged.gyro }, set: { profile.gyro = $0 })
    }

    @ViewBuilder var gyroInspector: some View {
        let g = gyroBinding
        layerOwnToggle("Own gyro settings in \(layerName)", has: layerGyro != nil) { on in
            profile.layers[layerIndex].gyro = on ? (profile.gyro ?? merged.gyro) : nil
        }
        Section {
            Picker("Moves", selection: g.output) { ForEach(PadProfiles.GyroOutput.allCases, id: \.self) { Text($0.title).tag($0) } }
            if g.wrappedValue.output != .off {
                Picker("When", selection: g.startsOn) {
                    Text("Always, unless a “Gyro off” button is held").tag(true)
                    Text("Only while a “Gyro on” button is held").tag(false)
                }
            }
        } header: {
            HStack {
                InspectorTitle(title: "Gyro", subtitle: nil, symbol: "gyroscope")
                Spacer()
                if profile.layers.count > 1 { copyGyroMenu().font(.callout) }
            }
        } footer: {
            if g.wrappedValue.output != .off {
                Text(g.wrappedValue.startsOn ? "Give a button “Gyro off while held” to reposition the controller without turning, like lifting a mouse." : "Give a button “Gyro on while held”, for example the aim trigger.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        if g.wrappedValue.output == .wheel {
            Section {
                slider("Full lock at", Binding(get: { g.wrappedValue.wheelAngle ?? 45 }, set: { var v = g.wrappedValue; v.wheelAngle = $0.rounded(); g.wrappedValue = v }),
                       10...90, "%.0f°", info: "Turning the controller this far, like a steering wheel, steers all the way. Smaller is quicker steering.")
                slider("Straight within", Binding(get: { g.wrappedValue.wheelDeadzone ?? 2 }, set: { var v = g.wrappedValue; v.wheelDeadzone = ($0 * 2).rounded() / 2; g.wrappedValue = v }),
                       0...15, "%.1f°", info: "Turns smaller than this steer straight, so holding it nearly level doesn't drift.")
                Toggle("Invert left and right", isOn: g.invertX)
                WheelLiveBar()
            } header: { Text("Steering") } footer: {
                Text("Turn the controller like a wheel to steer with the left stick: level is straight ahead, the right side down steers right. Hold it however is comfortable (flat, tipped up towards you, or upright like a wheel); the gyro and the controller's sense of gravity work out the turn. The left stick's own movement still adds to it.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
        if g.wrappedValue.output != .off && g.wrappedValue.output != .wheel {
            Section("Left and right comes from") {
                slider("Turning (yaw)", Binding(get: { g.wrappedValue.yaw }, set: { var v = g.wrappedValue; v.yawAmount = ($0 * 20).rounded() / 20; v.rollAmount = v.roll; g.wrappedValue = v }),
                       0...2, "%.0f%%", scale: 100, info: "Turning the controller left and right, like turning a steering wheel lying flat.")
                slider("Tilting (roll)", Binding(get: { g.wrappedValue.roll }, set: { var v = g.wrappedValue; v.rollAmount = ($0 * 20).rounded() / 20; v.yawAmount = v.yaw; g.wrappedValue = v }),
                       0...2, "%.0f%%", scale: 100, info: "Tilting the controller sideways. Some players like a mix of both: it feels natural however you hold the controller.")
                Toggle("Turn about gravity", isOn: Binding(get: { g.wrappedValue.worldSpace == true }, set: { var v = g.wrappedValue; v.worldSpace = $0 ? true : nil; g.wrappedValue = v }))
                    .help("Left and right is turning the controller about the vertical, whichever way it is tipped or rolled in your hands. Uses the controller's accelerometer; Turning (yaw) sets its strength and Tilting is not used.")
            }
        }
        if g.wrappedValue.output == .mouse {
            Section("Sensitivity") {
                Toggle("Real-world sensitivity", isOn: Binding(get: { g.wrappedValue.realWorld != nil }, set: { var v = g.wrappedValue; v.realWorld = $0 ? 1 : nil; g.wrappedValue = v }))
                    .help("Set how far the view turns for each degree you turn the controller, instead of a mouse speed. Needs the game's mouse movement for one full turn, the same number a flick stick uses.")
                if g.wrappedValue.realWorld != nil {
                    slider("View turns", Binding(get: { g.wrappedValue.realWorld ?? 1 }, set: { var v = g.wrappedValue; v.realWorld = $0; g.wrappedValue = v }), 0.25...6, "%.2f ×", info: "1 × turns the view exactly as far as the controller. 2 × turns it twice as far.")
                    slider("Mouse movement for a full turn", Binding(get: { g.wrappedValue.countsPerTurn ?? 4000 }, set: { var v = g.wrappedValue; v.countsPerTurn = $0; g.wrappedValue = v }), 500...30000, "%.0f", info: "How far the mouse moves to turn all the way round in this game at its current mouse sensitivity. Adjust until a quarter turn of the controller at 1 × turns the view a quarter turn.")
                } else {
                // One graph for the whole response: the sensitivity at each turning speed (acceleration), the
                // steadiness zones on the same speeds, and the controller live.
                GyroResponseGraph(gyro: g, tester: tester)
                slider("Sensitivity", Binding(get: { g.wrappedValue.responseCurve.first?.sensitivity ?? g.wrappedValue.sensitivity },
                                              set: { new in
                                                  var v = g.wrappedValue
                                                  if let c = v.curve, let old = c.first?.sensitivity, old > 0 {
                                                      v.curve = c.map { PadProfiles.GyroCurvePoint(speed: $0.speed, sensitivity: ($0.sensitivity * new / old * 10).rounded() / 10) }
                                                  } else if let f = v.fastSensitivity, v.sensitivity > 0 {
                                                      v.fastSensitivity = f * new / v.sensitivity
                                                  }
                                                  v.sensitivity = new; g.wrappedValue = v
                                              }), 0.5...40, "%.1f",
                       info: "Mouse movement per degree turned at slow speeds. With a curve, the whole curve scales with it.")
                axisSliders(x: Binding(get: { g.wrappedValue.xScale ?? 1 }, set: { var v = g.wrappedValue; v.xScale = $0 == 1 ? nil : $0; g.wrappedValue = v }),
                            y: Binding(get: { g.wrappedValue.yScale ?? 1 }, set: { var v = g.wrappedValue; v.yScale = $0 == 1 ? nil : $0; g.wrappedValue = v }))
                if g.wrappedValue.curve != nil || g.wrappedValue.fastSensitivity != nil {
                    Button("Flatten the Curve") { var v = g.wrappedValue; v.curve = nil; v.fastSensitivity = nil; g.wrappedValue = v }
                        .help("One sensitivity at every speed: no acceleration.")
                }
                Text("Drag the points to set the sensitivity at each turning speed: higher on the right makes fast turns go further while slow aiming stays precise. Double-click to add a point, right-click one to remove it. The shaded zones are steadiness (below), and the pink dot is your controller now.")
                    .font(.caption).foregroundStyle(.secondary)
                }
            }
        } else if g.wrappedValue.output == .scroll {
            Section("Scrolling") {
                slider("Speed", Binding(get: { g.wrappedValue.scrollRate ?? 0.1 }, set: { var v = g.wrappedValue; v.scrollRate = $0; g.wrappedValue = v }), 0.02...1, "%.2f", info: "Wheel steps for each degree the controller is tipped back or forward.")
            }
        } else if g.wrappedValue.output != .off && g.wrappedValue.output != .wheel {
            Section("Stick") {
                // The same graph as for the mouse: how far the stick is pushed at each turning speed, steadiness, live dot.
                GyroResponseGraph(gyro: g, tester: tester)
                slider("Full push at", g.stickFullSpeed, 30...720, "%.0f °/s", info: "Turning this fast pushes the stick all the way.")
                slider("Least push", g.stickMinimum, 0...0.5, "%.2f", info: "Games ignore small stick movements; this starts beyond their dead zone.")
            }
        }
        if g.wrappedValue.output != .off && g.wrappedValue.output != .wheel {
            Section {
                slider("Steady below", g.tightening, 0...10, "%.1f °/s", info: "Movements slower than this (hand shake) are scaled down: the orange zone and dashed line on the graph. 0 is off.")
                slider("Smoothing below", g.smoothing, 0...20, "%.1f °/s", info: "Movements slower than this are averaged for steadier aim, fading out by twice this speed: the teal zone on the graph. Fast ones stay instant. 0 is off.")
                Toggle("Smart smoothing (One Euro filter)", isOn: Binding(get: { g.wrappedValue.filter == true }, set: { var v = g.wrappedValue; v.filter = $0 ? true : nil; g.wrappedValue = v }))
                    .help("Smooths slow, steady turning a lot and steps aside as you speed up, so flicks don't lag. It reacts to how quickly your speed changes rather than to one speed.")
                if g.wrappedValue.filter == true {
                    slider("Steadiness", Binding(get: { 20 - (g.wrappedValue.filterMinCutoff ?? 5) }, set: { var v = g.wrappedValue; v.filterMinCutoff = max(0.3, 20 - $0); g.wrappedValue = v }), 0...19.7, "%.1f",
                           info: "How much slow, careful aiming is smoothed. Higher is steadier.")
                    slider("Quick when fast", Binding(get: { g.wrappedValue.filterBeta ?? 0.05 }, set: { var v = g.wrappedValue; v.filterBeta = $0; g.wrappedValue = v }), 0...0.5, "%.2f",
                           info: "How quickly smoothing gets out of the way as you turn faster, so flicks don't lag.")
                }
            } header: { Text("Steadiness") } footer: {
                Text("Three ways to steady aim, all off by default. Steady below shrinks tiny movements (shake), Smoothing below averages slow ones, and Smart smoothing adapts to how you move. Start with one, and watch the dot on the graph while you test.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            Section("Motion") {
                Toggle("Invert left and right", isOn: g.invertX)
                Toggle("Invert up and down", isOn: g.invertY)
                Toggle("Keep the gyro calibrated automatically", isOn: g.autoCalibrate)
                    .help("Whenever the controller hasn’t moved for five seconds, in your hands or put down, its drift is measured again. Nothing shows on screen unless a clear drift was corrected.")
                    .disabled(!PadProfiles.automaticCalibration)
                if !PadProfiles.automaticCalibration {
                    Text("Off for every profile in Controls → Controller Settings. Calibrate with your shortcut.").font(.caption).foregroundStyle(.secondary)
                }
                Text("Calibrate any time with a button set to “Calibrate the gyro”, or a keyboard shortcut in Controls → Controller Settings.")
                    .font(.caption).foregroundStyle(.secondary)
            }

        }
        if profile.gyro != nil, !profile.buildsOn.isEmpty {
            Section { Button("Use the Gyro of the Profile Underneath") { profile.gyro = nil }.buttonStyle(.link) }
        }
    }

    @ViewBuilder var triggerInspector: some View {
        let t = Binding(get: { profile.triggers ?? merged.triggers }, set: { profile.triggers = $0 })
        Section {
            slider("Pressed at", t.soft, 0.05...0.9, "%.0f%%", scale: 100, info: "How far a trigger is pulled to count as pressed when it's set to a key or button.")
            Picker("Behavior", selection: Binding(get: { t.wrappedValue.behavior ?? .standard }, set: { t.wrappedValue.behavior = $0 })) {
                ForEach(PadProfiles.Triggers.Behavior.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            if t.wrappedValue.behavior == .hipFire || t.wrappedValue.behavior == .exclusive {
                slider("Decision time", Binding(get: { t.wrappedValue.decisionTime ?? 0.15 }, set: { t.wrappedValue.decisionTime = $0 }), 0.02...0.4, "%.2f s", info: "Wait this long before the soft action. A fast pull to the full threshold skips it. Exclusive mode keeps a slow soft pull from also firing the full action.")
            }
            if t.wrappedValue.behavior == .hair {
                slider("Release distance", Binding(get: { t.wrappedValue.releaseDistance ?? 0.08 }, set: { t.wrappedValue.releaseDistance = $0 }), 0.02...0.3, "%.0f%%", scale: 100, info: "After the first press, ease off by this much to release, then pull by this much to press again without returning to rest.")
            }
            slider("Full pull at", t.full, 0.5...1, "%.0f%%", scale: 100, info: "When \(PadProfiles.Input.ltfull.title(family)) and \(PadProfiles.Input.rtfull.title(family)) count: a second action at the end of the pull.")
            Toggle("Mid pull (a third stage)", isOn: Binding(get: { t.wrappedValue.mid != nil }, set: { t.wrappedValue.mid = $0 ? min(max(0.6, t.wrappedValue.soft + 0.05), t.wrappedValue.full - 0.05) : nil }))
                .help("Adds \(PadProfiles.Input.ltmid.title(family)) and \(PadProfiles.Input.rtmid.title(family)): held while a trigger is pulled past its middle point, between the soft and full pulls.")
            if let mid = t.wrappedValue.mid {
                slider("Mid pull at", Binding(get: { mid }, set: { t.wrappedValue.mid = $0 }), 0.1...0.95, "%.0f%%", scale: 100,
                       info: "How far a trigger is pulled for its mid pull. It lets go a little below this, so it doesn't flicker there.")
            }
        } header: {
            InspectorTitle(title: "Trigger Pull", subtitle: nil, symbol: "r2.button.roundedtop.horizontal")
        } footer: {
            if layerIndex > 0 { Text("Trigger pull is set once for the whole profile: changing it here changes it in every layer.").font(.caption).foregroundStyle(.orange) }
            Text("A trigger with nothing set stays a trigger. Set \(PadProfiles.Input.rt.title(family)) and \(PadProfiles.Input.rtfull.title(family)) to different things for a two-stage trigger.").font(.caption).foregroundStyle(.secondary)
        }
        if t.wrappedValue.mid != nil {
            Section("Mid Pull") {
                LabeledContent(PadProfiles.Input.ltmid.title(family)) { EmptyView() }
                inputEditor(.ltmid)
                LabeledContent(PadProfiles.Input.rtmid.title(family)) { EmptyView() }
                inputEditor(.rtmid)
            }
        }
        Section {
            slider("Dead zone", Binding(get: { t.wrappedValue.analogDeadzone ?? 0 }, set: { t.wrappedValue.analogDeadzone = $0 < 0.005 ? nil : $0 }), 0...0.5, "%.0f%%", scale: 100,
                   info: "Pulled less than this, the game sees the trigger at rest. Keeps a resting finger from creeping the throttle.")
            slider("All the way at", Binding(get: { t.wrappedValue.analogFull ?? 1 }, set: { t.wrappedValue.analogFull = $0 > 0.995 ? nil : $0 }), 0.5...1, "%.0f%%", scale: 100,
                   info: "Pulled this far, the game sees the trigger fully pulled, so full throttle doesn't need the last bit of travel.")
            slider("Response curve", Binding(get: { t.wrappedValue.analogCurve ?? 1 }, set: { t.wrappedValue.analogCurve = abs($0 - 1) < 0.02 ? nil : $0 }), 0.5...3, "%.2f",
                   info: "1 is straight. Above 1 the first part of the pull does less, for fine throttle and braking control; below 1 it does more.")
        } header: {
            InspectorTitle(title: "Pull as a Trigger", subtitle: "Throttle and brake", symbol: "gauge.with.dots.needle.33percent")
        } footer: {
            Text("How far the game sees the trigger pulled, when it stays a trigger (left as itself, or set to a trigger). Keys and buttons set on the trigger aren't affected. No added delay.").font(.caption).foregroundStyle(.secondary)
        }
        adaptiveTriggerSections
    }

    /// Left/right and up/down speed as percentages of the main setting.
    @ViewBuilder func axisSliders(x: Binding<Double>, y: Binding<Double>) -> some View {
        slider("Left and right", Binding(get: { x.wrappedValue }, set: { x.wrappedValue = ($0 * 20).rounded() / 20 }), 0.25...3, "%.0f%%", scale: 100,
               info: "Speed of left and right movement compared with the main speed (100% is the same).")
        slider("Up and down", Binding(get: { y.wrappedValue }, set: { y.wrappedValue = ($0 * 20).rounded() / 20 }), 0.25...3, "%.0f%%", scale: 100,
               info: "Many players like up and down a little slower than left and right.")
    }

    func slider(_ title: String, _ v: Binding<Double>, _ range: ClosedRange<Double>, _ fmt: String, scale: Double = 1, info: String? = nil) -> some View {
        LabeledContent {
            // Saves when you let go (see SettledSlider); the number follows the drag.
            SettledSlider(value: v, in: range, display: { String(format: fmt, $0 * scale) }).frame(minWidth: 190)
        } label: {
            HStack(spacing: 4) { Text(title); if let info { InfoButton(info) } }
        }
    }
}

// MARK: - What one button does

struct BindingEditor: View {
    @Binding var binding: PadProfiles.Binding?
    /// The controller's button being set (nil: a device's).
    let input: PadProfiles.Input?
    let family: Controllers.Family?
    let layers: [String]
    let inLayer: Bool
    var inherited: String? = nil
    /// What "leave it" is called outside a layer.
    var sameTitle = "Itself"
    @State private var more = false

    enum Kind: String, CaseIterable { case same, press, toggle, taps, cycle }
    var kind: Kind {
        if let c = binding?.cycle, !c.isEmpty { return .cycle }
        guard let b = binding, !(b.press.isEmpty && b.tap.isEmpty && b.hold.isEmpty && b.double.isEmpty && (b.longHold ?? []).isEmpty) else { return .same }
        if !b.tap.isEmpty || !b.hold.isEmpty || !b.double.isEmpty { return .taps }
        return b.togglesOnPress ? .toggle : .press
    }

    var body: some View {
        Picker("Does", selection: Binding(get: { kind }, set: setKind)) {
            Text(inLayer ? "Inherited" : sameTitle).tag(Kind.same)
            Text("While held").tag(Kind.press)
            Text("Toggle").tag(Kind.toggle)
            Text("Tap / Hold").tag(Kind.taps)
            Text("Cycle").tag(Kind.cycle)
        }
        .pickerStyle(.segmented)
        if kind == .same, let inherited {
            LabeledContent(inLayer ? "Inherited action" : "Inherited from parent profile") { Text(inherited).foregroundStyle(.secondary) }
        }
        // Left as itself, it can still say what it does in the game.
        if kind == .same, input != nil { hintField(.press, "Hint", example: "Jump") }
        if let b = binding {
            switch kind {
            case .press:
                OutputsEditor(title: "Press", outputs: field(\.press), family: family, layers: layers)
                hintField(.press, "Hint")
                Toggle("Repeat while held", isOn: Binding(get: { (b.turbo ?? 0) > 0 }, set: { binding?.turbo = $0 ? 100 : nil }))
                if let t = b.turbo, t > 0 {
                    LabeledContent("Every") { Stepper("\(t) ms", value: Binding(get: { t }, set: { binding?.turbo = $0 }), in: 30...1000, step: 10) }
                }
            case .toggle:
                VStack(alignment: .leading, spacing: 8) {
                    Text("Press once to keep the selected output held. Press again to release it. Turning the profile off releases it too.")
                        .font(.caption).foregroundStyle(.secondary)
                    OutputsEditor(title: "Toggle", outputs: field(\.press), family: family, layers: layers, toggled: true)
                    hintField(.press, "Hint", example: "Crouch")
                    Text("Keys and mouse buttons work on the Mac. Controller buttons and triggers are output through Nokcandu's Windows-game controller route.")
                        .font(.caption).foregroundStyle(.secondary)
                }.accessibilityElement(children: .contain)
            case .taps:
                OutputsEditor(title: "Tap", outputs: field(\.tap), family: family, layers: layers)
                hintField(.tap, "Tap hint")
                OutputsEditor(title: "Hold", outputs: field(\.hold), family: family, layers: layers)
                hintField(.hold, "Hold hint", example: "Inspect")
                OutputsEditor(title: "Double tap", outputs: field(\.double), family: family, layers: layers)
                if !b.double.isEmpty { hintField(.double, "Double tap hint", example: "Quick swap") }
                LabeledContent("Hold after") {
                    Stepper("\(Int((b.holdTime ?? 0.2) * 1000)) ms", value: Binding(get: { b.holdTime ?? 0.2 }, set: { binding?.holdTime = $0 }), in: 0.08...1, step: 0.02)
                }
                if !b.double.isEmpty {
                    LabeledContent {
                        Stepper("\(Int((b.doubleTime ?? 0.22) * 1000)) ms", value: Binding(get: { b.doubleTime ?? 0.22 },
                                set: { binding?.doubleTime = abs($0 - 0.22) < 0.005 ? nil : $0 }), in: 0.1...0.6, step: 0.02)
                    } label: {
                        HStack(spacing: 4) {
                            Text("Second press within")
                            InfoButton("How soon the second press must come to count as a double tap. With a double tap set, a single tap waits this long to be sure (unless Tap fires at once is on), so shorter feels quicker.")
                        }
                    }
                }
                if !b.double.isEmpty && !b.tap.isEmpty && b.instantTap != true {
                    Label("A single tap fires up to \(Int(((b.doubleTime ?? 0.22)) * 1000)) ms after you let go, while it waits to see if a second press comes. Where speed matters, turn on Tap fires at once below.",
                          systemImage: "timer").font(.caption).foregroundStyle(.orange)
                }
                OutputsEditor(title: "Long hold", outputs: optionalField(\.longHold), family: family, layers: layers)
                if !(b.longHold ?? []).isEmpty {
                    hintField(.longHold, "Long hold hint", example: "Inspect")
                    LabeledContent("Long hold after") {
                        Stepper("\(Int((b.longTime ?? 0.8) * 1000)) ms", value: Binding(get: { b.longTime ?? 0.8 }, set: { binding?.longTime = $0 }),
                                in: max(0.3, (b.holdTime ?? 0.2) + 0.1)...3, step: 0.05)
                    }
                    Text("Held past this, the long hold takes over from the hold (reload, then inspect).").font(.caption).foregroundStyle(.secondary)
                }
                Toggle("Tap fires at once", isOn: Binding(get: { b.instantTap == true }, set: { binding?.instantTap = $0 ? true : nil }))
                Text("The tap happens the moment you press, instead of after it's clear it wasn't a hold or double tap. A hold or double tap still follows it.")
                    .font(.caption).foregroundStyle(.secondary)
            case .cycle:
                Text("Each press does the next one in the list, then starts over (weapons 1, 2, 3; zoom levels).").font(.caption).foregroundStyle(.secondary)
                let sets = b.cycle ?? []
                ForEach(sets.indices, id: \.self) { i in
                    HStack(alignment: .top) {
                        OutputsEditor(title: "Press \(i + 1)", outputs: cycleField(i), family: family, layers: layers)
                        if sets.count > 2 {
                            Button { var c = sets; c.remove(at: i); binding?.cycle = c } label: { Image(systemName: "minus.circle") }
                                .buttonStyle(.borderless).help("Remove this step")
                        }
                    }
                }
                if sets.count < 4 { Button("Add Step") { binding?.cycle = sets + [[.nothing]] } }
                hintField(.cycle, "Hint", example: "Next weapon")
            case .same: EmptyView()
            }
        }
        DisclosureGroup("More", isExpanded: Binding(get: { more || binding?.together != nil }, set: { more = $0 })) {
            Picker("Pressed together with", selection: Binding(get: { binding?.together }, set: { v in
                var b = binding ?? PadProfiles.Binding()
                b.together = v
                if v != nil && b.togetherOutputs.isEmpty { b.togetherOutputs = [.nothing] }
                if v == nil { b.togetherOutputs = [] }
                binding = b.isEmpty && b.together == nil ? nil : b
            })) {
                Text("Nothing").tag(PadProfiles.Input?.none)
                ForEach(PadProfiles.Input.allCases.filter { $0 != input }, id: \.self) { Text($0.title(family)).tag(PadProfiles.Input?.some($0)) }
            }
            .help("Both pressed at the same moment (within 1/20 s) do something else. This button then waits that long before acting alone.")
            if binding?.together != nil {
                OutputsEditor(title: "Together", outputs: field(\.togetherOutputs), family: family, layers: layers)
                hintField(.together, "Together hint", example: "Ultimate")
            }
            OutputsEditor(title: "When let go", outputs: optionalField(\.release), family: family, layers: layers)
            Text("Happens as the button is released, whatever it did while held (throw on release).").font(.caption).foregroundStyle(.secondary)
            if !(binding?.release ?? []).isEmpty { hintField(.release, "When let go hint", example: "Throw") }
        }
    }

    /// Words of your own for what an action does, shown on the controller picture and the 3D overlay (Show:
    /// Hints, or Hints and keys). Blank is none.
    func hintField(_ part: PadProfiles.Binding.HintPart, _ title: String, example: String = "Reload") -> some View {
        HintField(title: title, example: example, text: Binding(get: { binding?.hint(part) ?? "" }, set: { v in
            var b = binding ?? PadProfiles.Binding()
            b.setHint(part, v)
            binding = b.isEmpty && b.together == nil && b.hints == nil ? nil : b
        }))
    }

    func field(_ k: WritableKeyPath<PadProfiles.Binding, [PadProfiles.Output]>) -> Binding<[PadProfiles.Output]> {
        Binding(get: { binding?[keyPath: k] ?? [] }, set: { v in
            var b = binding ?? PadProfiles.Binding()
            b[keyPath: k] = k == \.press && b.togglePress == true ? v.compactMap(\.toggledOutput) : v
            binding = b
        })
    }

    /// An optional list (release, long hold): empty clears it, and a binding left with nothing goes away.
    func optionalField(_ k: WritableKeyPath<PadProfiles.Binding, [PadProfiles.Output]?>) -> Binding<[PadProfiles.Output]> {
        Binding(get: { binding?[keyPath: k] ?? [] }, set: { v in
            var b = binding ?? PadProfiles.Binding()
            b[keyPath: k] = v.isEmpty ? nil : v
            binding = b.isEmpty && b.together == nil ? nil : b
        })
    }
    func cycleField(_ i: Int) -> Binding<[PadProfiles.Output]> {
        Binding(get: { (binding?.cycle ?? []).indices.contains(i) ? binding!.cycle![i] : [] }, set: { v in
            guard var c = binding?.cycle, c.indices.contains(i) else { return }
            c[i] = v.isEmpty ? [.nothing] : v
            binding?.cycle = c
        })
    }

    func setKind(_ k: Kind) {
        switch k {
        case .cycle:
            var b = binding ?? PadProfiles.Binding()
            let first = !b.press.isEmpty ? b.press.map(\.heldOutput) : !b.tap.isEmpty ? b.tap : [.nothing]
            b.cycle = [first, [.nothing]]
            b.togglePress = nil; b.turbo = nil
            b.press = []; b.tap = []; b.hold = []; b.double = []; b.longHold = nil
            binding = b
            return
        default: break
        }
        if k != .cycle, binding?.cycle != nil { binding?.cycle = nil }
        switch k {
        case .cycle: break
        case .same:
            // What it did goes; its hints stay (they still say what the button does in the game).
            let hints = binding?.hints
            if let t = binding?.together, let o = binding?.togetherOutputs, !o.isEmpty { binding = PadProfiles.Binding(together: t, togetherOutputs: o); binding?.hints = hints }
            else if let hints { var b = PadProfiles.Binding(); b.hints = hints; binding = b }
            else { binding = nil }
        case .toggle:
            var b = binding ?? PadProfiles.Binding()
            let source = b.press.isEmpty ? b.tap : b.press
            b.press = source.compactMap(\.toggledOutput)
            if b.press.isEmpty { b.press = [.nothing] }
            b.togglePress = true; b.turbo = nil
            b.tap = []; b.hold = []; b.double = []; b.longHold = nil; b.instantTap = nil
            binding = b
        case .press:
            var b = binding ?? PadProfiles.Binding()
            b.togglePress = nil; b.press = b.press.map(\.heldOutput)
            if b.press.isEmpty { b.press = b.tap.isEmpty ? [.nothing] : b.tap }
            b.tap = []; b.hold = []; b.double = []; b.longHold = nil; b.instantTap = nil
            binding = b
        case .taps:
            var b = binding ?? PadProfiles.Binding()
            b.togglePress = nil; b.press = b.press.map(\.heldOutput)
            if b.tap.isEmpty { b.tap = b.press.isEmpty ? (input.map { $0.isTrigger || $0.isVirtual ? [.nothing] : [.pad($0)] } ?? [.nothing]) : b.press }
            if b.hold.isEmpty { b.hold = [.nothing] }
            b.press = []; b.turbo = nil
            binding = b
        }
    }
}

/// The inspector's heading: what's selected, with its symbol.
struct InspectorTitle: View {
    let title: String
    let subtitle: String?
    let symbol: String
    var body: some View {
        HStack(spacing: 8) {
            Image(systemName: symbol).font(.title2).foregroundStyle(Color.accentColor)
            VStack(alignment: .leading, spacing: 0) {
                Text(title).font(.title3.bold()).foregroundStyle(.primary)
                if let subtitle { Text(subtitle).font(.caption).foregroundStyle(.secondary) }
            }
        }
        .textCase(nil)
        .padding(.bottom, 2)
    }
}

/// A list of things to do together (a combination), each removable, plus a menu to add another.
struct OutputsEditor: View {
    let title: String
    @Binding var outputs: [PadProfiles.Output]
    let family: Controllers.Family?
    let layers: [String]
    var toggled = false
    @State private var recording = false
    @State private var monitor: Any?
    @State private var recorder = PadOutputRecorder()
    @Environment(\.padExtras) var extras

    func add(_ selected: PadProfiles.Output) {
        guard let o = toggled ? selected.toggledOutput : selected else { return }
        if o == .nothing { outputs = [.nothing] } else { outputs.removeAll { $0 == .nothing }; if !outputs.contains(o) { outputs.append(o) } }
    }

    /// The next key, mouse button or scroll becomes an output. Modifiers held with a key are added too (Shift+R).
    func record() {
        recording = true; recorder.reset()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged, .leftMouseDown, .rightMouseDown, .otherMouseDown, .scrollWheel]) { e in
            // Keys and clicks the controller's live mapping produces are Nokcandu's own, not a choice.
            if let cg = e.cgEvent, PadEventSource.isOwn(cg, processID: getpid()) { return e }
            let input: PadOutputRecorder.Input
            switch e.type {
            case .flagsChanged:
                let k = Int(e.keyCode)
                let down: Bool
                switch k {
                case 56, 60: down = e.modifierFlags.contains(.shift)
                case 59, 62: down = e.modifierFlags.contains(.control)
                case 58, 61: down = e.modifierFlags.contains(.option)
                case 55, 54: down = e.modifierFlags.contains(.command)
                case 63: down = e.modifierFlags.contains(.function)
                case 57: down = true
                default: return e
                }
                input = .modifier(k, down: down)
            case .keyDown: input = .key(Int(e.keyCode))
            case .leftMouseDown: input = .mouseButton(0)
            case .rightMouseDown: input = .mouseButton(1)
            case .otherMouseDown: input = .mouseButton(e.buttonNumber)
            case .scrollWheel: input = .wheel(Double(e.scrollingDeltaY))
            default: return e
            }
            switch recorder.receive(input) {
            case .waiting: break
            case .cancelled: stopRecording()
            case .outputs(let values):
                for value in values { add(value) }
                stopRecording()
            }
            return nil
        }
    }
    func stopRecording() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil; recording = false; recorder.reset()
    }

    var body: some View {
        LabeledContent(title) {
            FlowRow {
                ForEach(Array(outputs.enumerated()), id: \.offset) { i, o in
                    HStack(spacing: 3) {
                        Text(extras.title(o, family)).font(.callout)
                        Button { outputs.remove(at: i) } label: { Image(systemName: "xmark.circle.fill") }
                            .buttonStyle(.borderless).foregroundStyle(.secondary).accessibilityLabel("Remove \(o.title(family))")
                    }
                    .padding(.horizontal, 7).padding(.vertical, 3)
                    .background(Capsule().fill(Color.accentColor.opacity(0.15)))
                }
                Menu(outputs.isEmpty ? "Choose" : "Add") { OutputMenu(family: family, layers: layers, heldOnly: toggled) { o in add(o) } }
                    .fixedSize()
                Button(recording ? "Press a key or click… (Esc cancels)" : "Record…") { recording ? stopRecording() : record() }
                    .help("Press a key, or click or scroll the mouse inside this window, to add it. Escape cancels. Choose Escape from the Key menu when you want to map it.")
                    .foregroundStyle(recording ? Color.accentColor : Color.primary)
            }
        }
        .onDisappear { stopRecording() }
    }
}

struct OutputMenu: View {
    let family: Controllers.Family?
    let layers: [String]
    var heldOnly = false
    let pick: (PadProfiles.Output) -> Void
    @Environment(\.padExtras) var extras

    var body: some View {
        let keys = PadProfiles.keys
        Menu("Key") {
            Menu("Modifiers") { ForEach(keys.filter { [59, 62, 58, 61, 55, 54, 56, 60, 63, 57].contains($0.code) }) { k in Button(k.title) { pick(.key(k.code)) } } }
            Menu("Letters") { ForEach(keys.filter { $0.title.count == 1 && $0.title.first!.isLetter }) { k in Button(k.title) { pick(.key(k.code)) } } }
            Menu("Numbers") { ForEach(keys.filter { $0.title.count == 1 && $0.title.first!.isNumber }) { k in Button(k.title) { pick(.key(k.code)) } } }
            Menu("Function keys") { ForEach(keys.filter { $0.title.hasPrefix("F") && $0.title.count <= 3 && $0.title.dropFirst().allSatisfy(\.isNumber) }) { k in Button(k.title) { pick(.key(k.code)) } } }
            Menu("Keypad") { ForEach(keys.filter { $0.title.hasPrefix("Keypad") }) { k in Button(k.title) { pick(.key(k.code)) } } }
            Divider()
            ForEach(keys.filter { k in
                ![59, 62, 58, 61, 55, 54, 56, 60, 63, 57].contains(k.code) && !(k.title.count == 1 && (k.title.first!.isLetter || k.title.first!.isNumber))
                && !(k.title.hasPrefix("F") && k.title.count <= 3 && k.title.dropFirst().allSatisfy(\.isNumber)) && !k.title.hasPrefix("Keypad")
            }) { k in Button(k.title) { pick(.key(k.code)) } }
        }
        if !heldOnly {
        Menu("Toggle Held Key") {
            ForEach(keys) { k in Button(k.title) { pick(.keyToggle(k.code)) } }
        }
        Menu("Toggle Held Mouse Button") {
            ForEach(PadProfiles.MouseButton.allCases, id: \.self) { m in Button(m.title) { pick(.mouseToggle(m)) } }
        }
        }
        Menu("Mouse") {
            ForEach(PadProfiles.MouseButton.allCases, id: \.self) { m in Button(m.title) { pick(.mouse(m)) } }
            if !heldOnly {
                Button("Scroll up") { pick(.wheel(up: true)) }
                Button("Scroll down") { pick(.wheel(up: false)) }
                Button("Scroll left") { pick(.hwheel(right: false)) }
                Button("Scroll right") { pick(.hwheel(right: true)) }
            }
        }
        Menu("Controller") {
            ForEach(PadProfiles.Input.padButtons, id: \.self) { i in Button(i.title(family)) { pick(.pad(i)) } }
            Divider()
            Button(PadProfiles.Input.lt.title(family)) { pick(.trigger(right: false)) }
            Button(PadProfiles.Input.rt.title(family)) { pick(.trigger(right: true)) }
        }
        if !heldOnly {
        Menu("Gyro") {
            Button("Gyro on while held") { pick(.gyroOn) }
            Button("Gyro off while held") { pick(.gyroOff) }
            Button("Gyro on/off") { pick(.gyroToggle) }
            Divider()
            Button("Calibrate the gyro") { pick(.calibrate) }
        }
        Button("Rumble") { pick(.rumble) }
        if !extras.macros.isEmpty {
            Menu("Macro") { ForEach(extras.macros, id: \.0) { m in Button(m.1) { pick(.macro(m.0)) } } }
        }
        if !extras.menus.isEmpty {
            Menu("On-screen menu") { ForEach(extras.menus, id: \.0) { m in Button(m.1) { pick(.menu(m.0)) } } }
        }
        Button("On-screen keyboard") { pick(.keyboard) }
        Menu("3D Overlay") {
            Button("Show/hide the overlay") { pick(.overlayShowHide) }
                .help("Each press hides the 3D overlay or shows it again, over games, in streams and in its own window.")
            Divider()
            Button("Mappings while held") { pick(.overlayMappingsHold) }
                .help("Writes what each button does on the overlay's controller while this is held. If the overlay is hidden, it shows while the mappings do.")
            Button("Mappings on/off") { pick(.overlayMappingsToggle) }
                .help("Each press writes what each button does on the overlay's controller, or takes it away.")
            Divider()
            Button("Next style") { pick(.overlayNextStyle) }
                .help("Switches to the next style saved in 3D Overlay.")
            Button("Recentre") { pick(.overlayRecenter) }
                .help("The way you hold the controller now becomes level and facing the front on the overlay.")
        }
        Button("Recenter head motion") { pick(.recenterHead) }
        Button("Precise head motion while held") { pick(.headPrecision) }
        Menu("Routine") {
            if extras.routines.isEmpty {
                Text("No routines yet: make one in Controls → Routines")
            }
            ForEach(extras.routines, id: \.0) { r in
                Button(r.1) { pick(.routine(r.0)) }
                    .help("Each press starts “\(r.1)”, or stops it while it runs. Escape stops it too.")
            }
        }
        if !layers.isEmpty {
            Menu("Layer") {
                ForEach(layers, id: \.self) { n in
                    Button("\(n) while held") { pick(.layerHold(n)) }
                    Button("\(n) on/off") { pick(.layerToggle(n)) }
                }
                Divider()
                Button("Back to the base layer") { pick(.layersOff) }
                    .help("Turns off every layer that's toggled on, however many deep, so you're back on the base layer.")
            }
        }
        }
        Divider()
        Button("Nothing") { pick(.nothing) }
    }
}

/// Lays out its children left to right, wrapping onto new lines.
struct FlowRow: Layout {
    var spacing: CGFloat = 6
    func sizeThatFits(proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) -> CGSize {
        let width = proposal.width ?? 400
        var x: CGFloat = 0, y: CGFloat = 0, line: CGFloat = 0, widest: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > 0 && x + size.width > width { x = 0; y += line + spacing; line = 0 }
            x += size.width + spacing; line = max(line, size.height); widest = max(widest, x)
        }
        return CGSize(width: min(widest, width), height: y + line)
    }
    func placeSubviews(in bounds: CGRect, proposal: ProposedViewSize, subviews: Subviews, cache: inout ()) {
        var x = bounds.minX, y = bounds.minY, line: CGFloat = 0
        for s in subviews {
            let size = s.sizeThatFits(.unspecified)
            if x > bounds.minX && x + size.width > bounds.maxX { x = bounds.minX; y += line + spacing; line = 0 }
            s.place(at: CGPoint(x: x, y: y), proposal: ProposedViewSize(size))
            x += size.width + spacing; line = max(line, size.height)
        }
    }
}


/// Paddles, touchpad and the like: buttons that don't fit the picture.
struct ExtraButtons: View {
    @ObservedObject var tester: PadTester
    let family: Controllers.Family?
    @Binding var selection: ControllerProfileEditor.Part
    let mapped: (PadProfiles.Input) -> Bool

    var body: some View {
        FlowRow(spacing: 6) {
            ForEach(family == .valve ? [PadProfiles.Input.paddle1, .paddle2, .touchpad, .rs]
                    : family == .steam2026 ? [PadProfiles.Input.paddle2, .paddle4, .paddle1, .paddle3, .touchpad, .rpclick, .misc, .lgrip, .rgrip, .lstouch, .rstouch]
                    : [PadProfiles.Input.paddle1, .paddle2, .paddle3, .paddle4, .touchpad, .misc], id: \.self) { i in
                Button { selection = .input(i) } label: {
                    Text(i.title(family)).font(.caption)
                        .padding(.horizontal, 6).padding(.vertical, 3)
                        .background(RoundedRectangle(cornerRadius: 5).fill(tester.pressed.contains(i) ? Color.accentColor.opacity(0.6) : mapped(i) ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.12)))
                        .overlay(RoundedRectangle(cornerRadius: 5).stroke(selection == .input(i) ? Color.accentColor : .clear, lineWidth: 2))
                }.buttonStyle(.plain)
            }
            Button { selection = .triggers } label: { Text("Trigger pull").font(.caption) }.buttonStyle(.link)
            ForEach([("Touchpad", ControllerProfileEditor.Part.touchpad), ("Tilt", .tilt), ("Macros", .macros), ("Sequences", .sequences),
                     ("On-screen menus", .menus)], id: \.0) { t, part in
                Button { selection = part } label: { Text(t).font(.caption).fontWeight(selection == part ? .bold : .regular) }.buttonStyle(.link)
            }
        }
    }
}


enum CurvePreset: String, CaseIterable {
    case quick, straight, smooth, precise, custom
    var title: String { switch self { case .quick: "Quick off the centre"; case .straight: "Straight"; case .smooth: "Smooth"; case .precise: "Precise"; case .custom: "Custom" } }
    var value: Double? { switch self { case .quick: 0.7; case .straight: 1; case .smooth: 1.5; case .precise: 2.5; case .custom: nil } }
    static func of(_ v: Double) -> CurvePreset { allCases.first { $0.value.map { abs($0 - v) < 0.01 } ?? false } ?? .custom }
}

/// Output speed against how far the stick is pushed (with the dead zone and edge speed-up).
struct CurveGraph: View {
    let power: Double, deadzone: Double, boost: Double
    var body: some View {
        Canvas { ctx, size in
            let w = size.width, h = size.height, top = 1 + boost
            var grid = Path()
            for f in [0.25, 0.5, 0.75] { grid.move(to: CGPoint(x: w * f, y: 0)); grid.addLine(to: CGPoint(x: w * f, y: h)) }
            ctx.stroke(grid, with: .color(.secondary.opacity(0.15)), lineWidth: 0.5)
            var curve = Path()
            for i in 0...100 {
                let x = Double(i) / 100
                let r = x <= deadzone ? 0 : (x - deadzone) / (1 - deadzone)
                let y = pow(r, power) / top
                let p = CGPoint(x: x * w, y: h - y * h)
                if i == 0 { curve.move(to: p) } else { curve.addLine(to: p) }
            }
            ctx.stroke(curve, with: .color(.accentColor), lineWidth: 2)
            if boost > 0 {
                var b = Path(); b.move(to: CGPoint(x: w, y: h - h / top)); b.addLine(to: CGPoint(x: w, y: 0))
                ctx.stroke(b, with: .color(.accentColor.opacity(0.6)), style: StrokeStyle(lineWidth: 2, dash: [3, 3]))
            }
        }
        .background(RoundedRectangle(cornerRadius: 6).fill(Color.primary.opacity(0.04)))
        .accessibilityLabel("Speed curve")
    }
}


// MARK: - Devices combined with the controller

/// The controller and the profile's other devices; pick one to show it, or add one that's connected.
struct DeviceStrip: View {
    var mainTitle = "Controller"
    @Binding var devices: [PadProfiles.Device]
    @Binding var hasHead: Bool
    @Binding var shown: String?
    @Binding var selection: ControllerProfileEditor.Part
    /// The device chips (shown once the profile has a device) or the Add Device menu (in the layer tools).
    enum Piece { case chips, addMenu }
    var part: Piece = .chips
    @ObservedObject var hid = HIDDevices.shared

    var addable: [HIDDevices.Info] { hid.connected.filter { i in !devices.contains { i.matches($0) } } }

    func chip(_ title: String, symbol: String, on: Bool, connected: Bool = true, action: @escaping () -> Void) -> some View {
        Button(action: action) {
            Label(title, systemImage: symbol).font(.callout).lineLimit(1)
                .padding(.horizontal, 9).padding(.vertical, 4)
                .background(Capsule().fill(on ? Color.accentColor.opacity(0.25) : Color.secondary.opacity(0.12)))
                .overlay(Capsule().stroke(on ? Color.accentColor : .clear, lineWidth: 1.5))
                .opacity(connected ? 1 : 0.6)
        }
        .buttonStyle(.plain)
    }

    var body: some View {
        Group {
            if part == .chips { chipRow } else { addMenu }
        }
        .onAppear { hid.start() }
    }

    var chipRow: some View {
        FlowRow(spacing: 6) {
            chip(mainTitle, symbol: "gamecontroller", on: shown == nil && selection != .headMotion) { shown = nil; selection = .input(.a) }
            ForEach(devices) { d in
                let connected = hid.connected.contains { $0.matches(d) }
                chip(d.name, symbol: d.isGamepad ? "gamecontroller" : "dial.medium", on: shown == d.id, connected: connected) {
                    shown = d.id; selection = .deviceInput(d.id, "b0")
                }
                .help(connected ? d.productName : "\(d.productName) — not connected")
            }
            if hasHead {
                chip("AirPods / Headphones", symbol: "airpodspro", on: selection == .headMotion) {
                    shown = nil; selection = .headMotion
                }
            }
        }
    }

    @ViewBuilder var addMenu: some View {
        if devices.count < 4 || !hasHead {
            Menu {
                if !hasHead {
                    Button("AirPods / Headphones (experimental)") { hasHead = true }
                    Divider()
                }
                if addable.isEmpty { Text("Connect a joystick, throttle, pedals, wheel or another controller") }
                ForEach(devices.count < 4 ? addable : []) { i in
                    Button(i.name + (i.nth > 0 ? " (\(i.nth + 1))" : "")) {
                        var d = i.device
                        let same = devices.filter { $0.productName == d.productName }.count
                        if same > 0 { d.name += " \(same + 1)" }
                        devices.append(d); shown = d.id; selection = .deviceInput(d.id, "b0")
                    }
                }
            } label: { Label("Add Device", systemImage: "cable.connector.horizontal") }
            .menuStyle(.borderlessButton).menuIndicator(.hidden).labelStyle(.iconOnly).fixedSize()
            .help("Add Device\nCombine a joystick, throttle, pedals, a wheel, a button box or another controller with this profile")
        }
    }
}

/// One of the profile's devices: its buttons, hat and axes, lit up as you use them. Pressing or moving something
/// on the device selects it.
struct DevicePanel: View {
    @Binding var device: PadProfiles.Device
    @ObservedObject var tester: PadTester
    let family: Controllers.Family?
    @Binding var selection: ControllerProfileEditor.Part
    let mapped: (String) -> Bool
    let label: (String) -> String?
    let remove: () -> Void
    @ObservedObject var hid = HIDDevices.shared
    @State private var confirmRemove = false

    var connected: Bool { hid.connected.contains { $0.matches(device) } }

    func chip(_ k: String) -> some View {
        let held = tester.deviceHeld.contains(device.id + "." + k)
        let isSel = selection == .deviceInput(device.id, k)
        return Button { selection = .deviceInput(device.id, k) } label: {
            VStack(spacing: 1) {
                Text(device.inputTitle(k, family: family)).font(.caption).lineLimit(1)
                if let l = label(k), l != "—" { Text(l).font(.system(size: 9, weight: .medium)).foregroundStyle(Color.accentColor) }
            }
            .padding(.horizontal, 7).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6).fill(held ? Color.accentColor.opacity(0.6) : mapped(k) ? Color.accentColor.opacity(0.2) : Color.secondary.opacity(0.12)))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(isSel ? Color.accentColor : .clear, lineWidth: 2))
        }
        .buttonStyle(.plain)
    }

    func axisRow(_ n: Int) -> some View {
        let v = tester.deviceAxes[device.id + "." + String(n)] ?? 0
        let a = device.axis(n)
        let isSel = selection == .deviceAxis(device.id, n)
        let what: String = {
            switch a.mode {
            case .off: return mapped("a\(n)p") || mapped("a\(n)n") ? "Buttons" : (device.isGamepad && device.joined == true ? "As the controller's" : "As it is")
            case .stick: return (a.target ?? .lx).title(family)
            case .mouse: return a.vertical == true ? "Mouse up and down" : "Mouse left and right"
            }
        }()
        return Button { selection = .deviceAxis(device.id, n) } label: {
            HStack(spacing: 8) {
                Text(device.axisTitle(n, family: family)).font(.callout).frame(width: 120, alignment: .leading).lineLimit(1)
                GeometryReader { g in
                    ZStack(alignment: .leading) {
                        Capsule().fill(Color.secondary.opacity(0.15))
                        Capsule().fill(Color.accentColor).frame(width: 4).offset(x: (CGFloat(v) + 1) / 2 * (g.size.width - 4))
                    }
                }
                .frame(height: 8)
                Text(what).font(.caption).foregroundStyle(.secondary).frame(width: 130, alignment: .trailing).lineLimit(1)
            }
            .padding(.horizontal, 8).padding(.vertical, 5)
            .background(RoundedRectangle(cornerRadius: 6).fill(isSel ? Color.accentColor.opacity(0.15) : Color.clear))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
    }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 10) {
                HStack {
                    TextField("Name", text: $device.name).textFieldStyle(.roundedBorder).frame(maxWidth: 220)
                    Text(connected ? device.productName : "\(device.productName) · not connected").font(.caption).foregroundStyle(.secondary).lineLimit(1)
                    Spacer()
                    Button("Remove", role: .destructive) { confirmRemove = true }
                }
                if device.isGamepad {
                    Toggle("Part of the main controller", isOn: Binding(get: { device.joined == true }, set: { device.joined = $0 ? true : nil }))
                    Text(device.joined == true
                         ? "Buttons and sticks you don't set here do what the main controller's do, and games see one controller — for two halves held in each hand, or two controllers for one player."
                         : "Only what you set here changes; games still see this controller on its own.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Text("Buttons").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                FlowRow(spacing: 5) { ForEach(0..<device.buttons, id: \.self) { n in chip("b\(n)") } }
                if device.hat {
                    Text("Hat").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    FlowRow(spacing: 5) { ForEach(PadProfiles.Device.hatKeys, id: \.self) { k in chip(k) } }
                }
                if device.axisCount > 0 {
                    Text(device.isGamepad ? "Sticks and triggers" : "Axes").font(.caption.weight(.semibold)).foregroundStyle(.secondary)
                    VStack(spacing: 0) { ForEach(0..<device.axisCount, id: \.self) { n in axisRow(n) } }
                }
                Text(connected ? "Press a button or move an axis on the device to select it." : "Connect it to test it and select things by pressing them.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(4)
        }
        .onChange(of: tester.lastDeviceInput) { _, i in
            guard let i, i.device == device.id else { return }
            if i.key.hasPrefix("axis"), let n = Int(i.key.dropFirst(4)) { selection = .deviceAxis(device.id, n) }
            else { selection = .deviceInput(device.id, i.key) }
        }
        .confirmationDialog("Remove \(device.name) from this profile?", isPresented: $confirmRemove) {
            Button("Remove", role: .destructive, action: remove)
        } message: { Text("What its buttons and axes were set to is removed too.") }
    }
}

/// "Record": the next key pressed in this window (a modifier key on its own counts too) becomes the choice.
/// Escape cancels. The same capture the button outputs use, for places that hold a single key.
struct KeyRecordButton: View {
    let set: (Int) -> Void
    @State private var monitor: Any?
    var body: some View {
        Button(monitor == nil ? "Record" : "Press a key…") { monitor == nil ? start() : stop() }
            .controlSize(.small)
            .foregroundStyle(monitor == nil ? Color.primary : Color.accentColor)
            .help("Press the key you want instead of finding it in the list. Escape cancels.")
            .onDisappear(perform: stop)
    }
    func start() {
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged]) { e in
            // Keys the controller's live mapping types are Nokcandu's own events, not the user's choice.
            if let cg = e.cgEvent, PadEventSource.isOwn(cg, processID: getpid()) { return e }
            let k = Int(e.keyCode)
            if e.type == .keyDown {
                if k != 53 { set(k) }   // Escape cancels
                stop(); return nil
            }
            // A modifier counts when it goes down on its own.
            let down: Bool
            switch k {
            case 56, 60: down = e.modifierFlags.contains(.shift)
            case 59, 62: down = e.modifierFlags.contains(.control)
            case 58, 61: down = e.modifierFlags.contains(.option)
            case 55, 54: down = e.modifierFlags.contains(.command)
            case 57: down = true
            default: return e
            }
            if down { set(k); stop(); return nil }
            return e
        }
    }
    func stop() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
    }
}


/// The steering wheel as the controller is turned now (the profile mapping it), with the straight range and full lock.
struct WheelLiveBar: View {
    var body: some View {
        TimelineView(.animation(minimumInterval: 1.0 / 30)) { _ in
            if let w = DesktopPad.shared.wheelState(), let image = WheelBarImage.draw(angle: w.angle, lock: w.lock, dead: w.dead, highlight: .controlAccentColor) {
                VStack(alignment: .leading, spacing: 4) {
                    Image(decorative: image, scale: 2).resizable().frame(height: 28)
                    Text(String(format: "%+.0f° of ±%.0f°", w.angle, w.lock)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                }
            } else {
                Text("Turn the controller to see the wheel here while this profile is mapping it.").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}


// MARK: - DualSense adaptive triggers

extension ControllerProfileEditor {
    /// The profile's adaptive triggers, or this layer's own (a layer starts from the profile's when first changed).
    private var adaptiveBinding: Binding<PadAdaptiveTriggers> {
        Binding(get: { (layerIndex > 0 ? profile.layers[layerIndex].adaptiveTriggers : nil) ?? profile.adaptiveTriggers ?? PadAdaptiveTriggers() },
                set: { v in
                    if layerIndex > 0 { profile.layers[layerIndex].adaptiveTriggers = v }
                    else { profile.adaptiveTriggers = v.isOff ? nil : v }
                })
    }

    @ViewBuilder var adaptiveTriggerSections: some View {
        let t = adaptiveBinding
        Section {
            adaptiveTriggerEditor("L2", Binding(get: { t.wrappedValue.left }, set: { t.wrappedValue.left = $0 }))
        } header: {
            InspectorTitle(title: "Adaptive Triggers", subtitle: "DualSense and DualSense Edge", symbol: "l2.button.roundedtop.horizontal")
        } footer: {
            VStack(alignment: .leading, spacing: 4) {
                Text("How L2 and R2 feel while this profile\(layerIndex > 0 ? "'s \(layerName) layer is on" : " is in use"), in games and on the Mac. A game that sets its own effects (through DSX, or a stream's host) takes over while it does.")
                if layerIndex > 0 {
                    if profile.layers[layerIndex].adaptiveTriggers != nil {
                        Button("Use the Profile's Triggers in This Layer") { profile.layers[layerIndex].adaptiveTriggers = nil }.buttonStyle(.link)
                    } else {
                        Text("This layer uses the profile's triggers; changing them here gives it its own.")
                    }
                }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
        Section {
            adaptiveTriggerEditor("R2", Binding(get: { t.wrappedValue.right }, set: { t.wrappedValue.right = $0 }))
        }
    }

    @ViewBuilder func adaptiveTriggerEditor(_ name: String, _ t: Binding<PadAdaptiveTrigger>) -> some View {
        Picker(name, selection: Binding(get: { t.wrappedValue.mode }, set: { t.wrappedValue.mode = $0 })) {
            ForEach(PadAdaptiveTrigger.Mode.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        let m = t.wrappedValue.mode
        if m.usesStart {
            slider(m == .wall ? "Wall starts at" : "Starts at", Binding(get: { t.wrappedValue.start }, set: { t.wrappedValue.start = $0 }), 0...0.9, "%.0f%%", scale: 100,
                   info: "How far along the pull the effect begins (0% released).")
        }
        if m.usesEnd {
            slider("Gives way at", Binding(get: { t.wrappedValue.end }, set: { t.wrappedValue.end = $0 }), 0.1...1, "%.0f%%", scale: 100,
                   info: "Where the wall breaks and the trigger goes on freely, like a gun's trigger.")
        }
        if m.usesStrength {
            slider(m.usesFrequency ? "Strength" : "Resistance", Binding(get: { t.wrappedValue.strength }, set: { t.wrappedValue.strength = $0 }), 0.05...1, "%.0f%%", scale: 100)
        }
        if m.usesFrequency {
            slider("Speed", Binding(get: { t.wrappedValue.frequency }, set: { t.wrappedValue.frequency = $0 }), 0.01...1, "%.0f%%", scale: 100,
                   info: m == .gallop ? "Slow, rhythmic pulses." : m == .machineGun ? "A fast rattle." : "How fast it vibrates.")
        }
        if m == .zones {
            DisclosureGroup("Resistance in each zone") {
                ForEach(0..<10, id: \.self) { z in
                    slider("Zone \(z + 1)\(z == 0 ? " (released)" : z == 9 ? " (fully pulled)" : "")",
                           Binding(get: { t.wrappedValue.zones.indices.contains(z) ? t.wrappedValue.zones[z] : 0 },
                                   set: { v in var x = t.wrappedValue; while x.zones.count < 10 { x.zones.append(0) }; x.zones[z] = v; t.wrappedValue = x }),
                           0...1, "%.0f%%", scale: 100)
                }
            }
        }
    }
}

/// The divider between the picture and its settings, dragged to change the split (double-click: back to automatic).
/// Its grip is wider than the line it draws.
struct PaneSplitHandle: View {
    /// The drag so far, in points (positive to the right).
    let drag: (CGFloat) -> Void
    let end: () -> Void
    let reset: () -> Void
    @State private var hovering = false

    var body: some View {
        Divider()
            .overlay {
                Color.clear.frame(width: 9).contentShape(Rectangle())
                    .onHover { inside in
                        guard inside != hovering else { return }
                        hovering = inside
                        if inside { NSCursor.resizeLeftRight.push() } else { NSCursor.pop() }
                    }
                    .gesture(DragGesture(minimumDistance: 1, coordinateSpace: .global)
                        .onChanged { drag($0.translation.width) }
                        .onEnded { _ in end() })
                    .onTapGesture(count: 2) { reset() }
            }
            .onDisappear { if hovering { NSCursor.pop(); hovering = false } }
            .help("Drag to resize the mapping settings. Double-click for the automatic width.")
            .accessibilityLabel("Resize mapping settings")
    }
}

/// The profile page's top area (its actions, the editor's title and view controls) as one band with its own tint
/// and an edge with a soft shadow along its bottom, so the picture and the settings beside or over it hang from a
/// visible edge instead of floating in one flat background.
struct HeaderBand: ViewModifier {
    /// Draws the bottom edge and its shadow (the band's last piece); pieces above it only share the tint.
    var edge = false
    static let tint = Color.primary.opacity(0.055)

    func body(content: Content) -> some View {
        content
            .frame(maxWidth: .infinity, alignment: .leading)
            .background(Self.tint)
            .overlay(alignment: .bottom) {
                if edge {
                    VStack(spacing: 0) {
                        Divider()
                        LinearGradient(colors: [.black.opacity(0.16), .black.opacity(0)], startPoint: .top, endPoint: .bottom)
                            .frame(height: 6)
                    }
                    .offset(y: 6).allowsHitTesting(false).accessibilityHidden(true)
                }
            }
            .zIndex(edge ? 2 : 0)
    }
}

extension View {
    func headerBand(edge: Bool = false) -> some View { modifier(HeaderBand(edge: edge)) }
}
