import SwiftUI
import GameController
import NokcanduCore
import NokcanduPadEngine

/// A drawn controller: click any button, a stick, the triggers or the gyro to set what it does. Buttons that do
/// something else are tinted and show it; pressed buttons light up while testing.
struct ControllerPicture: View {
    let family: Controllers.Family?
    @Binding var selection: ControllerProfileEditor.Part
    @ObservedObject var tester: PadTester
    var pressed: Set<PadProfiles.Input> { tester.pressed }
    var sticks: [CGPoint] { tester.sticks }
    let mapped: (PadProfiles.Input) -> Bool
    let label: (PadProfiles.Input) -> String?
    /// What each stick does, when it isn't simply a stick ("Mouse", "WSAD"…).
    var stickLabel: (Int) -> String? = { _ in nil }
    /// Each stick's dead zone (0…1; nil: not shown): a ring inside the stick, and the dot dimmed while inside it.
    var stickDeadzone: (Int) -> Double? = { _ in nil }
    /// A Steam Controller trackpad's settings as they apply (left 0, right 1), for drawing its angle and edge.
    var steamPad: (Int) -> PadSteamTrackpadSettings? = { _ in nil }
    /// The colour of the layer being edited: highlights and labels use it, so each layer looks like itself.
    var tint: Color = .accentColor
    /// A button that switches layer shows the colour of the layer it switches to.
    var targetTint: (PadProfiles.Input) -> Color? = { _ in nil }
    /// A mapping the layer being edited inherits shows the colour of the layer it comes from (Base), so what is
    /// set in this layer stands out in its own colour. Selection outlines and change dots stay in `tint`.
    var inheritedTint: (PadProfiles.Input) -> Color? = { _ in nil }
    var stickInheritedTint: (Int) -> Color? = { _ in nil }
    /// The layer being edited changes this button / this stick (a dot marks it).
    var changed: (PadProfiles.Input) -> Bool = { _ in false }
    var stickChanged: (Int) -> Bool = { _ in false }
    /// Each control's mapping written beside it (the compact view). Off in the schematic view, whose labels
    /// stand in columns beside the picture instead.
    var captions = true
    /// A custom layout (GitHub issue 23): its image with each control's region over it, in place of the drawing.
    /// `family` is then its button style, for the names.
    var custom: LoadedControllerLayout? = nil
    /// Edit Layout: dragging a region of the custom layout (or the selected region's corner handle) gives its new
    /// box, as fractions of the image, and whether the drag just began (one undo step per drag). Nil: not editing.
    var layoutMove: ((ControllerLayout.Target, CGRect, Bool) -> Void)? = nil
    /// Where the drag moving or resizing a region began, and the box the region had then. Keyed on the drag's start
    /// point, so a drag that was cancelled (no `onEnded`) never leaks into the next one.
    @State var layoutDragStart: (at: CGPoint, rect: CGRect)?

    /// The colour a control's mapping is drawn in: the layer it switches to, else the layer it comes from.
    func mappingTint(_ i: PadProfiles.Input) -> Color { targetTint(i) ?? inheritedTint(i) ?? tint }
    func stickTint(_ s: Int) -> Color { stickInheritedTint(s) ?? tint }

    typealias I = PadProfiles.Input
    /// The drawn body's proportions (width ÷ height). Places are fractions of the body's box.
    static let aspect: CGFloat = 1.55
    /// The Steam Controller's trackpads, in points at the picture's full size.
    static let steamPadSize: CGFloat = 104

    var steamLayout: Bool { custom == nil && family == .valve }
    /// The Steam Controller (2026): d-pad and buttons on top, both sticks below them side by side, Steam and
    /// QAM between the sticks, View and Menu between the d-pad and buttons, square trackpads at the bottom
    /// (turned slightly inward), and L4/L5/R4/R5 on the grips.
    var steam2026Layout: Bool { custom == nil && family == .steam2026 }
    var psLayout: Bool { family == .playstation }
    /// Xbox and Nintendo: left stick high, d-pad low. PlayStation: d-pad high, both sticks low.
    /// Xbox, Switch Pro, DualShock/DualSense: the overlay's drawing of the controller, so the editor shows the same
    /// outline with every part in the same place.
    var picture: ControllerPictureLayout? { custom != nil || steamLayout || steam2026Layout ? nil : ControllerPictureLayout.of(family) }
    var dpadCenter: CGPoint { picture?.dpad?.centre ?? (psLayout ? CGPoint(x: 0.24, y: 0.36) : CGPoint(x: 0.37, y: 0.585)) }
    var stickPlaces: [CGPoint] {
        if let p = picture, p.sticks.count == 2 { return p.sticks }
        return steamLayout ? [Steam2015Outline.place(-0.442, -0.386), Steam2015Outline.place(1.117, 0.242)] : [psLayout ? CGPoint(x: 0.37, y: 0.585) : CGPoint(x: 0.24, y: 0.36), CGPoint(x: 0.63, y: 0.585)]
    }

    func place(_ i: I) -> CGPoint {
        if let p = picture, let at = p.place(i) { return at }
        // Steam Controller (2015): where the real controller has them (the overlay's outline, from PadSight).
        let d = dpadCenter, face = steamLayout ? Steam2015Outline.place(0.456, -0.358) : CGPoint(x: 0.76, y: 0.36)
        let dx: CGFloat = steamLayout ? 0.064 : 0.058, dy: CGFloat = steamLayout ? 0.092 : 0.09
        switch i {
        case .up: return CGPoint(x: d.x, y: d.y - dy)
        case .down: return CGPoint(x: d.x, y: d.y + dy)
        case .left: return CGPoint(x: d.x - dx, y: d.y)
        case .right: return CGPoint(x: d.x + dx, y: d.y)
        // Nintendo: A right, B bottom, X top, Y left. Others: Y top, A bottom, X left, B right.
        case .y: return family == .nintendo ? CGPoint(x: face.x - dx, y: face.y) : CGPoint(x: face.x, y: face.y - dy)
        case .a: return family == .nintendo ? CGPoint(x: face.x + dx, y: face.y) : CGPoint(x: face.x, y: face.y + dy)
        case .x: return family == .nintendo ? CGPoint(x: face.x, y: face.y - dy) : CGPoint(x: face.x - dx, y: face.y)
        case .b: return family == .nintendo ? CGPoint(x: face.x, y: face.y + dy) : CGPoint(x: face.x + dx, y: face.y)
        case .back: return steamLayout ? Steam2015Outline.place(-0.38, 0.33) : CGPoint(x: 0.42, y: 0.33)
        case .start: return steamLayout ? Steam2015Outline.place(0.38, 0.33) : CGPoint(x: 0.58, y: 0.33)
        case .guide: return steamLayout ? Steam2015Outline.place(0, 0.33) : CGPoint(x: 0.5, y: psLayout ? 0.47 : 0.19)
        case .paddle1: return steamLayout ? Steam2015Outline.place(1.55, -1.12) : CGPoint(x:0.79,y:0.86)
        case .paddle2: return steamLayout ? Steam2015Outline.place(-1.55, -1.12) : CGPoint(x:0.21,y:0.86)
        case .lb: return CGPoint(x: 0.22, y: -0.07)
        case .rb: return CGPoint(x: 0.78, y: -0.07)
        case .lt: return CGPoint(x: 0.22, y: -0.24)
        case .rt: return CGPoint(x: 0.78, y: -0.24)
        case .ltfull: return CGPoint(x: 0.1, y: -0.24)
        case .rtfull: return CGPoint(x: 0.9, y: -0.24)
        default: return CGPoint(x: -1, y: -1)
        }
    }
    var shown: [I] {
        if let custom { return custom.inputs }
        if steamLayout { return [.lt, .rt, .ltfull, .rtfull, .lb, .rb, .y, .a, .x, .b, .back, .start, .guide, .paddle1, .paddle2] }
        // The controller's own small buttons too (Share, Capture, Mute), where its drawing has them.
        let misc: [I] = picture?.place(.misc) != nil ? [.misc] : []
        return [.lt, .rt, .ltfull, .rtfull, .lb, .rb, .up, .down, .left, .right, .y, .a, .x, .b, .back, .start, .guide] + misc
    }

    var body: some View {
        if let custom { customDiagram(custom) } else if steam2026Layout { steam2026Diagram } else { legacyDiagram }
    }

    private var steam2026Diagram: some View {
        let buttons = Dictionary(uniqueKeysWithValues: Steam2026PictureGeometry.Control.allCases.compactMap { control -> (Steam2026PictureGeometry.Control, Steam2026ControllerDiagram.ButtonState)? in
            guard let input = I(rawValue: control.rawValue) else { return nil }
            return (control, .init(binding: label(input), mapped: mapped(input), pressed: pressed.contains(input), changed: changed(input), color: targetTint(input) ?? inheritedTint(input)))
        })
        let selected: Steam2026PictureGeometry.Part? = {
            switch selection {
            case .input(let i):
                if i == .ls || i == .rs { return .stick(i == .ls ? 0 : 1) }
                if i == .touchpad || i == .rpclick { return .trackpad(i == .touchpad ? 0 : 1) }
                return Steam2026PictureGeometry.Control(rawValue: i.rawValue).map { .button($0) }
            case .stick(let side): return .stick(side)
            case .steamPad(let side): return .trackpad(side)
            case .touchpad: return .trackpad(0)
            case .gyro: return .gyro
            case .feedback: return .rumble
            default: return nil
            }
        }()
        return Steam2026ControllerDiagram(selected: selected, buttons: buttons, sticks: (0..<2).map { side in
            let click: I = side == 0 ? .ls : .rs
            return .init(position: sticks.indices.contains(side) ? sticks[side] : .zero, mapping: stickLabel(side), click: label(click), pressed: pressed.contains(click), changed: stickChanged(side) || changed(click))
        }, padPositions: [tester.leftSteamPad, tester.rightSteamPad], padClicks: [label(.touchpad), label(.rpclick)],
           padPressed: [pressed.contains(.touchpad), pressed.contains(.rpclick)], padChanged: [changed(.touchpad), changed(.rpclick)], tint: tint, padFace: { side, diameter in
            if let pad = steamPad(side) {
                return AnyView(SteamPadFace(side: side, diameter: diameter, settings: pad, held: pressed, label: label, color: mappingTint, presentationRotation: Steam2026PictureGeometry.padAngle(side)))
            }
            return AnyView(EmptyView())
        }, captions: captions, select: { part in
            switch part {
            case .button(let c): if let i = I(rawValue: c.rawValue) { selection = .input(i) }
            case .stick(let side): selection = .stick(side)
            case .trackpad(let side): selection = .steamPad(side)
            case .gyro: selection = .gyro
            case .rumble: selection = .feedback
            }
        })
    }

    private var legacyDiagram: some View {
        GeometryReader { geo in
            let f = Self.frame(geo.size)
            let sw = f.body.width, sh = f.body.height, x0 = f.body.minX, y0 = f.body.minY, k = f.k
            let at = { (p: CGPoint) in CGPoint(x: x0 + p.x * sw, y: y0 + p.y * sh) }
            let body: AnyShape = steamLayout ? AnyShape(Steam2015Outline(points: OverlayLayout.steam2015Body))
                : picture.map { AnyShape(LayoutOutlineShape(layout: $0)) } ?? AnyShape(ControllerShape())
            ZStack {
                body
                    .fill(LinearGradient(colors: [Color.primary.opacity(0.16), Color.primary.opacity(0.07)], startPoint: .top, endPoint: .bottom))
                    .overlay(body.stroke(Color.primary.opacity(0.18), lineWidth: 1))
                    .shadow(color: .black.opacity(0.25), radius: 10, y: 4)
                    .frame(width: sw, height: sh)
                    .position(x: x0 + sw / 2, y: y0 + sh / 2)
                    .accessibilityHidden(true)
                if steamLayout {
                    // Its lighter centre panel.
                    Steam2015Outline(points: OverlayLayout.steam2015Panel)
                        .fill(Color.primary.opacity(0.07))
                        .overlay(Steam2015Outline(points: OverlayLayout.steam2015Panel).stroke(Color.primary.opacity(0.12), lineWidth: 1))
                        .frame(width: sw, height: sh)
                        .position(x: x0 + sw / 2, y: y0 + sh / 2)
                        .accessibilityHidden(true)
                }
                // the d-pad's cross, under its four buttons
                if steamLayout {
                    Button { selection = .touchpad } label: {
                        ZStack {
                            Circle().fill(tint.opacity(0.18)).frame(width:Self.steamPadSize*k,height:Self.steamPadSize*k)
                            Circle().layerStroke(selection == .touchpad ? tint : Color.secondary.opacity(0.35), lineWidth: 1.5, edged: selection == .touchpad).frame(width:Self.steamPadSize*k,height:Self.steamPadSize*k)
                            if let pad = steamPad(0) { SteamPadFace(side: 0, diameter: Self.steamPadSize*k, settings: pad, held: pressed, label: label, color: mappingTint) }
                            Circle().fill(Color.primary.opacity(0.55)).frame(width:10,height:10)
                                .offset(x:tester.leftSteamPad.x*Self.steamPadSize*0.42*k,y:-tester.leftSteamPad.y*Self.steamPadSize*0.42*k)
                        }
                    }.buttonStyle(.plain).accessibilityLabel("Left trackpad settings")
                        .position(at(Steam2015Outline.place(-1.117, 0.242)))
                } else {
                    let well = picture?.dpad?.size ?? CGSize(width: 0.17, height: 0.265)
                    DPadWell().fill(Color.primary.opacity(0.08))
                        .frame(width: sw * well.width, height: sh * well.height)
                        .position(at(dpadCenter))
                        .accessibilityHidden(true)
                    if let pad = picture?.touchpad {
                        // DualShock/DualSense: its touchpad, where it is.
                        Button { selection = .touchpad } label: {
                            RoundedRectangle(cornerRadius: 8 * k)
                                .fill(tint.opacity(selection == .touchpad ? 0.3 : 0.12))
                                .overlay(RoundedRectangle(cornerRadius: 8 * k).layerStroke(selection == .touchpad ? tint : Color.secondary.opacity(0.35), lineWidth: 1.5, edged: selection == .touchpad))
                                .overlay {
                                    // Worked as a trackpad: its zones, edge and directions, lit as they're used.
                                    if PadTouchpadSurface.isUsed(tester.touchpadSettings) {
                                        TouchpadFace(settings: tester.touchpadSettings, held: pressed, label: label, color: mappingTint,
                                                     size: CGSize(width: sw * pad.width, height: sh * pad.height))
                                    } else { Text("Touchpad").font(.caption2).foregroundStyle(.secondary) }
                                }
                        }
                        .buttonStyle(.plain).accessibilityLabel("Touchpad settings")
                        .frame(width: sw * pad.width, height: sh * pad.height)
                        .position(at(CGPoint(x: pad.midX, y: pad.midY)))
                    }
                }
                ForEach(shown, id: \.self) { i in spot(i, k).position(at(place(i))) }
                ForEach(0..<2, id: \.self) { s in stick(s, k).position(at(stickPlaces[s])) }
                if captions { fittedCaptions(geo.size) }
                // Gyro and Rumble between the handles, Rumble right below Gyro.
                VStack(spacing: 6 * k) {
                    pictureButton("Gyro", "gyroscope", .gyro, k).accessibilityLabel("Gyro settings")
                    pictureButton("Rumble", "waveform.path", .feedback, k).accessibilityLabel("Rumble settings")
                }
                .position(at(steamLayout ? Steam2015Outline.place(0, -1.25) : CGPoint(x: 0.5, y: 0.86)))
                .offset(y: 17 * k)
            }
        }
    }

    func pictureButton(_ title: String, _ symbol: String, _ part: ControllerProfileEditor.Part, _ k: CGFloat) -> some View {
        Button { selection = part } label: {
            Label(title, systemImage: symbol).font(.callout)
                .padding(.horizontal, 10 * k).padding(.vertical, 5 * k)
                .background(Capsule().fill(selection == part ? tint.opacity(0.35) : Color.primary.opacity(0.08)))
                .overlay(Capsule().layerStroke(selection == part ? tint : .clear, lineWidth: 2, edged: selection == part))
        }.buttonStyle(.plain)
    }

    func spot(_ i: I, _ k: CGFloat = 1) -> some View {
        let selected = selection == .input(i)
        let on = pressed.contains(i)
        let tint = mappingTint(i)
        let size = chipSize(i, k)
        return Button { selection = .input(i) } label: {
            Group {
                if let symbol = symbol(i) {
                    Image(systemName: symbol).font(.system(size: max(8, 10 * k), weight: .bold))
                } else {
                    Text(short(i)).font(.system(size: max(9, 11 * k), weight: .semibold)).lineLimit(1)
                }
            }
            .foregroundStyle(on ? tint.inkOnFill : Color.primary)
            .frame(minWidth: size.width, minHeight: size.height)
            .background(Capsule().fill(on ? tint : mapped(i) ? tint.opacity(0.35) : Color(nsColor: .controlBackgroundColor)))
            // Selected: the outline is the edited layer's colour, whatever colour the mapping comes in.
            .overlay(Capsule().layerStroke(selected ? self.tint : Color.secondary.opacity(0.35), lineWidth: selected ? 2 : 0.5, edged: selected))
            // A mapped button filled with a colour that barely shows (black in Dark Mode) keeps a readable rim.
            .overlay { if mapped(i) && !selected { Capsule().stroke(tint.layerEdge, lineWidth: 1) } }
            .shadow(color: .black.opacity(0.12), radius: 1, y: 0.5)
            .overlay(alignment: .topTrailing) { if changed(i) { ChangeDot(color: self.tint) } }
        }
        .buttonStyle(.plain)
        .accessibilityLabel(i.title(family) + (label(i).map { ": \($0)" } ?? ""))
        .help(i.title(family))
    }

    func stick(_ s: Int, _ k: CGFloat = 1) -> some View {
        let p = sticks.indices.contains(s) ? sticks[s] : .zero
        let click: I = s == 0 ? .ls : .rs
        let selected = selection == .stick(s) || selection == .input(click)
        let diameter: CGFloat = (steamLayout && s == 1 ? Self.steamPadSize : steamLayout ? 48 : 54) * k
        return Button { selection = .stick(s) } label: {
            ZStack {
                Circle().fill(pressed.contains(click) ? stickTint(s).opacity(0.5) : stickLabel(s) != nil ? stickTint(s).opacity(0.22) : Color(nsColor: .controlBackgroundColor)).frame(width: diameter, height: diameter)
                    .shadow(color: .black.opacity(0.15), radius: 1.5, y: 0.5)
                Circle().layerStroke(selected ? tint : Color.secondary.opacity(0.35), lineWidth: selected ? 2 : 0.5, edged: selected).frame(width: diameter, height: diameter)
                    .overlay(alignment: .topTrailing) { if stickChanged(s) || changed(click) { ChangeDot(color: tint) } }
                if steamLayout && s == 1, let pad = steamPad(1) { SteamPadFace(side: 1, diameter: diameter, settings: pad, held: pressed, label: label, color: mappingTint) }
                // The dot reaches the rim at full tilt, so the dead zone below is drawn to the stick's own scale.
                let travel = steamLayout && s == 1 ? Self.steamPadSize * 0.42 * k : diameter / 2 - 4 * k
                let dz = steamLayout && s == 1 ? nil : stickDeadzone(s)
                let inDeadzone = dz.map { Double(hypot(p.x, p.y)) < $0 } ?? false
                if let dz, dz > 0 {
                    // The dead zone: the dot leaves this ring where the stick starts counting (ring widened by the dot's size).
                    Circle().fill(Color.secondary.opacity(0.12))
                        .overlay(Circle().stroke(Color.secondary.opacity(0.6), style: StrokeStyle(lineWidth: 1, dash: [2, 2])))
                        .frame(width: max(6, travel * 2 * dz + 8 * k), height: max(6, travel * 2 * dz + 8 * k))
                        .help(String(format: "Dead zone %.2f: the stick does nothing inside it", dz))
                }
                Circle().fill(Color.primary.opacity(inDeadzone && hypot(p.x, p.y) > 0.001 ? 0.25 : 0.55)).frame(width: 8 * k, height: 8 * k).offset(x: p.x * travel, y: -p.y * travel)
            }
        }
        .buttonStyle(.plain)
        .accessibilityLabel((s == 0 ? "Left stick" : steamLayout ? "Right trackpad" : "Right stick") + (stickLabel(s).map { ": \($0)" } ?? ""))
    }
}

/// The small dot on a control the layer being edited changes.
struct ChangeDot: View {
    let color: Color
    var body: some View {
        Circle().fill(color).frame(width: 8, height: 8)
            .overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 1.5))
            .overlay(Circle().stroke(color.layerEdge, lineWidth: 1))
            .offset(x: 2, y: -2)
            .help("Changed in this layer")
            .accessibilityLabel("Changed in this layer")
    }
}

/// What a Steam Controller trackpad's settings look like on the pad itself: its axes turned by the pad angle,
/// the edge ring at its chosen size (lit while a finger is in it), and for four directions the dead zone and
/// what each way does.
struct SteamPadFace: View {
    let side: Int
    let diameter: CGFloat
    let settings: PadSteamTrackpadSettings
    let held: Set<PadProfiles.Input>
    let label: (PadProfiles.Input) -> String?
    /// The colour each input's mapping is drawn in, as on the rest of the picture (the layer it comes from).
    var color: (PadProfiles.Input) -> Color = { _ in .accentColor }
    var presentationRotation: Double = 0

    var body: some View {
        let edge = PadSteamPadZones.edgeSize(settings), edgeInput = PadProfiles.Input.padEdge(side)
        let angle = settings.rotation ?? 0
        let directions = PadProfiles.Input.padDirections(side)
        ZStack {
            if edge > 0 {
                Circle().strokeBorder(color(edgeInput).opacity(held.contains(edgeInput) ? 0.75 : 0.28), lineWidth: diameter / 2 * edge)
                Circle().stroke(Color.primary.opacity(0.3), style: StrokeStyle(lineWidth: 0.75, dash: [2, 2])).frame(width: diameter * (1 - edge), height: diameter * (1 - edge))
            }
            if settings.mode == .dial {
                Circle().stroke(Color.primary.opacity(0.3), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3])).frame(width: diameter * 0.66, height: diameter * 0.66)
                Image(systemName: "arrow.clockwise").font(.system(size: max(8, diameter * 0.16), weight: .semibold)).foregroundStyle(Color.secondary)
            }
            if let layout = settings.zoneLayout, layout != .off {
                SteamPadZoneLines(layout: layout, diameter: diameter, side: side, held: held, label: label, color: color, upright: (settings.rotation ?? 0) + presentationRotation)
                    .rotationEffect(.degrees(settings.rotation ?? 0))
            }
            if settings.mode == .existing {
                // Directions set in the pad's existing behaviour (keys, say), around the rim so zone labels fit inside.
                let named = directions.map { label($0).flatMap { $0 == "—" ? nil : $0 } }
                if named.contains(where: { $0 != nil }) {
                    ForEach(Array(directions.enumerated()), id: \.offset) { n, input in
                        if let text = named[n] {
                            let reach = diameter * 0.43
                            Text(hint: text, size: max(6, diameter * 0.1)).font(.system(size: max(6, diameter * 0.1), weight: .semibold)).lineLimit(1).fixedSize()
                                .foregroundStyle(held.contains(input) ? color(input).inkOnFill : color(input).layerText)
                                .padding(.horizontal, 2)
                                .background(Capsule().fill(held.contains(input) ? color(input) : Color.black.opacity(0.35)))
                                .rotationEffect(.degrees(-angle - presentationRotation))
                                .offset(x: n == 2 ? -reach : n == 3 ? reach : 0, y: n == 0 ? -reach : n == 1 ? reach : 0)
                        }
                    }.rotationEffect(.degrees(angle))
                }
            }
            if settings.mode != .existing {
                // The pad's own left–right and up–down, as the pointer or the directions will follow them.
                ZStack {
                    Rectangle().fill(Color.primary.opacity(0.32)).frame(width: diameter * 0.86, height: 1)
                    Rectangle().fill(Color.primary.opacity(0.18)).frame(width: 1, height: diameter * 0.86)
                    if settings.mode == .stick {
                        let dead = PadSteamPadStick.deadzone(settings)
                        Circle().stroke(Color.primary.opacity(0.3), lineWidth: 0.75).frame(width: diameter * dead, height: diameter * dead)
                        Circle().stroke(Color.primary.opacity(0.18), style: StrokeStyle(lineWidth: 0.75, dash: [2, 2])).frame(width: diameter * 0.9, height: diameter * 0.9)
                    }
                    if settings.mode == .directions {
                        let dead = PadSteamPadZones.deadzone(settings)
                        Circle().stroke(Color.primary.opacity(0.3), lineWidth: 0.75).frame(width: diameter * dead, height: diameter * dead)
                        ForEach(Array(directions.enumerated()), id: \.offset) { n, input in
                            let reach = diameter * (0.5 - max(edge, 0.12) / 2 - 0.13)
                            Text(label(input).flatMap { $0 == "—" ? nil : $0 } ?? ["▲", "▼", "◀", "▶"][n])
                                .font(.system(size: max(7, diameter * 0.13), weight: .bold)).lineLimit(1).fixedSize()
                                .foregroundStyle(held.contains(input) ? color(input).inkOnFill : color(input).layerText)
                                .padding(.horizontal, 2)
                                .background(Capsule().fill(held.contains(input) ? color(input) : .clear))
                                .rotationEffect(.degrees(-angle - presentationRotation))          // text stays upright
                                .offset(x: n == 2 ? -reach : n == 3 ? reach : 0, y: n == 0 ? -reach : n == 1 ? reach : 0)
                        }
                    }
                }
                .rotationEffect(.degrees(angle))
            }
        }
        .frame(width: diameter, height: diameter)
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }
}

/// A pad's zone dividers, and the zone lit while its tap or click is held.
struct SteamPadZoneLines: View {
    let layout: PadSteamZoneLayout
    let diameter: CGFloat
    let side: Int
    let held: Set<PadProfiles.Input>
    /// What each zone's tap (or else click) does, shown in the zone; zones with nothing set show a dot.
    var label: (PadProfiles.Input) -> String? = { _ in nil }
    /// The colour each zone's mapping is drawn in, as on the rest of the picture. The dividers stay neutral.
    var color: (PadProfiles.Input) -> Color = { _ in .accentColor }
    /// The pad's rotation, undone for the labels so they stay upright.
    var upright: Double = 0
    var body: some View {
        let r = diameter / 2
        ZStack {
            Path { p in
                switch layout {
                case .off: break
                case .leftRight: p.move(to: CGPoint(x: r, y: 0)); p.addLine(to: CGPoint(x: r, y: diameter))
                case .topBottom: p.move(to: CGPoint(x: 0, y: r)); p.addLine(to: CGPoint(x: diameter, y: r))
                case .quadrants:
                    p.move(to: CGPoint(x: r, y: 0)); p.addLine(to: CGPoint(x: r, y: diameter))
                    p.move(to: CGPoint(x: 0, y: r)); p.addLine(to: CGPoint(x: diameter, y: r))
                case .cross:
                    let c = r * 0.35, k = r / 2.squareRoot()
                    p.addEllipse(in: CGRect(x: r - c, y: r - c, width: c * 2, height: c * 2))
                    for (dx, dy) in [(-1.0, -1.0), (1, -1), (-1, 1), (1, 1)] {
                        p.move(to: CGPoint(x: r + dx * c / 2.squareRoot(), y: r + dy * c / 2.squareRoot()))
                        p.addLine(to: CGPoint(x: r + dx * k, y: r + dy * k))
                    }
                case .ring4, .ring6, .ring8:
                    // A free middle, and spokes between the slices (clockwise from the top).
                    let n = layout.slices ?? 4, c = r * CGFloat(PadSteamZoneLayout.ringCentre), w = 2 * Double.pi / Double(n)
                    p.addEllipse(in: CGRect(x: r - c, y: r - c, width: c * 2, height: c * 2))
                    for k in 0..<n {
                        let a = Double(k) * w + w / 2          // a boundary, clockwise from up
                        let dx = CGFloat(sin(a)), dy = CGFloat(-cos(a))
                        p.move(to: CGPoint(x: r + dx * c, y: r + dy * c)); p.addLine(to: CGPoint(x: r + dx * r * 0.98, y: r + dy * r * 0.98))
                    }
                }
            }
            .stroke(Color.primary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
            ForEach(Array(layout.names.indices), id: \.self) { n in
                let lit = held.contains(.padZoneTap(side, n)) || held.contains(.padZoneClick(side, n))
                let inputs = [PadProfiles.Input.padZoneTap(side, n), .padZoneClick(side, n)]
                let named = inputs.lazy.compactMap { self.label($0) }.first { $0 != "—" }
                let tint = color(inputs.first { self.label($0).map { $0 != "—" } ?? false } ?? inputs[0])
                Group {
                    if let named {
                        Text(hint: named, size: max(6, diameter * 0.1)).font(.system(size: max(6, diameter * 0.1), weight: .bold)).lineLimit(1).fixedSize()
                            .foregroundStyle(lit ? tint.inkOnFill : tint.layerText)
                            .padding(.horizontal, 2)
                            .background(Capsule().fill(lit ? tint : Color.black.opacity(0.4)))
                            .rotationEffect(.degrees(-upright))
                    } else {
                        Circle().fill(lit ? tint : tint.opacity(0.35)).frame(width: lit ? 9 : 4, height: lit ? 9 : 4)
                    }
                }
                .offset(Self.centre(layout, n, r))
            }
        }
        .frame(width: diameter, height: diameter)
    }
    /// Where zone n's marker sits (screen offsets from the pad's centre).
    static func centre(_ layout: PadSteamZoneLayout, _ n: Int, _ r: CGFloat) -> CGSize {
        let d = r * 0.55
        switch layout {
        case .off: return .zero
        case .leftRight: return CGSize(width: n == 0 ? -d : d, height: 0)
        case .topBottom: return CGSize(width: 0, height: n == 0 ? -d : d)
        case .quadrants: return CGSize(width: n % 2 == 0 ? -d * 0.75 : d * 0.75, height: n < 2 ? -d * 0.75 : d * 0.75)
        case .cross: return [CGSize.zero, CGSize(width: 0, height: -d * 1.1), CGSize(width: 0, height: d * 1.1), CGSize(width: -d * 1.1, height: 0), CGSize(width: d * 1.1, height: 0)][min(4, n)]
        case .ring4, .ring6, .ring8:
            let a = Double(n) * 2 * Double.pi / Double(layout.slices ?? 4), m = r * 0.66
            return CGSize(width: CGFloat(sin(a)) * m, height: -CGFloat(cos(a)) * m)
        }
    }
}

// MARK: - Live test

/// Reads the connected controller through macOS and runs it through the same mapping engine as the game, so the
/// editor can show what the game would get: keys, mouse buttons, mouse movement, controller buttons.
@MainActor
final class PadTester: ObservableObject {
    @Published var pressed: Set<PadProfiles.Input> = [] {
        didSet { for i in pressed.subtracting(oldValue).sorted(by: { $0.rawValue < $1.rawValue }) { timeline.record(i.title(family), lane: .input) } }
    }
    @Published var sticks: [CGPoint] = [.zero, .zero]
    /// Sticks (or a Steam Controller's trackpad shown as one) pushed well over, on every report rather than only
    /// when the position changes, so one held still stays on the timeline.
    private func noteSticks(_ positions: [CGPoint], names: [String] = ["Left stick", "Right stick"]) {
        for (side, p) in positions.enumerated() where side < names.count && hypot(p.x, p.y) > 0.5 {
            timeline.record(names[side], lane: .input, combining: true)
        }
    }
    /// The recent inputs and outputs, kept a few seconds (GitHub issue 24). An object of its own, not published
    /// here, so its updates redraw only the timeline.
    let timeline = PadTestTimelineModel()
    @Published var holding: [String] = []          // outputs held now
    @Published var dot = CGPoint(x: 0.5, y: 0.5)   // where the mouse would go (0…1, wraps)
    private var dotNow = CGPoint(x: 0.5, y: 0.5), dotShown = 0.0
    @Published var gyroSpeed = 0.0 {                // degrees per second
        // Turned on purpose (beyond hand tremor): for the timeline, where gyro aiming would otherwise show only as
        // mouse movement with nothing pressed. Updated about ten times a second while it moves.
        didSet { if gyroSpeed > 30 { timeline.record("Gyro", lane: .input, combining: true) } }
    }
    /// The latest gyro reading through this profile, for the gyro response graph (about 30 a second).
    @Published var gyroReading = GyroReading()
    struct GyroReading: Equatable { var speed = 0.0, sensitivity = 0.0, steadied = 0.0, at = 0.0 }
    private var lastReadingShown = 0.0
    private func publishGyroReading(_ e: OpaquePointer, at t: Double) {
        guard t - lastReadingShown >= 1.0 / 30 else { return }
        lastReadingShown = t
        var sp = 0.0, se = 0.0, out = 0.0
        pe_gyro_reading(e, &sp, &se, &out)
        gyroReading = GyroReading(speed: sp, sensitivity: se, steadied: out, at: t)
    }
    /// The profile's devices: inputs held now ("<device id>.<key>"), axis positions (−1…1, "<id>.<n>"), and the
    /// last thing pressed or moved on one (to pick it by pressing).
    @Published var deviceHeld: Set<String> = []
    @Published var deviceAxes: [String: Double] = [:]
    @Published var lastDeviceInput: DeviceInput?
    struct DeviceInput: Equatable { let device: String; let key: String; let at: Double }
    private var axesPending: [String: Double] = [:], axesFlush = false
    private lazy var feed: DeviceFeed = {
        let f = DeviceFeed { [weak self] in self?.engine }
        f.onInput = { [weak self] id, k, down in self?.deviceInput(id, k, down) }
        f.onAxis = { [weak self] id, n, v in self?.deviceAxis(id, n, v) }
        f.onDisconnect = { [weak self] id in
            guard let self else { return }
            self.deviceHeld = self.deviceHeld.filter { !$0.hasPrefix(id + ".") }
            self.deviceAxes = self.deviceAxes.filter { !$0.key.hasPrefix(id + ".") }
        }
        return f
    }()
    private var devices: [PadProfiles.Device] = []
    private var padAxes: [Int: Int] = [:]
    @Published var controllerName: String?
    @Published var hasMotion = false

    private var engine: OpaquePointer?
    private var held: [String: Int] = [:]
    private var timer: Timer?
    private var observers: [NSObjectProtocol] = []
    /// Motion from controllers Nokcandu reads itself (taken from macOS, its own drivers): the source being shown.
    private var motionToken: UUID?
    private var touchToken: UUID?
    private var mappedSource: String?
    private var lastButtons: [Int: Bool] = [:]
    private var lastAxes: [Int: Int] = [:]
    private var lastGyroShown = 0.0
    private var primaryID: ObjectIdentifier?
    private let steamReaderID = UUID()
    private var steamSource = false
    private var steamPadSettings = [PadSteamTrackpadSettings(), PadSteamTrackpadSettings()]
    private var steamPadMotion = [PadSteamTrackpad(), PadSteamTrackpad()]
    private var steamZones = [PadSteamPadZones(), PadSteamPadZones()]
    private var steamTaps = [PadSteamTap(), PadSteamTap()]
    private var steamPressure = [PadTouchPressure(), PadTouchPressure()]
    private var steamDials = [PadSteamDial(), PadSteamDial()]
    private var tapsShown: Set<PadProfiles.Input> = []
    private var tapInputs: [PadProfiles.Input?] = [nil, nil]
    private var zoneClicks = [PadSteamZoneRouter(), PadSteamZoneRouter()]
    /// The profile's labels, which name the Steam Controller's inputs (see `State.labeled(as:)`).
    var steamLabels: Controllers.Family?
    // A PlayStation touchpad worked as a trackpad: its zones, directions, edge and taps light up as when playing.
    private var touchpadSurface = PadTouchpadSurface()
    private var touchpadHeld: Set<PadProfiles.Input> = []
    /// The touchpad's settings (the left trackpad's).
    var touchpadSettings: PadSteamTrackpadSettings { steamPadSettings[0] }
    func touch(finger: Int, down: Bool, x: Float, y: Float) {
        guard let e = engine else { return }
        if down && finger == 0 { timeline.record(PadProfiles.Input.touchpad.title(family), lane: .input, combining: true) }
        let s = steamPadSettings[0]
        guard PadTouchpadSurface.isUsed(s) else { pe_touch(e, Int32(finger), down, x, y, Self.now()); return }
        if s.mode == .existing { pe_touch(e, Int32(finger), down, x, y, Self.now()) }
        guard finger == 0 else { return }
        let out = touchpadSurface.touch(down: down, x: x, y: y, at: Self.now(), settings: s) { pe_input_bound(e, pe_input_named($0.rawValue)) }
        touchpadInputs(out.inputs)
        if out.wheel != 0 { pe_tick(e, Self.now()) }
    }
    private func touchpadInputs(_ inputs: [(PadProfiles.Input, Bool)]) {
        guard let e = engine, !inputs.isEmpty else { return }
        for (i, down) in inputs {
            pe_pad_zone(e, pe_input_named(i.rawValue), down, Self.now())
            if down { touchpadHeld.insert(i) } else { touchpadHeld.remove(i) }
        }
        let p = pressed.subtracting(PadProfiles.Input.allCases.filter { $0.rawValue.hasPrefix("lp") }).union(touchpadHeld)
        if p != pressed { pressed = p }
    }
    /// Between reports: a tap's moment ending.
    private func touchpadTick() {
        guard engine != nil, !steamSource, PadTouchpadSurface.isUsed(steamPadSettings[0]) else { return }
        touchpadInputs(touchpadSurface.tick(at: Self.now(), settings: steamPadSettings[0]).inputs)
    }
    func configureSteamPads(left: PadSteamTrackpadSettings?, right: PadSteamTrackpadSettings?) {
        let next = [left ?? PadSteamTrackpadSettings(), right ?? PadSteamTrackpadSettings()]
        if next != steamPadSettings {
            steamPadMotion = [PadSteamTrackpad(), PadSteamTrackpad()]
            if let e = engine { for i in touchpadSurface.reset() { pe_pad_zone(e, pe_input_named(i.rawValue), false, Self.now()) } }
            touchpadHeld = []
        }
        steamPadSettings = next
    }
    var isSteamSource: Bool { steamSource }
    @Published var leftSteamPad = CGPoint.zero
    /// The 2026 controller's right trackpad (the original's is its right stick, in `sticks`).
    @Published var rightSteamPad = CGPoint.zero
    func selectSource(_ source: PadProfiles.ControllerSource) {
        guard !AppModel.inert else { return }
        let next = source == .steamUSB
        guard next != steamSource else { return }
        if let e = engine { pe_release_main(e,Self.now()) }
        steamSource = next; lastButtons = [:]; lastAxes = [:]; pressed = []; sticks = [.zero,.zero]
        if engine != nil { attach() }
    }
    var family: Controllers.Family?

    func start(profile text: String, devices: [PadProfiles.Device] = []) {
        // Layout checks (--ui-check) run beside Nokcandu itself: never read or take a controller there.
        guard !AppModel.inert else { return }
        reload(text, devices: devices)
        observers.append(NotificationCenter.default.addObserver(forName: .hidDevicesChanged, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.attach() }
        })
        GCController.shouldMonitorBackgroundEvents = true
        observers.append(NotificationCenter.default.addObserver(forName: .GCControllerDidConnect, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.attach() }
        })
        observers.append(NotificationCenter.default.addObserver(forName: .GCControllerDidDisconnect, object: nil, queue: .main) { [weak self] _ in
            Task { @MainActor in self?.attach() }
        })
        attach()
        // A controller Nokcandu reads itself (one taken from macOS, a USB Switch Pro it keeps) has no
        // GameController motion: its gyro comes from its reports, for the picture's speed and the gyro graph.
        motionToken = MappedGamepads.shared.listenMotion { [weak self] source, g, a in
            MainActor.assumeIsolated {
                guard let self, let e = self.engine, !self.paused, !self.steamSource, source == self.mappedSource else { return }
                let t = Self.now()
                pe_gyro(e, g[0], g[1], g[2], t)
                pe_accel(e, a[0], a[1], a[2], t)
                self.publishGyroReading(e, at: t)
                if t - self.lastGyroShown > 0.1 {
                    let speed = (sqrt(Double(g[0] * g[0] + g[1] * g[1] + g[2] * g[2])) * 180 / .pi).rounded()
                    if speed != self.gyroSpeed { self.gyroSpeed = speed }
                    self.lastGyroShown = t
                }
                if !self.hasMotion { self.hasMotion = true }
            }
        }
        // Its touchpad too, for the zones as they're touched and clicked.
        touchToken = MappedGamepads.shared.listenTouch { [weak self] source, touches in
            MainActor.assumeIsolated {
                guard let self, let e = self.engine, !self.paused, !self.steamSource, source == self.mappedSource else { return }
                _ = e
                for (f, t) in touches.prefix(2).enumerated() { self.touch(finger: f, down: t.down, x: t.x, y: t.y) }
            }
        }
        timer = Timer.scheduledTimer(withTimeInterval: 1.0 / 120, repeats: true) { [weak self] _ in
            Task { @MainActor in guard let self, let e = self.engine, !self.paused else { return }; self.sample(); self.touchpadTick(); pe_tick(e, Self.now()) }
        }
    }
    func stop() {
        guard !AppModel.inert else { return }
        steamPadMotion = [PadSteamTrackpad(), PadSteamTrackpad()]
        // The runtime takes the controller back first, so the reader never sees no listener in between.
        DesktopPad.shared.attach()
        SteamControllerUSB.shared.remove(steamReaderID)
        timer?.invalidate(); timer = nil
        MappedGamepads.shared.stopListeningMotion(motionToken); motionToken = nil
        MappedGamepads.shared.stopListeningTouch(touchToken); touchToken = nil; mappedSource = nil
        observers.forEach(NotificationCenter.default.removeObserver); observers = []
        feed.stop()
        if let e = engine { pe_destroy(e) }; engine = nil
        DesktopPad.shared.attach()
    }
    func reload(_ text: String, devices: [PadProfiles.Device]? = nil) {
        if (devices == nil || devices == self.devices), let e = engine, text.withCString({ pe_update_profile(e, $0) }) { return }
        // The gyro's resting reading belongs to the controller, not this test's engine: kept across a rebuild
        // (an edit that can't be applied in place), else the running profile's. A fresh engine without one read
        // as drift in the test until it measured again (November 28, 2026).
        var bias = [0.0, 0.0, 0.0]
        let kept: [Double]? = engine.flatMap { pe_calibration_get($0, &bias) ? bias : nil } ?? DesktopPad.shared.currentGyroBias
        if let e = engine { pe_release_all(e, Self.now()); pe_destroy(e) }
        held = [:]; holding = []; padAxes = [:]; steamZones = [PadSteamPadZones(), PadSteamPadZones()]; steamTaps = [PadSteamTap(), PadSteamTap()]; tapsShown = []; tapInputs = [nil, nil]; zoneClicks = [PadSteamZoneRouter(), PadSteamZoneRouter()]
        if let devices, devices != self.devices {
            self.devices = devices
            feed.set(devices, always: true)
            attach()
        }
        var sink = pe_sink()
        sink.ctx = Unmanaged.passUnretained(self).toOpaque()
        sink.pad_button = { c, b, d in PadTester.of(c).out("pad:" + String(cString: pe_input_name(b)), d) }
        sink.pad_axis = { c, a, v in PadTester.of(c).axisOut(Int(a), Int(v)) }
        sink.key = { c, k, d in PadTester.of(c).out("key:\(k)", d) }
        sink.mouse_button = { c, b, d in PadTester.of(c).out("mouse:\(["left", "right", "middle", "back", "forward"][Int(b)])", d) }
        sink.mouse_move = { c, x, y in PadTester.of(c).move(Int(x), Int(y)) }
        sink.wheel = { c, n in PadTester.of(c).flash("wheel:\(n > 0 ? "up" : "down")") }
        sink.hwheel = { c, n in PadTester.of(c).flash("hwheel:\(n > 0 ? "right" : "left")") }
        sink.text = { c, t in let s = t.map { String(cString: $0) } ?? ""; PadTester.of(c).flash("text:" + s) }
        sink.menu = { c, m, sl in PadTester.of(c).menu(Int(m), Int(sl)) }
        sink.calibration = { c, p in MainActor.assumeIsolated { PadHUD.shared.calibration(p, manual: pe_calibration_is_manual(PadTester.of(c).engine)) } }
        engine = text.withCString { pe_create($0, sink) }
        if let e = engine, let kept { pe_calibration_set(e, kept) }
        lastButtons = [:]; lastAxes = [:]
        if steamSource { attach() }
    }
    nonisolated static func of(_ c: UnsafeMutableRawPointer?) -> PadTester { Unmanaged<PadTester>.fromOpaque(c!).takeUnretainedValue() }
    nonisolated static func now() -> Double { ProcessInfo.processInfo.systemUptime }

    nonisolated func out(_ token: String, _ down: Bool) {
        MainActor.assumeIsolated {
            if down && held[token] == nil { timeline.record(title(token), lane: .output) }
            held[token, default: 0] += down ? 1 : -1
            if (held[token] ?? 0) <= 0 { held[token] = nil }
            holding = held.keys.sorted()
        }
    }
    nonisolated func flash(_ token: String) {
        MainActor.assumeIsolated {
            out(token, true)
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.15) { self.out(token, false) }
        }
    }
    nonisolated func move(_ x: Int, _ y: Int) {
        MainActor.assumeIsolated {
            var d = dotNow
            d.x = (d.x + Double(x) / 1500).truncatingRemainder(dividingBy: 1); if d.x < 0 { d.x += 1 }
            d.y = (d.y + Double(y) / 1000).truncatingRemainder(dividingBy: 1); if d.y < 0 { d.y += 1 }
            dotNow = d
            // Movement arrives hundreds of times a second; the picture only needs it thirty.
            let now = Self.now()
            if now - dotShown >= 1.0 / 30 { dot = d; dotShown = now }
            timeline.record("Mouse movement", lane: .output, combining: true)
        }
    }

    /// A stick or trigger the game would see moved (from a device's axis, or the gyro as a stick).
    nonisolated func axisOut(_ a: Int, _ v: Int) {
        MainActor.assumeIsolated {
            let was = abs(padAxes[a] ?? 0) > 9000, now = abs(v) > 9000
            padAxes[a] = v
            if was != now { out("axis:\(a)", now) }
        }
    }
    private func deviceInput(_ id: String, _ k: String, _ down: Bool) {
        let key = id + "." + k
        if down {
            if !deviceHeld.contains(key) { deviceHeld.insert(key); timeline.record(deviceTitle(id, k), lane: .input) }
            lastDeviceInput = DeviceInput(device: id, key: k, at: Self.now())
        }
        else if deviceHeld.contains(key) { deviceHeld.remove(key) }
    }
    /// A device's input as the timeline shows it: the device's name and the input's.
    private func deviceTitle(_ id: String, _ k: String) -> String {
        guard let d = devices.first(where: { $0.id == id }) else { return k }
        if k.hasPrefix("axis"), let n = Int(k.dropFirst(4)) {
            let axis = d.axisNames.flatMap { n < $0.count && !$0[n].isEmpty ? $0[n] : nil } ?? "Axis \(n + 1)"
            return d.name + " " + axis
        }
        return d.name + " " + d.inputTitle(k, family: family)
    }
    private func deviceAxis(_ id: String, _ n: Int, _ v: Double) {
        let key = id + "." + String(n), old = deviceAxes[key] ?? 0
        // Moved well away from where it was: that's the axis being picked (a resting pedal or throttle doesn't count).
        if abs(v - old) > 0.5 && abs(v) > 0.5 { lastDeviceInput = DeviceInput(device: id, key: "axis\(n)", at: Self.now()) }
        // Moving while well over (not a resting pedal or a parked throttle, which sit at an end and only jitter).
        if abs(v) > 0.5 && abs(v - old) >= 0.04 { timeline.record(deviceTitle(id, "axis\(n)"), lane: .input, combining: true) }
        axesPending[key] = (v * 50).rounded() / 50
        guard !axesFlush else { return }
        axesFlush = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.05) { [weak self] in
            guard let self else { return }
            self.axesFlush = false
            var a = self.deviceAxes
            for (k, v) in self.axesPending { a[k] = v }
            self.axesPending = [:]
            if a != self.deviceAxes { self.deviceAxes = a }
        }
    }

    /// The radial menu open in the test (its slice pointed at), and whether the keyboard was asked for.
    @Published var openMenu: (menu: Int, slice: Int)?
    nonisolated func menu(_ m: Int, _ slice: Int) {
        MainActor.assumeIsolated {
            if m == Int(PE_KEYBOARD_MENU) { flash("keyboard"); return }
            if m == Int(PE_RUMBLE_MENU) {
                flash("rumble")
                if steamSource { SteamControllerUSB.shared.rumble(strong: true) } else { PadFeedback.shared.rumble(GCController.controllers(), strong: true) }
                return
            }
            // The 3D overlay's buttons: shown as pressed here; the overlay itself isn't changed by a test.
            if (Int(PE_OVERLAY_RECENTER_MENU)...Int(PE_OVERLAY_SHOW_MENU)).contains(m) { if slice == 1 { flash("overlay") }; return }
            // A routine button: shown as pressed; a test never starts the routine.
            if m >= Int(PE_ROUTINE_MENU), m < Int(PE_ROUTINE_MENU) + Int(PE_ROUTINE_MAX) { flash("Routine"); return }
            if slice != -2, openMenu == nil { timeline.record("Radial menu", lane: .output) }
            openMenu = slice == -2 ? nil : (m, slice)
        }
    }
    func calibrate() { if let e = engine { pe_calibrate(e, Self.now()) } }

    func title(_ token: String) -> String {
        if token.hasPrefix("text:") { return "Types “\(token.dropFirst(5))”" }
        if token.hasPrefix("axis:"), let a = Int(token.dropFirst(5)) {
            return ["Left stick", "Left stick", "Right stick", "Right stick", PadProfiles.Input.lt.title(family), PadProfiles.Input.rt.title(family)][min(max(a, 0), 5)]
        }
        return PadProfiles.Output(token: token)?.title(family) ?? token
    }

    private func attach() {
        feed.reconcile()
        if steamSource {
            controllerName = SteamControllerUSB.shared.controllerName; hasMotion = false
            SteamControllerUSB.shared.listen(steamReaderID) { [weak self] state in self?.readSteam(state) }
            return
        }
        SteamControllerUSB.shared.remove(steamReaderID)
        let c = feed.mainControllers().first
        let next = c.map(ObjectIdentifier.init)
        if primaryID != next {
            if primaryID != nil, let e = engine { pe_release_main(e, Self.now()) }
            lastButtons = [:]; lastAxes = [:]; pressed = []; sticks = [.zero, .zero]
            primaryID = next
        }
        MappedGamepads.shared.start()
        MappedGamepads.shared.excluded = feed.devices
        controllerName = c?.vendorName ?? MappedGamepads.shared.names.first
        hasMotion = c?.motion?.hasRotationRate ?? false
        if let m = c?.motion, m.sensorsRequireManualActivation { m.sensorsActive = true }
    }

    /// Preview samples state without replacing the active runtime's callbacks. Its
    /// telemetry rate is independent of the hardware-driven mapping pipeline.
    private func sample() {
        feed.sampleGamepads()
        if steamSource {
            for side in 0..<2 { steamMouse(steamPadMotion[side].tick(at: Self.now(), settings: steamPadSettings[side]), side: side) }
        }
        guard !steamSource else { return }
        guard let c = feed.mainControllers().first, let g = c.extendedGamepad else { sampleMapped(); return }
        guard primaryID == ObjectIdentifier(c) else { attach(); return }
        read(g)
        if let m = c.motion, let e = engine {
            let r = m.rotationRate, t = Self.now()
            let g = GameControllerMotion.gyro(r.x, r.y, r.z)
            pe_gyro(e, g[0], g[1], g[2], t)
            publishGyroReading(e, at: t)
            let a = m.hasGravityAndUserAcceleration ? m.gravity : m.acceleration
            let acc = GameControllerMotion.acceleration(a.x, a.y, a.z)
            pe_accel(e, acc[0], acc[1], acc[2], t)
            if t - lastGyroShown > 0.1 {
                let speed = (sqrt(r.x * r.x + r.y * r.y + r.z * r.z) * 180 / .pi).rounded()
                if speed != gyroSpeed { gyroSpeed = speed }
                lastGyroShown = t
            }
        }
        if engine != nil, let touches = PadGC.touches(c) {
            for (i, t) in touches.prefix(2).enumerated() { touch(finger: i, down: t.down, x: t.x, y: t.y) }
        }
    }

    /// The live test is for looking at. While Nokcandu is behind another app it skips its work (and
    /// redrawing) but stays registered, so the shared Steam Controller reader is never let go and
    /// re-captured because of a focus change — that left the controller unmapped in games.
    private var paused: Bool {
        let p = !NSApp.isActive
        if p && !wasPaused { wasPaused = true; if let e = engine { pe_release_main(e, Self.now()) }; lastButtons = [:]; lastAxes = [:]; if !pressed.isEmpty { pressed = [] } }
        else if !p { wasPaused = false }
        return p
    }
    private var wasPaused = false
    private func readSteam(_ report: SteamControllerReport.State?) {
        let state = report?.labeled(as: steamLabels)
        guard steamSource, let e = engine, !paused else { return }
        let name = SteamControllerUSB.shared.controllerName
        if controllerName != name { controllerName = name }       // setting it at all redraws the editor
        // Once this controller has shown it has a gyro, the Gyro row stays: a resting gyro reads exactly zero
        // now and then, and a row that came and went with it made the pane's height (and scroll bar) flicker.
        if state == nil { if hasMotion { hasMotion = false } }
        else if !hasMotion, state?.gyro.contains(where: { $0 != 0 }) == true { hasMotion = true }
        guard let state else {
            steamPadMotion = [PadSteamTrackpad(), PadSteamTrackpad()]
            steamZones = [PadSteamPadZones(), PadSteamPadZones()]; steamTaps = [PadSteamTap(), PadSteamTap()]; tapsShown = []; tapInputs = [nil, nil]; zoneClicks = [PadSteamZoneRouter(), PadSteamZoneRouter()]
            pe_release_main(e,Self.now()); lastButtons = [:]; lastAxes = [:]
            pressed = []; sticks = [.zero,.zero]; leftSteamPad = .zero; rightSteamPad = .zero; return
        }
        let now = Self.now()
        if !DesktopPad.shared.suppliesSteamHaptics {
            for side in 0..<2 {
                SteamControllerUSB.shared.touchFeedback(side: side, down: side == 0 ? state.leftTouch : state.rightTouch, strength: steamPadSettings[side].touchFeedback ?? 0)
            }
        }
        let touchRequired = steamPadSettings.contains { $0.gyroWhileTouched == true }
        let gyroTouch = (steamPadSettings[0].gyroWhileTouched == true && state.leftTouch) || (steamPadSettings[1].gyroWhileTouched == true && state.rightTouch)
        pe_gyro_touch(e, touchRequired, gyroTouch)
        let touch = steamPadSettings[0].normalizedTouch(x: state.leftPad.x, y: state.leftPad.y)
        pe_touch(e,0,state.leftTouch && steamPadSettings[0].mode == .existing,touch.x,touch.y,now)
        for side in 0..<2 where steamPadSettings[side].mode != .existing {
            let pad = side == 0 ? state.leftPad : state.rightPad
            steamMouse(steamPadMotion[side].touch(down: side == 0 ? state.leftTouch : state.rightTouch,
                x: Double(pad.x+1)/2, y: Double(1-pad.y)/2, at: now, settings: steamPadSettings[side]), side: side)
        }
        var zones: Set<PadProfiles.Input> = []
        // As the running profile does: taps and zones count a touch once it presses hard enough (Pressure needed).
        let reportsPressure = SteamControllerUSB.shared.model == .steam2026
        let firm = [steamPressure[0].counts(touching: state.leftTouch, pressure: reportsPressure ? Double(state.leftPressure) : nil, needed: steamPadSettings[0].pressureNeeded),
                    steamPressure[1].counts(touching: state.rightTouch, pressure: reportsPressure ? Double(state.rightPressure) : nil, needed: steamPadSettings[1].pressureNeeded)]
        for side in 0..<2 {
            let pad = side == 0 ? state.leftPad : state.rightPad, before = steamZones[side].held
            let after = steamZones[side].update(side: side, down: firm[side], x: Double(pad.x), y: Double(pad.y), settings: steamPadSettings[side])
            for input in before.symmetricDifference(after) { pe_pad_zone(e, pe_input_named(input.rawValue), after.contains(input), now) }
            zones.formUnion(after)
        }
        let axes = state.mappingAxes(left: steamPadSettings[0], right: steamPadSettings[1])
        // Scroll wheel pads: feel each step here too, unless the running profile is already giving it.
        for side in 0..<2 where steamPadSettings[side].mode == .dial {
            let pad = side == 0 ? state.leftPad : state.rightPad
            let steps = steamDials[side].update(down: side == 0 ? state.leftTouch : state.rightTouch, x: Double(pad.x), y: Double(pad.y), settings: steamPadSettings[side])
            if steps != 0 { flash(steps > 0 ? "scroll up" : "scroll down")
                if !DesktopPad.shared.suppliesSteamHaptics, let s = steamPadSettings[side].dialHaptic, s > 0 { SteamControllerUSB.shared.tick(side: side, strength: s) } }
        }
        var clickSuppressed: Set<PadProfiles.Input> = []
        for side in 0..<2 {
            let pad = side == 0 ? state.leftPad : state.rightPad, touching = side == 0 ? state.leftTouch : state.rightTouch
            let bound: (PadProfiles.Input) -> Bool = { pe_input_bound(e, pe_input_named($0.rawValue)) }
            switch steamTaps[side].update(down: firm[side], x: Double(pad.x), y: Double(pad.y), at: now, shortest: (steamPadSettings[side].shortestTapMS ?? 0) / 1000) {
            case .press:
                let tap = PadSteamZoneRouter.tap(side: side, x: steamTaps[side].startX, y: steamTaps[side].startY, settings: steamPadSettings[side], bound: bound)
                tapInputs[side] = tap; pe_pad_zone(e, pe_input_named(tap.rawValue), true, now); tapsShown.insert(tap)
            case .release:
                let tap = tapInputs[side] ?? .padTap(side); tapInputs[side] = nil
                pe_pad_zone(e, pe_input_named(tap.rawValue), false, now); tapsShown.remove(tap)
            case .none: break
            }
            let clickButton = state.padClick(side)
            let routed = zoneClicks[side].click(side: side, down: state.buttons.contains(clickButton), touching: touching,
                                                x: Double(pad.x), y: Double(pad.y), settings: steamPadSettings[side], bound: bound)
            if let c = routed.change {
                pe_pad_zone(e, pe_input_named(c.input.rawValue), c.down, now)
                if c.down { tapsShown.insert(c.input) } else { tapsShown.remove(c.input) }
            }
            if routed.suppress { clickSuppressed.insert(clickButton) }
        }
        for input in PadProfiles.Input.padButtons + PadProfiles.Input.touchSensors.sorted(by: { $0.rawValue < $1.rawValue }) {
            let n = Int(pe_input_named(input.rawValue)), down = state.buttons.contains(input) && !clickSuppressed.contains(input)
            if lastButtons[n] != down { lastButtons[n] = down; pe_button(e,Int32(n),down,now) }
        }
        for (a,v) in axes where lastAxes[a] != v { lastAxes[a] = v; pe_axis(e,Int32(a),Int32(v),now) }
        let g = state.sdlGyro, acc = state.sdlAcceleration
        pe_gyro(e,g[0],g[1],g[2],now)
        publishGyroReading(e, at: now)
        pe_accel(e,acc[0],acc[1],acc[2],now)
        var held = state.buttons.union(zones).union(tapsShown)
        if state.leftTrigger > 0.3 { held.insert(.lt) }; if state.leftTrigger > 0.95 { held.insert(.ltfull) }
        if state.rightTrigger > 0.3 { held.insert(.rt) }; if state.rightTrigger > 0.95 { held.insert(.rtfull) }
        if pressed != held { pressed = held }
        func point(_ p: SteamControllerReport.Point) -> CGPoint { CGPoint(x:(Double(p.x)*20).rounded()/20,y:(Double(p.y)*20).rounded()/20) }
        let positions = [point(state.stick), state.kind == .steam2026 ? point(state.rightStick) : state.rightTouch ? point(state.rightPad) : .zero]
        if positions != sticks { sticks = positions }
        noteSticks(positions, names: ["Left stick", state.kind == .steam2026 ? "Right stick" : "Right trackpad"])
        // Trackpads used as a mouse or scroll wheel move nothing in `sticks`: they show while touched.
        for side in 0..<2 where steamPadSettings[side].mode != .existing && (side == 0 ? state.leftTouch : state.rightTouch) {
            timeline.record(side == 0 ? "Left trackpad" : "Right trackpad", lane: .input, combining: true)
        }
        let left = state.leftTouch ? point(state.leftPad) : .zero
        if leftSteamPad != left { leftSteamPad = left }
        let right = state.kind == .steam2026 && state.rightTouch ? point(state.rightPad) : .zero
        if rightSteamPad != right { rightSteamPad = right }
        if now-lastGyroShown > 0.1 {
            let speed = Double(sqrt(state.gyro.reduce(0) { $0+$1*$1 })*180/Float.pi).rounded()
            if speed != gyroSpeed { gyroSpeed = speed }; lastGyroShown = now
        }
    }

    private func steamMouse(_ motion: PadSteamTrackpad.Motion, side: Int) {
        guard motion.x != 0 || motion.y != 0, let engine else { return }
        if !DesktopPad.shared.suppliesSteamHaptics { _ = SteamControllerUSB.shared.movementFeedback(side: side, dx: motion.x, dy: motion.y, strength: steamPadSettings[side].movementFeedback ?? 0, rate: steamPadSettings[side].hapticRate ?? 40, spacingMS: steamPadSettings[side].hapticSpacingMS ?? 1, followsMovement: steamPadSettings[side].hapticFollowsMovement ?? true) }
        if !pe_menu_mouse(engine, Double(motion.x), Double(motion.y)) { move(motion.x,motion.y) }
    }

    /// No controller macOS knows: a controller read with its community mapping (MappedGamepads), if one is connected.
    private func sampleMapped() {
        let s: (buttons: Set<PadProfiles.Input>, axes: [Int: Int])
        if let (source, n) = MappedGamepads.shared.native.sorted(by: { $0.key < $1.key }).first {
            mappedSource = source
            if controllerName != n.name { controllerName = n.name }
            s = (n.buttons, n.axes)
        } else if let p = MappedGamepads.shared.pads.values.sorted(by: { $0.info.id < $1.info.id }).first {
            mappedSource = "hidmap:\(p.info.id)"
            if controllerName != p.info.name { controllerName = p.info.name }
            s = p.mapping.state(buttons: p.buttons, axes: p.axes, hat: p.hat)
        } else { return }
        let buttons = PadProfiles.Input.padButtons.map { ($0, s.buttons.contains($0)) }
        let axes = (0..<6).map { (Int32($0), Float(s.axes[$0] ?? 0) / 32767) }
        readState(buttons, axes)
    }
    private func read(_ g: GCExtendedGamepad) {
        let (buttons, axes) = PadGC.state(g)
        readState(buttons, axes)
    }
    private func readState(_ buttons: [(PadProfiles.Input, Bool)], _ axes: [(Int32, Float)]) {
        typealias I = PadProfiles.Input
        let now = Self.now()
        var p = Set<I>()
        var buttons = buttons
        // A click in a touchpad zone that has something set is that zone's (as when playing).
        if let e = engine, PadTouchpadSurface.isUsed(steamPadSettings[0]), let i = buttons.firstIndex(where: { $0.0 == .touchpad }) {
            let r = touchpadSurface.click(buttons[i].1, settings: steamPadSettings[0]) { pe_input_bound(e, pe_input_named($0.rawValue)) }
            touchpadInputs(r.inputs)
            if r.suppress { buttons[i].1 = false }
        }
        for (i, down) in buttons {
            if down { p.insert(i) }
            let n = Int(pe_input_named(i.rawValue))
            if lastButtons[n] != down { lastButtons[n] = down; if let e = engine { pe_button(e, Int32(n), down, now) } }
        }
        for (a, v) in axes {
            let iv = Int(max(-32768, min(32767, v * 32767)))
            if lastAxes[Int(a)] != iv { lastAxes[Int(a)] = iv; if let e = engine { pe_axis(e, a, Int32(iv), now) } }
        }
        let v = Dictionary(uniqueKeysWithValues: axes.map { (Int($0.0), Double($0.1)) })
        func a(_ n: Int) -> Double { v[n] ?? 0 }
        if a(4) > 0.3 { p.insert(.lt) }
        if a(5) > 0.3 { p.insert(.rt) }
        if a(4) > 0.95 { p.insert(.ltfull) }
        if a(5) > 0.95 { p.insert(.rtfull) }
        p.formUnion(touchpadHeld)
        if p != pressed { pressed = p }
        // Axes are y down; the picture's sticks are y up.
        let s = [CGPoint(x: (a(0) * 20).rounded() / 20, y: (-a(1) * 20).rounded() / 20),
                 CGPoint(x: (a(2) * 20).rounded() / 20, y: (-a(3) * 20).rounded() / 20)]
        if s != sticks { sticks = s }
        noteSticks(s)
    }
}

/// The live test's recent events, published at most about 30 times a second however fast they arrive, and once
/// more when the oldest have aged out.
@MainActor
final class PadTestTimelineModel: ObservableObject {
    @Published private(set) var timeline = PadTestTimeline()
    private var working = PadTestTimeline()
    private var publishPending = false, expiryPending = false

    func record(_ label: String, lane: PadTestTimeline.Lane, combining: Bool = false) {
        guard !label.isEmpty else { return }
        working.record(label, lane: lane, at: PadTester.now(), combining: combining)
        schedulePublish()
    }
    func clear() { working.clear(); schedulePublish() }
    /// Shows these events at once (the mapping check's sample; a live test only records).
    func show(_ events: PadTestTimeline) { working = events; timeline = events }

    private func schedulePublish() {
        guard !publishPending else { return }
        publishPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 1.0 / 30) { [weak self] in
            guard let self else { return }
            self.publishPending = false
            let now = PadTester.now()
            self.working.prune(now: now)
            if self.working != self.timeline { self.timeline = self.working }
            self.scheduleExpiry(now: now)
        }
    }
    /// Publishes again once the oldest event is gone, so the timeline stops redrawing when nothing is left.
    private func scheduleExpiry(now: Double) {
        guard !expiryPending, let first = working.events.map(\.last).min() else { return }
        expiryPending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + max(0.05, first + working.lifetime - now + 0.05)) { [weak self] in
            guard let self else { return }
            self.expiryPending = false
            self.schedulePublish()
        }
    }
}

/// The recent events as two lanes on one time axis, newest on the left, each fading as it ages: what was pressed
/// on the controller above, what the game got below. They only line up by time: the engine doesn't say which
/// input caused which output.
struct PadTestTimelineView: View {
    @ObservedObject var model: PadTestTimelineModel
    private static let laneHeight: CGFloat = 20

    var body: some View {
        let timeline = model.timeline
        HStack(alignment: .top, spacing: 8) {
            VStack(alignment: .trailing, spacing: 2) {
                Text("Pressed").frame(height: Self.laneHeight)
                Text("Game gets").frame(height: Self.laneHeight)
            }
            .font(.caption).foregroundStyle(.secondary).fixedSize()
            TimelineView(.animation(minimumInterval: 1.0 / 30, paused: timeline.events.isEmpty)) { _ in
                Canvas { context, size in
                    let now = PadTester.now()
                    for (row, lane) in [PadTestTimeline.Lane.input, .output].enumerated() {
                        let y = CGFloat(row) * (Self.laneHeight + 2)
                        var guide = Path(); guide.move(to: CGPoint(x: 0, y: y + Self.laneHeight / 2)); guide.addLine(to: CGPoint(x: size.width, y: y + Self.laneHeight / 2))
                        context.stroke(guide, with: .color(.secondary.opacity(0.2)), lineWidth: 1)
                        let events = timeline.events.filter { $0.lane == lane && now - $0.last <= timeline.lifetime }
                        let texts = events.map { context.resolve(Text($0.token).font(.caption.weight(.medium))) }
                        let widths = texts.map { Double($0.measure(in: CGSize(width: 400, height: Self.laneHeight)).width) + 12 }
                        let xs = PadTestTimeline.layout(positions: events.map { timeline.age($0, now: now) }, widths: widths, width: Double(size.width))
                        for (i, event) in events.enumerated() {
                            guard let x = xs[i] else { continue }
                            let fade = 1 - timeline.age(event, now: now)
                            let box = CGRect(x: x, y: Double(y), width: widths[i], height: Double(Self.laneHeight))
                            let tint: Color = lane == .input ? .secondary : .accentColor
                            context.fill(Capsule().path(in: box), with: .color(Color(nsColor: .windowBackgroundColor)))
                            context.fill(Capsule().path(in: box), with: .color(tint.opacity(0.35 * fade)))
                            var t = context
                            t.opacity = 0.25 + 0.75 * fade
                            t.draw(texts[i], at: CGPoint(x: box.midX, y: box.midY))
                        }
                    }
                }
            }
            .frame(height: Self.laneHeight * 2 + 2)
            .clipped()
        }
        .help("The last few seconds of presses and what the game got, newest on the left")
        .accessibilityElement(children: .ignore)
        .accessibilityLabel("Recent inputs and outputs")
        .accessibilityValue(timeline.events.prefix(6).map { $0.token }.joined(separator: ", "))
    }
}

/// The live test folded: which controller is tested and what the game is getting right now, on one line.
struct PadTestSummary: View {
    @ObservedObject var tester: PadTester
    var body: some View {
        Group {
            if tester.controllerName == nil {
                Text("Connect a controller to test the profile")
            } else if !tester.holding.isEmpty {
                Text(tester.holding.map { tester.title($0) }.joined(separator: " + ")).foregroundStyle(Color.accentColor)
            } else {
                Text("Testing with \(tester.controllerName ?? "")")
            }
        }
        .font(.callout).foregroundStyle(.secondary).lineLimit(1).truncationMode(.tail)
    }
}

struct PadTestView: View {
    @ObservedObject var tester: PadTester
    let family: Controllers.Family?
    @ObservedObject private var steam = SteamControllerUSB.shared

    var body: some View {
        // In the editor's test strip, which gives it its title (no box of its own).
        VStack(alignment: .leading, spacing: 8) {
            live
            // Across the strip's whole width, so the last few seconds have room.
            if tester.controllerName != nil { PadTestTimelineView(model: tester.timeline) }
        }
        .frame(maxWidth: .infinity, alignment: .leading)
        .onAppear { tester.family = family }
        .onChange(of: family) { _, f in tester.family = f }
    }

    private var live: some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 6) {
                if let n = tester.controllerName {
                    Text("Testing with \(n)").font(.caption).foregroundStyle(.secondary)
                    if tester.isSteamSource { Text(steam.status).font(.caption).foregroundStyle(.secondary) }
                    if tester.holding.isEmpty {
                        Text("Press buttons to see what the game gets.").font(.callout).foregroundStyle(.secondary)
                    } else {
                        FlowRow {
                            ForEach(tester.holding, id: \.self) { t in
                                Text(tester.title(t)).font(.callout.weight(.medium))
                                    .padding(.horizontal, 7).padding(.vertical, 3)
                                    .background(Capsule().fill(Color.accentColor.opacity(0.3)))
                            }
                        }
                    }
                    if let m = tester.openMenu {
                        Text(m.slice >= 0 ? "Radial menu: choice \(m.slice + 1)" : "Radial menu open — point a stick").font(.callout.weight(.medium)).foregroundStyle(Color.accentColor)
                    }
                    if tester.hasMotion {
                        HStack(spacing: 8) {
                            Text(String(format: "Gyro: %.0f °/s", tester.gyroSpeed)).font(.caption.monospacedDigit()).foregroundStyle(.secondary)
                            Button("Calibrate") { tester.calibrate() }.controlSize(.small)
                                .help("Put the controller down (or hold it very still) for two seconds")
                        }
                    }
                } else {
                    Text("Connect a controller to test the profile here.").font(.callout).foregroundStyle(.secondary)
                }
            }
            Spacer()
            ZStack {
                RoundedRectangle(cornerRadius: 6).fill(Color.secondary.opacity(0.1))
                GeometryReader { g in
                    Circle().fill(Color.accentColor).frame(width: 8, height: 8)
                        .position(x: tester.dot.x * g.size.width, y: tester.dot.y * g.size.height)
                }
            }
            .frame(width: 110, height: 70)
            .help("Mouse movement from the sticks or gyro")
            .accessibilityLabel("Mouse movement preview")
        }
    }
}


/// A controller body: a wide top with rounded shoulders and two grips, no holes.
/// The Steam Controller (2015) seen from the front: the overlay's outline (from PadSight), x −2.02…2.02 right and
/// y −1.8…1 up, stretched to the picture's box.
struct Steam2015Outline: Shape {
    let points: [(CGFloat, CGFloat)]
    static let xRange: ClosedRange<CGFloat> = -2.02...2.02, yRange: ClosedRange<CGFloat> = -1.8...1.0
    /// A point in the outline's units as a fraction of the picture (y down).
    static func place(_ x: CGFloat, _ y: CGFloat) -> CGPoint {
        CGPoint(x: (x - xRange.lowerBound) / (xRange.upperBound - xRange.lowerBound),
                y: (yRange.upperBound - y) / (yRange.upperBound - yRange.lowerBound))
    }
    func path(in r: CGRect) -> Path {
        var path = Path()
        for (i, q) in points.enumerated() {
            let f = Self.place(q.0, q.1), p = CGPoint(x: r.minX + f.x * r.width, y: r.minY + f.y * r.height)
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        path.closeSubpath()
        return path
    }
}

/// The overlay's layout of a controller as fractions of the editor picture's box (x right, y down).
struct ControllerPictureLayout: @unchecked Sendable {   // immutable once made (built and cached on the main actor)
    let layout: OverlayLayout
    let bounds: CGRect                 // the outline's own units (y away from the player)
    var dpad: (centre: CGPoint, size: CGSize, arm: CGSize)?
    var sticks: [CGPoint] = []
    var touchpad: CGRect?
    private var places: [PadProfiles.Input: CGPoint] = [:]

    @MainActor private static var cache: [String: ControllerPictureLayout] = [:]
    @MainActor static func of(_ family: Controllers.Family?) -> ControllerPictureLayout {
        let model: ControllerOverlaySettings.Model = family == .playstation ? .dualShock4 : family == .nintendo ? .switchPro : .xbox
        if let c = cache[model.rawValue] { return c }
        let c = ControllerPictureLayout(OverlayLayout.make(model))
        cache[model.rawValue] = c
        return c
    }

    /// A point in the layout's units (x, and z toward the player) as a fraction of the picture.
    func frac(_ x: Float, _ z: Float) -> CGPoint {
        CGPoint(x: (CGFloat(x) - bounds.minX) / bounds.width, y: (bounds.maxY + CGFloat(z)) / bounds.height)
    }

    init(_ l: OverlayLayout) {
        layout = l; bounds = l.outline.bounds
        var sideSticks: [Int: CGPoint] = [:]
        for part in l.parts {
            switch part {
            case let .button(i, _, at, _): places[i] = frac(at.x, at.y)
            case let .dpad(at, drawn):
                // The picture's D-pad keeps one size across controllers; the overlay draws the Pro's bigger.
                let size = min(drawn, 0.62)
                // Out at the arm tips: the picture's buttons are bigger than the drawing's arms.
                let off = size * 0.42
                let c = frac(at.x, at.y)
                dpad = (c, CGSize(width: CGFloat(size * 1.3) / bounds.width, height: CGFloat(size * 1.3) / bounds.height),
                        CGSize(width: CGFloat(off) / bounds.width, height: CGFloat(off) / bounds.height))
                places[.up] = frac(at.x, at.y - off); places[.down] = frac(at.x, at.y + off)
                places[.left] = frac(at.x - off, at.y); places[.right] = frac(at.x + off, at.y)
            case let .stick(side, at, _): sideSticks[side] = frac(at.x, at.y)
            case let .pad(_, at, shape, _, _):
                if case let .rect(w, h) = shape {
                    let c = frac(at.x, at.y)
                    let fw = CGFloat(w) / bounds.width, fh = CGFloat(h) / bounds.height
                    touchpad = CGRect(x: c.x - fw / 2, y: c.y - fh / 2, width: fw, height: fh)
                }
            case let .grip(i, at, _, _): places[i] = frac(at.x, at.z)
            default: break
            }
        }
        sticks = [sideSticks[0], sideSticks[1]].compactMap { $0 }
    }

    func place(_ i: PadProfiles.Input) -> CGPoint? { places[i] }
}

/// A controller's outline from the overlay's layout, stretched to the picture's box.
struct LayoutOutlineShape: Shape {
    let layout: ControllerPictureLayout
    func path(in r: CGRect) -> Path {
        let b = layout.bounds
        let sx = r.width / b.width, sy = r.height / b.height
        // Its y is away from the player (up); the picture's is down.
        let t = CGAffineTransform(a: sx, b: 0, c: 0, d: -sy, tx: r.minX - b.minX * sx, ty: r.minY + b.maxY * sy)
        return Path(layout.layout.outline.cgPath).applying(t)
    }
}

struct ControllerShape: Shape {
    func path(in r: CGRect) -> Path {
        func p(_ x: CGFloat, _ y: CGFloat) -> CGPoint { CGPoint(x: r.minX + x * r.width, y: r.minY + y * r.height) }
        var path = Path()
        path.move(to: p(0.30, 0.05))
        path.addCurve(to: p(0.70, 0.05), control1: p(0.40, 0.03), control2: p(0.60, 0.03))
        path.addCurve(to: p(0.96, 0.42), control1: p(0.80, 0.07), control2: p(0.94, 0.16))
        path.addCurve(to: p(0.85, 0.98), control1: p(0.99, 0.70), control2: p(0.96, 0.98))
        path.addCurve(to: p(0.70, 0.78), control1: p(0.77, 0.98), control2: p(0.75, 0.84))
        path.addCurve(to: p(0.30, 0.78), control1: p(0.60, 0.69), control2: p(0.40, 0.69))
        path.addCurve(to: p(0.15, 0.98), control1: p(0.25, 0.84), control2: p(0.23, 0.98))
        path.addCurve(to: p(0.04, 0.42), control1: p(0.04, 0.98), control2: p(0.01, 0.70))
        path.addCurve(to: p(0.30, 0.05), control1: p(0.06, 0.16), control2: p(0.20, 0.07))
        path.closeSubpath()
        return path
    }
}

/// A rounded plus: the well the d-pad's buttons sit in.
struct DPadWell: Shape {
    func path(in r: CGRect) -> Path {
        let t = min(r.width, r.height) * 0.36
        var p = Path()
        p.addRoundedRect(in: CGRect(x: r.midX - t / 2, y: r.minY, width: t, height: r.height), cornerSize: CGSize(width: t / 3, height: t / 3))
        p.addRoundedRect(in: CGRect(x: r.minX, y: r.midY - t / 2, width: r.width, height: t), cornerSize: CGSize(width: t / 3, height: t / 3))
        return p
    }
}


/// A controller's buttons and axes from macOS's GameController framework, in the mapping engine's terms.
enum PadGC {
    /// The connected controller's name, to remember choices per controller.
    static var connectedName: String {
        GCController.controllers().first { $0.extendedGamepad != nil }.map { $0.vendorName ?? $0.productCategory } ?? "none"
    }
    /// The connected controller's maker, from the name macOS gives it (a Switch Pro Controller, a DualSense…),
    /// else from the devices' maker codes.
    @MainActor static func connectedFamily() -> Controllers.Family? {
        if SteamControllerUSB.shared.model == .steam2026 { return .steam2026 }
        for c in GCController.controllers() where c.extendedGamepad != nil {
            let n = (c.productCategory + " " + (c.vendorName ?? "")).lowercased()
            if n.contains("switch") || n.contains("joy-con") || n.contains("nintendo") || n.contains("pro controller") { return .nintendo }
            if n.contains("dualsense") || n.contains("dualshock") || n.contains("playstation") || n.contains("ps4") || n.contains("ps5") { return .playstation }
            if n.contains("steam") { return .valve }
            if n.contains("xbox") { return nil }
        }
        return Controllers.connected().compactMap(\.family).first
    }

    /// macOS keeps some buttons for itself (a system gesture): the Home/PS/Guide button opens the Games overlay or
    /// Launchpad, and Create/Share takes screenshots. While the profile in use maps one of them, Nokcandu asks
    /// macOS to leave it to the profile (`preferredSystemGestureState`); otherwise macOS keeps it. `bound` says
    /// whether the profile maps an input (or that Nokcandu's own window is in front, where every button is the
    /// editor's). macOS may still keep a button while another app is in front; a
    /// controller Nokcandu takes from macOS (Controller Settings) never reaches macOS's gestures at all.
    static func systemGestures(_ controllers: [GCController], bound: (PadProfiles.Input) -> Bool) {
        let owners: [(String, PadProfiles.Input)] = [(GCInputButtonHome, .guide), (GCInputButtonOptions, .back), (GCInputButtonShare, .misc)]
        for c in controllers {
            for (name, input) in owners {
                guard let b = c.physicalInputProfile.buttons[name] else { continue }
                let want: GCControllerElement.SystemGestureState = bound(input) ? .disabled : .enabled
                if b.preferredSystemGestureState != want { b.preferredSystemGestureState = want }
            }
        }
    }

    /// The touchpad's two fingers now (DualSense, DualShock 4), each touching or lifted at x, y 0…1 (y down);
    /// nil for a controller without a touchpad. Read from the elements' current state, never from a handler's
    /// arguments: with Nokcandu behind another app, macOS called the touch handlers with a position of 0, 0
    /// (the pad's middle), so every touch landed in the bottom-right zone (GitHub issue 12).
    static func touches(_ c: GCController) -> [ReportPadState.Touch]? {
        let pads = c.physicalInputProfile.allElements.compactMap { $0 as? GCControllerTouchpad }
            .sorted { ($0.localizedName ?? "") < ($1.localizedName ?? "") }
        if !pads.isEmpty {
            return pads.prefix(2).map { tp in
                .init(down: tp.touchState != .up, x: (tp.touchSurface.xAxis.value + 1) / 2, y: (1 - tp.touchSurface.yAxis.value) / 2)
            }
        }
        // Where macOS gives no touchpad element (a DualShock 4, for one), the profile's two finger direction pads:
        // they rest at exactly 0, 0 while no finger is on them.
        let fingers: [GCControllerDirectionPad]
        if let ds = c.extendedGamepad as? GCDualSenseGamepad { fingers = [ds.touchpadPrimary, ds.touchpadSecondary] }
        else if let ds4 = c.extendedGamepad as? GCDualShockGamepad { fingers = [ds4.touchpadPrimary, ds4.touchpadSecondary] }
        else { return nil }
        return fingers.map { p in
            let x = p.xAxis.value, y = p.yAxis.value
            return .init(down: x != 0 || y != 0, x: (x + 1) / 2, y: (1 - y) / 2)
        }
    }

    /// Calls `changed` whenever the touchpad changes (any finger, any way it's reported). The handler only says
    /// that something changed; the state comes from `touches`.
    static func watchTouchpads(_ c: GCController, _ changed: @escaping () -> Void) {
        for tp in c.physicalInputProfile.allElements.compactMap({ $0 as? GCControllerTouchpad }) {
            let report: GCControllerTouchpadHandler = { _, _, _, _, _ in changed() }
            tp.touchDown = report; tp.touchMoved = report; tp.touchUp = report
        }
        if let ds = c.extendedGamepad as? GCDualSenseGamepad {
            ds.touchpadPrimary.valueChangedHandler = { _, _, _ in changed() }; ds.touchpadSecondary.valueChangedHandler = { _, _, _ in changed() }
        } else if let ds4 = c.extendedGamepad as? GCDualShockGamepad {
            ds4.touchpadPrimary.valueChangedHandler = { _, _, _ in changed() }; ds4.touchpadSecondary.valueChangedHandler = { _, _, _ in changed() }
        }
    }

    static func state(_ g: GCExtendedGamepad) -> (buttons: [(PadProfiles.Input, Bool)], axes: [(Int32, Float)]) {
        typealias I = PadProfiles.Input
        var buttons: [(I, Bool)] = [
            (.a, g.buttonA.isPressed), (.b, g.buttonB.isPressed), (.x, g.buttonX.isPressed), (.y, g.buttonY.isPressed),
            (.lb, g.leftShoulder.isPressed), (.rb, g.rightShoulder.isPressed),
            (.ls, g.leftThumbstickButton?.isPressed ?? false), (.rs, g.rightThumbstickButton?.isPressed ?? false),
            (.start, g.buttonMenu.isPressed), (.back, g.buttonOptions?.isPressed ?? false), (.guide, g.buttonHome?.isPressed ?? false),
            (.up, g.dpad.up.isPressed), (.down, g.dpad.down.isPressed), (.left, g.dpad.left.isPressed), (.right, g.dpad.right.isPressed),
        ]
        if let ds = g as? GCDualSenseGamepad { buttons.append((.touchpad, ds.touchpadButton.isPressed)) }
        else if let d4 = g as? GCDualShockGamepad { buttons.append((.touchpad, d4.touchpadButton.isPressed)) }
        if let xb = g as? GCXboxGamepad {
            buttons += [(.paddle1, xb.paddleButton1?.isPressed ?? false), (.paddle2, xb.paddleButton2?.isPressed ?? false),
                        (.paddle3, xb.paddleButton3?.isPressed ?? false), (.paddle4, xb.paddleButton4?.isPressed ?? false),
                        (.misc, xb.buttonShare?.isPressed ?? false)]
        }
        else {
            // Controllers with extra buttons macOS names but GCExtendedGamepad doesn't list (DualSense Edge back
            // paddles and function buttons, a Share or Capture button): by their names, so a controller without
            // them is unaffected.
            var extra: [I: Bool] = [:]
            for (name, b) in g.buttons {
                let n = name.lowercased(), left = n.contains("left"), right = n.contains("right")
                let input: I? = n.contains("paddle") && (left || right) ? (left ? .paddle2 : .paddle1)
                    : n.contains("function") && (left || right) ? (left ? .paddle4 : .paddle3)
                    : n.contains("share") || n.contains("capture") ? .misc : nil
                if let input { extra[input] = (extra[input] ?? false) || b.isPressed }
            }
            buttons += extra.sorted { $0.key.rawValue < $1.key.rawValue }.map { ($0.key, $0.value) }
        }
        let axes: [(Int32, Float)] = [(0, g.leftThumbstick.xAxis.value), (1, -g.leftThumbstick.yAxis.value),
                                      (2, g.rightThumbstick.xAxis.value), (3, -g.rightThumbstick.yAxis.value),
                                      (4, g.leftTrigger.value), (5, g.rightTrigger.value)]
        return (buttons, axes)
    }
}
