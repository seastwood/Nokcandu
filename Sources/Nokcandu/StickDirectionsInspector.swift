import SwiftUI
import NokcanduCore

/// A stick's directions, each on its own: for Four directions, how far each must be pushed, the slice it covers,
/// and whether it presses its mapping or scrolls; for Mouse and Scrolling, each direction's speed and curve.
extension ControllerProfileEditor {
    static let directionSymbols = ["arrow.up", "arrow.down", "arrow.left", "arrow.right"]

    func directionPicker(_ count: Int = 4) -> some View {
        Picker("Direction", selection: $stickDirectionShown) {
            ForEach(0..<count, id: \.self) { i in Label(PadProfiles.Stick.directionNames[i], systemImage: Self.directionSymbols[i]).tag(i) }
        }
        .pickerStyle(.segmented)
    }

    /// Four directions: the diagram, ways, and the chosen direction's activation, slice and scrolling.
    @ViewBuilder func fourDirectionsSection(_ s: Int, _ st: Binding<PadProfiles.Stick>) -> some View {
        let i = min(stickDirectionShown, 3)
        let d = st.wrappedValue.direction(i)
        let set: (PadProfiles.StickDirection) -> Void = { var v = st.wrappedValue; v.setDirection(i, $0); st.wrappedValue = v }
        let dz = st.wrappedValue.deadzone
        let name = PadProfiles.Stick.directionNames[i].lowercased()
        Section {
            Picker("Ways", selection: Binding(get: { st.wrappedValue.fourWays == true }, set: { var v = st.wrappedValue; v.fourWays = $0 ? true : nil; st.wrappedValue = v })) {
                Text("Eight ways (a diagonal presses two)").tag(false)
                Text("Four ways (only the nearest)").tag(true)
            }
            StickDirectionsDiagram(stick: st.wrappedValue, side: s, selected: i, tester: tester) { stickDirectionShown = $0 }
                .frame(height: 170)
                .frame(maxWidth: .infinity)
            directionPicker()
            zoneHeading("Pushing \(name)", symbol: Self.directionSymbols[i],
                        note: d.scrolls == true ? "Scrolls smoothly: slowly just past where it counts, up to its top speed at full push." : "Presses what's set for \(name) below, like a button.")
            Picker("Does", selection: Binding(get: { d.scrolls == true }, set: { var n = d; n.scrolls = $0 ? true : nil; set(n) })) {
                Text("Its mapping").tag(false)
                Text(i < 2 ? "Scrolls \(name)" : "Scrolls \(name) (sideways)").tag(true)
            }
            .pickerStyle(.segmented)
            slider("Counts from", Binding(get: { d.activation ?? (d.scrolls == true ? dz : max(dz, 0.4)) },
                                          set: { var n = d; n.activation = $0; set(n) }), 0.05...0.95, "%.0f%%", scale: 100,
                   info: "How far the stick is pushed before \(name) counts. The ring on the picture shows it.")
            slider("Slice", Binding(get: { d.width ?? (st.wrappedValue.fourWays == true || st.wrappedValue.directionsScroll == true ? 90 : 135) },
                                    set: { var n = d; n.width = ($0).rounded(); set(n) }), 20...180, "%.0f°",
                   info: "How wide a part of the circle \(name) covers. Wider than 90° overlaps its neighbours, so a diagonal presses both (with eight ways); narrower leaves gaps where nothing is pressed.")
            if d.scrolls == true {
                slider("Top speed", Binding(get: { d.scrollSpeed ?? st.wrappedValue.scrollSpeed ?? 20 }, set: { var n = d; n.scrollSpeed = $0; set(n) }), 1...120, "%.0f lines/s",
                       info: "How fast it scrolls with the stick pushed all the way.")
                curveControls(Binding(get: { d.scrollCurve ?? st.wrappedValue.curve }, set: { var n = d; n.scrollCurve = $0; set(n) }), deadzone: d.activation ?? dz)
            }
        } header: { Text("Directions") } footer: {
            VStack(alignment: .leading, spacing: 6) {
                Text("Each direction can be set on its own: how far it's pushed before it counts, how wide its slice is, and whether it presses its mapping or scrolls. Left alone, they work as before.")
                if st.wrappedValue.hasOwnDirections {
                    Button("Reset Directions to Defaults") { var v = st.wrappedValue; v.directionSettings = nil; v.fourWays = nil; v.directionsScroll = nil; st.wrappedValue = v }
                        .buttonStyle(.link)
                }
            }
            .font(.caption).foregroundStyle(.secondary)
        }
    }

    /// Mouse or Scrolling: the same speed and curve every way, or each direction its own.
    @ViewBuilder func perDirectionResponse(_ s: Int, _ st: Binding<PadProfiles.Stick>) -> some View {
        let mouse = st.wrappedValue.mode == .mouse
        let count = mouse ? 4 : 2
        let i = min(stickDirectionShown, count - 1)
        let d = st.wrappedValue.direction(i)
        let set: (PadProfiles.StickDirection) -> Void = { var v = st.wrappedValue; v.setDirection(i, $0); st.wrappedValue = v }
        let baseSpeed = mouse ? st.wrappedValue.speed : st.wrappedValue.scrollSpeed ?? 20
        Section {
            Toggle(mouse ? "Set each direction on its own" : "Set up and down on their own", isOn: Binding(get: { st.wrappedValue.directionsDiffer }, set: { on in
                var v = st.wrappedValue
                for n in 0..<4 {
                    var x = v.direction(n)
                    if mouse { x.mouseSpeed = on ? v.speed : nil; x.mouseCurve = on ? v.curve : nil }
                    else { x.scrollSpeed = on && n < 2 ? v.scrollSpeed ?? 20 : nil; x.scrollCurve = on && n < 2 ? v.curve : nil }
                    v.setDirection(n, x)
                }
                st.wrappedValue = v
            }))
            if st.wrappedValue.directionsDiffer {
                directionPicker(count)
                slider(mouse ? "Speed" : "Top speed", Binding(get: { (mouse ? d.mouseSpeed : d.scrollSpeed) ?? baseSpeed },
                                                             set: { var n = d; if mouse { n.mouseSpeed = $0 } else { n.scrollSpeed = $0 }; set(n) }),
                       mouse ? 200...6000 : 1...120, mouse ? "%.0f /s" : "%.0f lines/s",
                       info: mouse ? "How fast the pointer moves \(PadProfiles.Stick.directionNames[i].lowercased()) with the stick pushed all the way." : "How fast it scrolls \(PadProfiles.Stick.directionNames[i].lowercased()) with the stick pushed all the way.")
                curveControls(Binding(get: { (mouse ? d.mouseCurve : d.scrollCurve) ?? st.wrappedValue.curve },
                                      set: { var n = d; if mouse { n.mouseCurve = $0 } else { n.scrollCurve = $0 }; set(n) }), deadzone: st.wrappedValue.deadzone)
            }
        } header: { Text(mouse ? "Each Direction" : "Up and Down") } footer: {
            Text(mouse ? "Give up, down, left and right a speed and curve each: slower aiming up and down than across, say. A diagonal push mixes them; the direction stays the one you push. Off, every direction uses Speed and Acceleration above."
                       : "Give scrolling up and scrolling down a speed and curve each. Off, both use the speed and curve above.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    /// A curve: the familiar presets, its value, and the graph.
    @ViewBuilder func curveControls(_ c: Binding<Double>, deadzone: Double) -> some View {
        Picker("Curve", selection: Binding(get: { CurvePreset.of(c.wrappedValue) }, set: { if let v = $0.value { c.wrappedValue = v } })) {
            ForEach(CurvePreset.allCases, id: \.self) { Text($0.title).tag($0) }
        }
        slider("Curve amount", c, 0.5...4, "%.2f", info: "How speed rises as the stick is pushed: 1 is straight, higher starts slower for fine control and still reaches full speed, below 1 is quicker off the centre.")
        CurveGraph(power: c.wrappedValue, deadzone: min(0.9, deadzone), boost: 0).frame(height: 70)
    }
}

/// A stick's four directions on a circle: each one's slice and where it starts counting, the one being edited
/// stronger, and (in the test) the stick and the directions it's pressing now. Click a slice to edit it.
struct StickDirectionsDiagram: View {
    let stick: PadProfiles.Stick
    let side: Int
    let selected: Int
    @ObservedObject var tester: PadTester
    let choose: (Int) -> Void

    private static let centres = [0.0, 180, -90, 90]   // degrees clockwise from up: up, down, left, right
    private func width(_ i: Int) -> Double {
        stick.direction(i).width ?? (stick.fourWays == true || stick.directionsScroll == true ? 90 : 135)
    }
    private func activation(_ i: Int) -> Double {
        let d = stick.direction(i)
        return d.activation ?? (d.scrolls == true ? stick.deadzone : max(stick.deadzone, 0.4))
    }

    var body: some View {
        GeometryReader { g in
            let size = min(g.size.width, g.size.height), r = size / 2
            let c = CGPoint(x: g.size.width / 2, y: g.size.height / 2)
            let held = Set(PadProfiles.Input.stickDirections(side).enumerated().filter { tester.pressed.contains($0.element) }.map(\.offset))
            ZStack {
                Circle().fill(Color.primary.opacity(0.05)).frame(width: size, height: size).position(c)
                ForEach(0..<4, id: \.self) { i in
                    let a0 = Self.centres[i] - width(i) / 2, a1 = Self.centres[i] + width(i) / 2
                    let inner = r * activation(i)
                    let scrolls = stick.direction(i).scrolls == true
                    let tint: Color = scrolls ? .teal : .accentColor
                    Path { p in
                        // Angles clockwise from up → SwiftUI's (clockwise from the right).
                        p.addArc(center: c, radius: r, startAngle: .degrees(a0 - 90), endAngle: .degrees(a1 - 90), clockwise: false)
                        p.addArc(center: c, radius: inner, startAngle: .degrees(a1 - 90), endAngle: .degrees(a0 - 90), clockwise: true)
                        p.closeSubpath()
                    }
                    .fill(tint.opacity(held.contains(i) ? 0.75 : i == selected ? 0.4 : 0.16))
                    .overlay(Path { p in
                        p.addArc(center: c, radius: r, startAngle: .degrees(a0 - 90), endAngle: .degrees(a1 - 90), clockwise: false)
                        p.addArc(center: c, radius: inner, startAngle: .degrees(a1 - 90), endAngle: .degrees(a0 - 90), clockwise: true)
                        p.closeSubpath()
                    }.stroke(tint.opacity(i == selected ? 0.9 : 0.35), lineWidth: i == selected ? 1.5 : 0.75))
                    .contentShape(Rectangle())
                    let mid = (Self.centres[i] - 90) * Double.pi / 180, reach = (r + inner) / 2
                    Image(systemName: scrolls ? (i < 2 ? "arrow.up.and.down" : "arrow.left.and.right") : ControllerProfileEditor.directionSymbols[i])
                        .font(.system(size: max(9, size * 0.07), weight: .bold))
                        .foregroundStyle(i == selected || held.contains(i) ? Color.primary : Color.secondary)
                        .position(x: c.x + CGFloat(cos(mid)) * reach, y: c.y + CGFloat(sin(mid)) * reach)
                }
                // The dead zone, and the stick now (from the test).
                Circle().stroke(Color.secondary.opacity(0.5), style: StrokeStyle(lineWidth: 0.75, dash: [2, 2]))
                    .frame(width: size * stick.deadzone, height: size * stick.deadzone).position(c)
                let p = tester.sticks.indices.contains(side) ? tester.sticks[side] : .zero
                Circle().fill(Color.primary).frame(width: 7, height: 7)
                    .position(x: c.x + p.x * r, y: c.y - p.y * r)
            }
            .contentShape(Circle())
            .onTapGesture { location in
                let dx = location.x - c.x, dy = c.y - location.y
                let a = atan2(dx, dy) * 180 / .pi
                let nearest = (0..<4).min { off(a, Self.centres[$0]) < off(a, Self.centres[$1]) } ?? 0
                choose(nearest)
            }
        }
        .accessibilityLabel("Stick directions: each slice is a direction; click one to edit it")
    }
    private func off(_ a: Double, _ c: Double) -> Double { let d = abs(a - c); return d > 180 ? 360 - d : d }
}
