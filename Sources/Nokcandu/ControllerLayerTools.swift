import SwiftUI
import AppKit
import NokcanduCore

// Layer colours, layer tabs, assigning by pressing, and copying settings between layers.

extension ControllerProfileEditor {
    // MARK: Colours

    /// Colours for layers that haven't been given one, by position: Base blue, then distinct hues.
    static let layerPalette = ["#3478F6", "#FF8C1A", "#34C759", "#AF52DE", "#FF375F", "#30B0C7", "#FFCC00", "#A2845E"]

    /// A layer's colour as set: its own (also the controller's light) or the palette's for its position. Shapes are
    /// drawn in it as it is (a black layer's outlines and pressed buttons are black); text in it uses `.layerText`
    /// and outlines `layerStroke`, which keep them readable in either appearance.
    func layerColor(_ i: Int) -> Color {
        let rgb = layerRGB(i)
        return Color(.sRGB, red: rgb.r, green: rgb.g, blue: rgb.b)
    }
    private func layerRGB(_ i: Int) -> LayerInk.RGB {
        let hex = profile.layers.indices.contains(i) ? profile.layers[i].color : nil
        let rgb = PadFeedback.rgb(hex ?? Self.layerPalette[i % Self.layerPalette.count]) ?? (0.2, 0.47, 0.96)
        return (Double(rgb.0), Double(rgb.1), Double(rgb.2))
    }
    func indexOfLayer(named name: String) -> Int? {
        profile.layers.indices.first { $0 > 0 && profile.layers[$0].name.caseInsensitiveCompare(name) == .orderedSame }
    }
    /// The layer a button switches to (hold or toggle), if it does.
    func switchTarget(_ b: PadProfiles.Binding?) -> Int? {
        guard let b else { return nil }
        for o in b.press + b.tap + b.hold + b.double + b.togetherOutputs {
            switch o {
            case .layerHold(let n), .layerToggle(let n): if let i = indexOfLayer(named: n) { return i }
            case .layersOff: return 0
            default: break
            }
        }
        return nil
    }

    /// What the layer being edited changes compared with the base layer (for the dots on the picture).
    func changedInLayer(_ i: PadProfiles.Input) -> Bool { layerIndex > 0 && profile.layers[layerIndex][i] != nil }
    func stickChangedInLayer(_ s: Int) -> Bool {
        guard layerIndex > 0 else { return false }
        let l = profile.layers[layerIndex]
        let own = (s == 0 ? l.leftStick : l.rightStick) != nil
        let pad = inputSource == .steamUSB && s == 1 && family != .steam2026 && l.steamRightTrackpad != nil
        return own || pad || PadProfiles.Input.stickDirections(s).contains { l[$0] != nil }
    }

    /// A layer (not Base) uses the base layer's setting for this stick: nothing of its own here or underneath.
    func stickInheritedFromBase(_ s: Int) -> Bool {
        guard layerIndex > 0, !stickChangedInLayer(s), layerStick(s) == nil else { return false }
        return stickLabel(s) != nil
    }

    // MARK: Layer tabs

    /// The layers as a segmented bar, each with its colour as a dot (AppKit's segmented control can't show colours).
    /// It hugs its names instead of stretching across the pane, and the selected layer is a raised segment rather
    /// than a full-width block of its colour.
    var layerTabs: some View {
        HStack(spacing: 2) {
            ForEach(profile.layers.indices, id: \.self) { i in
                let on = i == layerIndex
                Button { layerIndex = i } label: {
                    HStack(spacing: 6) {
                        Circle().fill(layerColor(i)).frame(width: 8, height: 8)
                            .overlay(Circle().stroke(Color.primary.opacity(0.25), lineWidth: 0.5))
                            .overlay(Circle().stroke(layerColor(i).layerEdge, lineWidth: 1))
                        // Always as wide as its semibold (selected) form: otherwise the bar's width changes with
                        // the layer shown, which could wrap the tools onto a second row and move the picture down.
                        let name = i == 0 ? "Base" : profile.layers[i].name
                        Text(name).lineLimit(1).fontWeight(.semibold).hidden()
                            .overlay {
                                Text(name).lineLimit(1)
                                    .fontWeight(on ? .semibold : .regular)
                                    .foregroundStyle(on ? .primary : .secondary)
                            }
                    }
                    .padding(.horizontal, 10).padding(.vertical, 3)
                    // The layer being edited is underlined in its colour (an overlay: no change in size), so it
                    // reads at a glance even when most of the picture shows the base layer's colour.
                    .overlay(alignment: .bottom) {
                        if on {
                            Capsule().fill(layerColor(i)).overlay(Capsule().stroke(layerColor(i).layerEdge, lineWidth: 0.5))
                                .frame(height: 2.5).padding(.horizontal, 8).offset(y: 1)
                        }
                    }
                    .background {
                        if on {
                            RoundedRectangle(cornerRadius: 5, style: .continuous).fill(Self.raisedSegment)
                                .shadow(color: .black.opacity(0.18), radius: 0.8, y: 0.5)
                        }
                    }
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(i == 0 ? "The base layer" : "Edit the \(profile.layers[i].name) layer")
                .accessibilityAddTraits(on ? .isSelected : [])
            }
        }
        .padding(2)
        .background(RoundedRectangle(cornerRadius: 7, style: .continuous).fill(Color.primary.opacity(0.07)))
        .fixedSize()
    }
    /// The selected segment, as macOS draws one: white in Light Mode, a lighter grey in Dark Mode.
    static let raisedSegment = Color(nsColor: NSColor(name: nil) { a in
        a.bestMatch(from: [.darkAqua, .aqua]) == .darkAqua ? NSColor(white: 0.38, alpha: 1) : .white
    })

    /// Below the picture in a layer other than Base: what its two colours mean. Mappings set in this layer are in
    /// its colour (with a dot); the ones it inherits keep the base layer's colour. Below the picture, so it never
    /// moves the controller when switching layers.
    func layerColourKey(own: Int, inherited: Int) -> some View {
        func swatch(_ i: Int) -> some View {
            Circle().fill(layerColor(i)).frame(width: 8, height: 8)
                .overlay(Circle().stroke(Color.primary.opacity(0.25), lineWidth: 0.5))
                .overlay(Circle().stroke(layerColor(i).layerEdge, lineWidth: 1))
        }
        return HStack(spacing: 14) {
            HStack(spacing: 5) {
                swatch(layerIndex)
                Text("Set in \(layerName)").foregroundStyle(layerColor(layerIndex).layerText).fontWeight(.semibold)
                Text("\(own)").foregroundStyle(.secondary).monospacedDigit()
            }
            HStack(spacing: 5) {
                swatch(0)
                Text("Inherited from Base").foregroundStyle(layerColor(0).layerText)
                Text("\(inherited)").foregroundStyle(.secondary).monospacedDigit()
            }
        }
        .font(.caption).lineLimit(1)
        .accessibilityElement(children: .combine)
        .help("In \(layerName), what this layer sets is shown in its colour and marked with a dot; what it inherits keeps the base layer's colour. Changing an inherited button gives \(layerName) its own setting; Base is unchanged.")
    }

    /// The colour of the layer being edited (it is also the controller's light on DualSense and DualShock 4).
    var layerColorPicker: some View {
        ColorPicker("Layer colour", selection: Binding(get: { layerColor(layerIndex) }, set: { profile.layers[layerIndex].color = Self.hex($0) }),
                    supportsOpacity: false)
            .labelsHidden()
            .help("Layer Colour\nThis layer's colour here, and the controller's light while it's on (DualSense, DualShock 4).")
    }

    // MARK: Assign by pressing (what an answer changes)

    /// A button gets the output as what it does in this layer. A stick direction: a key goes into the stick's
    /// Keys (switching a stick that isn't keys or directions to Keys); with four directions, or for a mouse
    /// button, it becomes that direction's binding. All through the layer-aware stick binding.
    func assignPressed(_ target: AssignByPressing.Target, _ output: PadProfiles.Output) {
        switch target {
        case .input(let i):
            profile.layers[layerIndex][i] = .as(output)
        case .stick(let s, let d):
            let st = stickBinding(s)
            var v = st.wrappedValue
            if case .key(let k) = output, v.mode != .directions {
                if v.mode != .keys { v.mode = .keys }
                if v.keys.count < 4 { v.keys = s == 0 ? [13, 1, 0, 2] : [126, 125, 123, 124] }
                v.keys[d] = k
                st.wrappedValue = v
            } else {
                if v.mode == .keys {
                    // Four directions start from the keys it had, as the Works as menu does.
                    for (dir, k) in zip(PadProfiles.Input.stickDirections(s), v.keys) where profile.layers[layerIndex][dir] == nil {
                        profile.layers[layerIndex][dir] = .as(.key(k))
                    }
                }
                if v.mode != .directions { v.mode = .directions; st.wrappedValue = v }
                profile.layers[layerIndex][PadProfiles.Input.stickDirections(s)[d]] = .as(output)
            }
        }
    }

    // MARK: Duplicate and copy

    func duplicateLayer() {
        guard profile.layers.count < 8 else { return }
        var copy = profile.layers[layerIndex]
        copy.id = UUID().uuidString
        let base = layerIndex == 0 ? "Base" : copy.name
        var n = "\(base) copy", k = 2
        while indexOfLayer(named: n) != nil { n = "\(base) copy \(k)"; k += 1 }
        copy.name = n
        copy.color = Self.layerPalette[profile.layers.count % Self.layerPalette.count]
        if layerIndex == 0 {
            // The base layer's own stick, gyro and pad settings are the profile's: give the copy them as its own.
            copy.leftStick = profile.leftStick; copy.rightStick = profile.rightStick; copy.gyro = profile.gyro
            copy.steamLeftTrackpad = profile.steamLeftTrackpad; copy.steamRightTrackpad = profile.steamRightTrackpad
        }
        profile.layers.append(copy)
        layerIndex = profile.layers.count - 1
    }

    /// Layers other than the one being edited, for "Copy from".
    var otherLayers: [Int] { profile.layers.indices.filter { $0 != layerIndex } }
    func layerTitle(_ i: Int) -> String { i == 0 ? "Base" : profile.layers[i].name }

    /// "Copy from ▸ layer" for one input: what it does there (own or inherited) becomes its setting here.
    func copyInputMenu(_ input: PadProfiles.Input) -> some View {
        Menu("Copy from") {
            ForEach(otherLayers, id: \.self) { l in
                Button(layerTitle(l)) { profile.layers[layerIndex][input] = profile.layers[l][input] ?? (l > 0 ? profile.layers[0][input] : nil) }
            }
        }
        .fixedSize()
        .help("Use what this does in another layer.")
    }

    /// "Copy from ▸ layer" for a stick: its settings and its four directions.
    func copyStickMenu(_ s: Int) -> some View {
        Menu("Copy from") {
            ForEach(otherLayers, id: \.self) { l in
                Button(layerTitle(l)) {
                    let src = l == 0 ? baseStick(s) : ((s == 0 ? profile.layers[l].leftStick : profile.layers[l].rightStick) ?? baseStick(s))
                    if layerIndex == 0 { if s == 0 { profile.leftStick = src } else { profile.rightStick = src } }
                    else if s == 0 { profile.layers[layerIndex].leftStick = src } else { profile.layers[layerIndex].rightStick = src }
                    for d in PadProfiles.Input.stickDirections(s) + [s == 0 ? .ls : .rs] {
                        profile.layers[layerIndex][d] = profile.layers[l][d] ?? (l > 0 ? profile.layers[0][d] : nil)
                    }
                }
            }
        }
        .fixedSize()
        .help("Use this stick's settings, directions and click from another layer.")
    }

    func copyGyroMenu() -> some View {
        Menu("Copy from") {
            ForEach(otherLayers, id: \.self) { l in
                Button(layerTitle(l)) {
                    let base = profile.gyro ?? merged.gyro
                    let src = l == 0 ? base : (profile.layers[l].gyro ?? base)
                    if layerIndex == 0 { profile.gyro = src } else { profile.layers[layerIndex].gyro = src }
                }
            }
        }
        .fixedSize()
        .help("Use the gyro settings from another layer.")
    }

    func copyPadMenu(_ side: Int) -> some View {
        Menu("Copy from") {
            ForEach(otherLayers, id: \.self) { l in
                Button(layerTitle(l)) {
                    let base = baseSteamPad(side)
                    let src = l == 0 ? base : ((side == 0 ? profile.layers[l].steamLeftTrackpad : profile.layers[l].steamRightTrackpad) ?? base)
                    if layerIndex == 0 { if side == 0 { profile.steamLeftTrackpad = src } else { profile.steamRightTrackpad = src } }
                    else if side == 0 { profile.layers[layerIndex].steamLeftTrackpad = src } else { profile.layers[layerIndex].steamRightTrackpad = src }
                    for d in PadProfiles.Input.padDirections(side) {
                        profile.layers[layerIndex][d] = profile.layers[l][d] ?? (l > 0 ? profile.layers[0][d] : nil)
                    }
                }
            }
        }
        .fixedSize()
        .help("Use this trackpad's settings and directions from another layer.")
    }
}

// MARK: Assign by pressing

/// While on: a controller button pressed in the editor is selected, and the next key or mouse button pressed
/// on the Mac becomes what it does in the layer being edited. Off, pressing buttons just tests them.
@MainActor final class AssignByPressing: ObservableObject {
    /// What is waiting for its key: a button, or one direction of a stick (0 up, 1 down, 2 left, 3 right).
    enum Target: Equatable { case input(PadProfiles.Input), stick(Int, direction: Int) }

    @Published var on = false { didSet { if !on { cancel() } } }
    @Published private(set) var waiting: Target?
    private var monitor: Any?
    private var lastPressed: Set<PadProfiles.Input> = []
    private var stickPushed: [Int?] = [nil, nil]
    private var assign: ((Target, PadProfiles.Output) -> Void)?

    /// The tester's pressed buttons changed.
    func pressedChanged(_ now: Set<PadProfiles.Input>, select: (PadProfiles.Input) -> Void,
                        assign: @escaping (Target, PadProfiles.Output) -> Void) {
        defer { lastPressed = now }
        guard on, let first = now.subtracting(lastPressed).sorted(by: { $0.rawValue < $1.rawValue }).first else { return }
        self.assign = assign
        select(first)
        start(.input(first))
    }

    /// The tester's stick positions changed (x right, y up, −1…1). A firm push in one direction, from near the
    /// middle, picks that direction; the stick has to come back towards the middle before it picks again.
    func sticksChanged(_ sticks: [CGPoint], sticksShown: Set<Int>, select: (Int) -> Void,
                       assign: @escaping (Target, PadProfiles.Output) -> Void) {
        for s in 0..<min(2, sticks.count) where sticksShown.contains(s) {
            let p = sticks[s], m = max(abs(p.x), abs(p.y))
            if m < 0.4 { stickPushed[s] = nil; continue }
            guard on, m > 0.7, stickPushed[s] == nil else { continue }
            let d = abs(p.y) >= abs(p.x) ? (p.y > 0 ? 0 : 1) : (p.x < 0 ? 2 : 3)
            stickPushed[s] = d
            self.assign = assign
            select(s)
            start(.stick(s, direction: d))
        }
    }

    private func start(_ t: Target) {
        waiting = t
        listen()
    }

    /// Assigns a left click (the mouse's left button also clicks around the editor, so it's a button here).
    func assignLeftClick() { finish(.mouse(.left)) }

    func cancel() {
        if let m = monitor { NSEvent.removeMonitor(m) }
        monitor = nil
        waiting = nil
    }

    private func finish(_ o: PadProfiles.Output) {
        if let w = waiting { assign?(w, o) }
        cancel()
    }

    private func listen() {
        if monitor != nil { return }
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .flagsChanged, .rightMouseDown, .otherMouseDown]) { [weak self] e in
            guard let self, self.waiting != nil else { return e }
            // The controller's own mapping is live while the editor is open: pressing X types its key (R).
            // Those are Nokcandu's own events, not the answer: swallow them and keep waiting.
            if let cg = e.cgEvent, PadEventSource.isOwn(cg, processID: getpid()) { return nil }
            switch e.type {
            case .keyDown:
                if e.keyCode == 53 { self.cancel() } else { self.finish(.key(Int(e.keyCode))) }   // Escape cancels
                return nil
            case .flagsChanged:
                let k = Int(e.keyCode)
                let down: Bool
                switch k {
                case 56, 60: down = e.modifierFlags.contains(.shift)
                case 59, 62: down = e.modifierFlags.contains(.control)
                case 58, 61: down = e.modifierFlags.contains(.option)
                case 55, 54: down = e.modifierFlags.contains(.command)
                case 57: down = true
                default: return e
                }
                if down { self.finish(.key(k)); return nil }
                return e
            case .rightMouseDown: self.finish(.mouse(.right)); return nil
            case .otherMouseDown:
                let b: PadProfiles.MouseButton = e.buttonNumber == 3 ? .back : e.buttonNumber == 4 ? .forward : .middle
                self.finish(.mouse(b)); return nil
            default: return e
            }
        }
    }
}

/// The switch above the picture, and what it's waiting for.
struct AssignBar: View {
    @ObservedObject var assign: AssignByPressing
    let title: (AssignByPressing.Target) -> String
    let tint: Color
    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            Toggle(isOn: $assign.on) {
                Label("Assign by pressing", systemImage: "hand.point.up.left")
            }
            .toggleStyle(.switch).controlSize(.small)
            .help("Press a button on the controller, then the key or mouse button it should be. Off: pressing buttons only tests them.")
            if assign.on {
                HStack(spacing: 8) {
                    if let w = assign.waiting {
                        Text("\(title(w)): press a key or mouse button…").font(.callout.weight(.medium)).foregroundStyle(tint.layerText)
                        Button("Left Click") { assign.assignLeftClick() }.controlSize(.small)
                        Button("Cancel") { assign.cancel() }.controlSize(.small)
                    } else {
                        Text("Press a button on the controller.").font(.callout).foregroundStyle(.secondary)
                    }
                }
                .padding(8)
                .frame(maxWidth: .infinity, alignment: .leading)
                .background(RoundedRectangle(cornerRadius: 8).fill(tint.opacity(0.12)))
            }
        }
    }
}

extension Color {
    /// The backing of a small unlit label on the controller pictures (sticks, touchpad regions): translucent black
    /// in Dark Mode, translucent white in Light Mode, so `layerText` (made readable for the window background) stays
    /// readable on it. A plain translucent black turned mid grey in Light Mode, under dark text.
    static let unlitLabelChip = Color(nsColor: NSColor(name: nil) { appearance in
        appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua ? NSColor(white: 0, alpha: 0.4) : NSColor(white: 1, alpha: 0.75)
    })

    /// This (layer) colour for text: lightened or darkened only as far as needed to read on the current appearance's
    /// background (`LayerInk.readable`), e.g. a black layer's mapping text is grey in Dark Mode.
    var layerText: Color { layerResolved { LayerInk.readable($0, dark: $1) } }
    /// The thin edge that keeps a shape in this colour visible where the colour alone wouldn't stand out from the
    /// background (`LayerInk.edge`); clear where it does.
    var layerEdge: Color { layerResolved { LayerInk.edge($0, dark: $1) } }

    private func layerResolved(_ make: @escaping (LayerInk.RGB, Bool) -> LayerInk.RGB?) -> Color {
        let base = NSColor(self)
        return Color(nsColor: NSColor(name: nil) { appearance in
            let dark = appearance.bestMatch(from: [.aqua, .darkAqua]) == .darkAqua
            var out = NSColor.clear
            appearance.performAsCurrentDrawingAppearance {
                guard let c = base.usingColorSpace(.sRGB),
                      let r = make((Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent)), dark) else { return }
                out = NSColor(srgbRed: r.r, green: r.g, blue: r.b, alpha: c.alphaComponent)
            }
            return out
        })
    }
    /// Black or white text for a solid fill of this colour, worked out in the appearance it's drawn in.
    var inkOnFill: Color {
        let fill = NSColor(self)
        return Color(nsColor: NSColor(name: nil) { appearance in
            var black = false
            appearance.performAsCurrentDrawingAppearance {
                if let c = fill.usingColorSpace(.sRGB) {
                    black = LayerInk.inkIsBlack(on: (Double(c.redComponent), Double(c.greenComponent), Double(c.blueComponent)))
                }
            }
            return black ? .black : .white
        })
    }
}

extension Shape {
    /// An outline in a layer colour as chosen, with its readable edge either side where the colour alone wouldn't
    /// show (a black layer's selection outline in Dark Mode). `edged: false` draws a plain stroke, for the
    /// unselected grey outlines that share the same call.
    func layerStroke(_ color: Color, lineWidth: CGFloat, edged: Bool = true) -> some View {
        ZStack {
            if edged { stroke(color.layerEdge, lineWidth: lineWidth + 2) }
            stroke(color, lineWidth: lineWidth)
        }
    }
}
