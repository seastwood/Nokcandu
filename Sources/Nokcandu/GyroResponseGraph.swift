import SwiftUI
import NokcanduCore

/// The gyro's response on one graph: turning speed (°/s, stretched at the slow end) across, sensitivity (mouse
/// movement per degree) up. The curve's points can be dragged, added (double-click) and removed (right-click).
/// Steadiness is drawn on the same speeds: "Steady below" (small movements scaled down: the dashed line is what you
/// get) and "Smoothing below" (averaged, fading out by twice that speed), each with a handle to drag. A dot with a
/// short trail shows the controller live while the Test area reads it.
struct GyroResponseGraph: View {
    @Binding var gyro: PadProfiles.Gyro
    @ObservedObject var tester: PadTester
    @State private var trail: [PadTester.GyroReading] = []
    /// How long the live trail lasts.
    static let trailSeconds = 1.5
    @State private var dragging: Int?
    /// While dragging, the graph works on this copy and saves it once when the drag ends: saving every step
    /// recompiled the profile and restarted the live test dozens of times a second, which made dragging lag.
    @State private var draft: PadProfiles.Gyro?
    /// Dragging the line itself (not a dot): the point it's moving (a sensitivity curve), -1 for a stick's bend,
    /// nil before the drag is known to have started on the line.
    @State private var lineDrag: Int?
    @State private var lineDragMissed = false

    typealias Point = PadProfiles.GyroCurvePoint

    /// What the graph shows: the copy being dragged, else the profile's own.
    private var shown: PadProfiles.Gyro { draft ?? gyro }
    /// Gyro as a stick: the graph shows how far the stick is pushed (%) at each turning speed, from Least push at
    /// a standstill to all the way at Full push. Two handles: drag the left one up or down, the right one along.
    private var isStick: Bool { shown.output == .leftStick || shown.output == .rightStick }
    private var stickCurve: Double { min(4, max(0.25, shown.stickCurve ?? 1)) }
    private func stickPush(_ v: Double) -> Double {
        guard v > 0.5 else { return 0 }
        return shown.stickMinimum + (1 - shown.stickMinimum) * pow(min(1, v / max(1, shown.stickFullSpeed)), stickCurve)
    }
    /// The line drawn: sensitivity (mouse) or push % (stick) at a speed.
    private func curveValue(_ v: Double) -> Double { isStick ? (v <= 0.5 ? shown.stickMinimum : stickPush(v)) * 100 : shown.sensitivity(atSpeed: v) }
    /// What you get after Steady below scales the movement down.
    private func gotValue(_ v: Double) -> Double {
        isStick ? stickPush(v * shown.steadinessKept(atSpeed: v)) * 100 : shown.sensitivity(atSpeed: v) * shown.steadinessKept(atSpeed: v)
    }
    private var points: [Point] {
        isStick ? [Point(speed: 0, sensitivity: shown.stickMinimum * 100), Point(speed: shown.stickFullSpeed, sensitivity: 100)] : shown.responseCurve
    }
    private var maxSpeed: Double { max(400, (points.last?.speed ?? 0) * (isStick ? 1.3 : 1.15)) }
    private var maxSens: Double { isStick ? 110 : max(10, (points.map(\.sensitivity).max() ?? 8) * 1.3) }
    private let inset = EdgeInsets(top: 22, leading: 34, bottom: 36, trailing: 14)

    // Speed is shown on a square-root scale so 0–20 °/s (where steadiness lives) gets room next to 400 °/s.
    private func x(_ v: Double, _ w: CGFloat) -> CGFloat { inset.leading + CGFloat(sqrt(max(0, v) / maxSpeed)) * (w - inset.leading - inset.trailing) }
    private func speed(atX px: CGFloat, _ w: CGFloat) -> Double { let f = Double((px - inset.leading) / (w - inset.leading - inset.trailing)); return max(0, min(1, f)) * max(0, min(1, f)) * maxSpeed }
    private func y(_ s: Double, _ h: CGFloat) -> CGFloat { h - inset.bottom - CGFloat(max(0, s) / maxSens) * (h - inset.top - inset.bottom) }
    private func sens(atY py: CGFloat, _ h: CGFloat) -> Double { max(0, Double((h - inset.bottom - py) / (h - inset.top - inset.bottom)) * maxSens) }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                ZStack(alignment: .topLeading) {
                    Canvas { ctx, _ in draw(ctx, w, h) }
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 2)
                            .onChanged { d in dragLine(from: d.startLocation, to: d.location, w, h) }
                            .onEnded { _ in lineDrag = nil; lineDragMissed = false; dragging = nil; commit() })
                    // Steadiness handles: drag the edge of each zone along the speeds.
                    zoneHandle(value: shown.tightening, label: "Steady below", color: .orange, w: w, h: h) { v in change { $0.tightening = (v * 10).rounded() / 10 } }
                    zoneHandle(value: shown.smoothing, label: "Smoothing below", color: .teal, w: w, h: h) { v in change { $0.smoothing = (v * 10).rounded() / 10 } }
                    ForEach(Array(points.enumerated()), id: \.offset) { i, p in
                        Circle().fill(dragging == i ? Color.accentColor : Color.primary.opacity(0.85))
                            .overlay(Circle().stroke(Color.accentColor, lineWidth: 2))
                            .frame(width: 11, height: 11)
                            .position(x: x(p.speed, w), y: y(p.sensitivity, h))
                            .gesture(DragGesture(minimumDistance: 0)
                                .onChanged { d in dragging = i; move(i, to: d.location, w, h) }
                                .onEnded { _ in dragging = nil; commit() })
                            .contextMenu {
                                Button("Remove Point") { remove(i) }.disabled(points.count <= 2 || isStick)
                            }
                            .help(isStick ? (i == 0 ? String(format: "Least push: %.0f%%. Drag up or down.", p.sensitivity) : String(format: "Full push at %.0f °/s. Drag left or right.", p.speed))
                                  : String(format: "%.0f °/s → %.1f per degree. Drag to move, right-click to remove.", p.speed, p.sensitivity))
                    }
                }
                .contentShape(Rectangle())
                .onTapGesture(count: 2) { at in if !isStick { add(at, w, h) } }
            }
            .frame(height: 224)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.04)))
            .accessibilityLabel("Gyro response graph")
            legend
            Text(isStick ? "Drag the line up or down to bend it; drag the dots for least push and full push."
                         : "Drag the line up or down anywhere to reshape it there (it adds a point), or drag the dots. Double-click to add a point, right-click one to remove it.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
        .onReceive(tester.$gyroReading) { r in
            guard r.at > 0 else { return }
            // Shown eased (about 80 ms): the raw speed changes sharply from one reading to the next, so the dot
            // jumped about. Only the picture is eased; the profile uses every reading as it comes.
            var shown = r
            if let prev = trail.last, r.at > prev.at, r.at - prev.at < 0.5 {
                let k = 1 - exp(-(r.at - prev.at) / 0.08)
                shown.speed = prev.speed + (r.speed - prev.speed) * k
                shown.sensitivity = prev.sensitivity + (r.sensitivity - prev.sensitivity) * k
                shown.steadied = prev.steadied + (r.steadied - prev.steadied) * k
            }
            trail.append(shown)
            trail.removeAll { r.at - $0.at > Self.trailSeconds }
        }
    }

    private func key(_ title: String, _ swatch: some View) -> some View {
        HStack(spacing: 4) { swatch; Text(title) }
    }
    private var legend: some View {
        let live = trail.last
        return VStack(alignment: .leading, spacing: 4) {
        HStack(spacing: 12) {
            key(isStick ? "Stick push" : "Sensitivity curve", Capsule().fill(Color.accentColor).frame(width: 14, height: 3))
            if shown.tightening > 0 {
                key("Steady below", RoundedRectangle(cornerRadius: 2).fill(Color.orange.opacity(0.5)).frame(width: 10, height: 10))
                key("What you get", Path { $0.move(to: .init(x: 0, y: 1.5)); $0.addLine(to: .init(x: 14, y: 1.5)) }
                        .stroke(Color.orange, style: StrokeStyle(lineWidth: 1.5, dash: [3, 2])).frame(width: 14, height: 3))
            }
            if shown.smoothing > 0 {
                key("Smoothing below", RoundedRectangle(cornerRadius: 2).fill(Color.teal.opacity(0.5)).frame(width: 10, height: 10))
            }
            key("Controller now", Circle().fill(Color.pink).frame(width: 8, height: 8))
        }
        HStack(spacing: 12) {
            if let r = live, (trail.last?.at ?? 0) > 0 {
                Text(String(format: isStick ? "Now: %.0f °/s → stick pushed %.0f%%" : "Now: %.0f °/s → %.1f per degree", r.speed, gotValue(r.speed)))
                    .monospacedDigit()
            } else {
                Text("Move the controller to see where it is on the curve.")
            }
            Spacer()
            if shown.filter == true {
                Label("Smart smoothing on", systemImage: "waveform.path").foregroundStyle(.purple)
                    .help("The One Euro filter smooths slow, steady turning and steps aside as you speed up. It works on how quickly your speed changes, so it isn't a line on this graph; set it below.")
            }
        }
        }
        .font(.caption).foregroundStyle(.secondary)
    }

    private func draw(_ ctx: GraphicsContext, _ w: CGFloat, _ h: CGFloat) {
        let left = inset.leading, right = w - inset.trailing, top = inset.top, bottom = h - inset.bottom
        // Grid and labels.
        for v in [0.0, 5, 20, 50, 100, 200, 400, 800] where v <= maxSpeed {
            let px = x(v, w)
            ctx.stroke(Path { $0.move(to: CGPoint(x: px, y: top)); $0.addLine(to: CGPoint(x: px, y: bottom)) }, with: .color(.primary.opacity(0.07)))
            ctx.draw(Text("\(Int(v))").font(.system(size: 9)).foregroundStyle(.secondary), at: CGPoint(x: px, y: bottom + 9))
        }
        // The axis title has a line of its own below the speeds, so it never covers one.
        ctx.draw(Text("Turning speed (°/s)").font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary), at: CGPoint(x: (left + right) / 2, y: bottom + 24))
        ctx.draw(Text(isStick ? "Stick push (%)" : "Sensitivity (movement per degree)").font(.system(size: 9, weight: .medium)).foregroundStyle(.secondary), at: CGPoint(x: left - 28, y: 9), anchor: .leading)
        let step = niceStep(maxSens)
        for s in stride(from: 0.0, through: maxSens, by: step) {
            let py = y(s, h)
            ctx.stroke(Path { $0.move(to: CGPoint(x: left, y: py)); $0.addLine(to: CGPoint(x: right, y: py)) }, with: .color(.primary.opacity(0.07)))
            ctx.draw(Text(s == s.rounded() ? "\(Int(s))" : String(format: "%.1f", s)).font(.system(size: 9)).foregroundStyle(.secondary),
                     at: CGPoint(x: left - 4, y: py), anchor: .trailing)
        }
        // Steadiness zones.
        if shown.smoothing > 0 {
            let a = x(0, w), b = x(shown.smoothing, w), c = x(2 * shown.smoothing, w)
            ctx.fill(Path(CGRect(x: a, y: top, width: b - a, height: bottom - top)), with: .color(.teal.opacity(0.14)))
            ctx.fill(Path(CGRect(x: b, y: top, width: c - b, height: bottom - top)),
                     with: .linearGradient(Gradient(colors: [.teal.opacity(0.14), .teal.opacity(0)]), startPoint: CGPoint(x: b, y: 0), endPoint: CGPoint(x: c, y: 0)))
        }
        if shown.tightening > 0 {
            let a = x(0, w), b = x(shown.tightening, w)
            ctx.fill(Path(CGRect(x: a, y: top, width: b - a, height: bottom - top)), with: .color(.orange.opacity(0.16)))
        }
        // The curve.
        var curve = Path()
        let samples = 120
        for i in 0...samples {
            let f = Double(i) / Double(samples), v = f * f * maxSpeed
            let p = CGPoint(x: x(v, w), y: y(curveValue(v), h))
            if i == 0 { curve.move(to: p) } else { curve.addLine(to: p) }
        }
        ctx.stroke(curve, with: .color(.accentColor), lineWidth: 2)
        // What you get after Steady below: small movements scaled down.
        if shown.tightening > 0 {
            var eff = Path()
            for i in 0...60 {
                let v = shown.tightening * Double(i) / 60
                let p = CGPoint(x: x(v, w), y: y(gotValue(v), h))
                if i == 0 { eff.move(to: p) } else { eff.addLine(to: p) }
            }
            ctx.stroke(eff, with: .color(.orange), style: StrokeStyle(lineWidth: 1.5, dash: [4, 3]))
        }
        // Live: a fading trail and the dot.
        if let last = trail.last {
            // A line that fades and thins with age, so the path reads as one motion rather than scattered dots.
            for (a, b) in zip(trail, trail.dropFirst()) {
                let age = last.at - b.at, f = max(0, 1 - age / Self.trailSeconds)
                var seg = Path()
                seg.move(to: CGPoint(x: x(a.speed, w), y: y(gotValue(a.speed), h)))
                seg.addLine(to: CGPoint(x: x(b.speed, w), y: y(gotValue(b.speed), h)))
                ctx.stroke(seg, with: .color(.pink.opacity(f * f * 0.7)), style: StrokeStyle(lineWidth: 1 + 3 * f, lineCap: .round))
            }
            let p = CGPoint(x: x(last.speed, w), y: y(gotValue(last.speed), h))
            ctx.fill(Path(ellipseIn: CGRect(x: p.x - 5, y: p.y - 5, width: 10, height: 10)), with: .color(.pink))
        }
    }

    /// A zone's edge, labelled with its setting, with a handle to drag. Nothing is drawn while the zone is off
    /// (0): turn it on with its slider below.
    @ViewBuilder
    private func zoneHandle(value: Double, label: String, color: Color, w: CGFloat, h: CGFloat, set: @escaping (Double) -> Void) -> some View {
        if value > 0 {
            let px = x(value, w), top = inset.top, height = h - inset.top - inset.bottom
            let row: CGFloat = label == "Smoothing below" ? 0 : 18
            VStack(alignment: .leading, spacing: 0) {
                Text(String(format: "%@ %.1f °/s", label, value)).font(.system(size: 9, weight: .semibold))
                    .padding(.horizontal, 5).padding(.vertical, 2)
                    .background(RoundedRectangle(cornerRadius: 4).fill(color.opacity(0.9)))
                    .foregroundStyle(.white)
                    .fixedSize()
                    .padding(.top, row + 2)
                Spacer(minLength: 0)
            }
            .frame(width: 1, height: height, alignment: .topLeading)
            .background(Rectangle().fill(color).frame(width: 2))
            .contentShape(Rectangle().inset(by: -6))
            .position(x: px, y: top + height / 2)
            .gesture(DragGesture(minimumDistance: 0).onChanged { d in
                let v = speed(atX: d.location.x, w)
                set(min(label == "Smoothing below" ? 20 : 10, v < 0.3 ? 0 : v))
            }.onEnded { _ in commit() })
            .help(label == "Smoothing below"
                  ? "Movements slower than this are averaged for steadier aim (the teal zone), fading out by twice this speed. Drag the line; drag it to 0 to turn it off."
                  : "Movements slower than this are scaled down as hand shake (the orange zone); the dashed line is the sensitivity you actually get there. Drag the line; drag it to 0 to turn it off.")
        }
    }

    private func niceStep(_ m: Double) -> Double { m <= 12 ? 2 : m <= 30 ? 5 : m <= 60 ? 10 : m <= 150 ? 25 : 50 }

    /// Changes the working copy (the drag's); `commit` saves it to the profile.
    private func change(_ f: (inout PadProfiles.Gyro) -> Void) {
        var g = draft ?? gyro
        f(&g)
        draft = g
    }
    private func commit() {
        if let d = draft, d != gyro { gyro = d }
        draft = nil
    }
    private func edit(_ change: (inout [Point]) -> Void) {
        var pts = points
        change(&pts)
        self.change { $0.curve = Point.cleaned(pts); $0.fastSensitivity = nil }
    }
    private func move(_ i: Int, to loc: CGPoint, _ w: CGFloat, _ h: CGFloat) {
        if isStick {
            if i == 0 { let m = min(0.5, max(0, sens(atY: loc.y, h) / 100)); change { $0.stickMinimum = (m * 100).rounded() / 100 } }
            else { let v = min(720, max(30, speed(atX: loc.x, w))); change { $0.stickFullSpeed = v.rounded() } }
            return
        }
        let pts = points
        guard pts.indices.contains(i) else { return }
        let lo = i > 0 ? pts[i - 1].speed + 1 : 0
        let hi = i < pts.count - 1 ? pts[i + 1].speed - 1 : maxSpeed * 1.5
        let v = i == 0 && pts.count > 1 && loc.x <= x(0.5, w) ? 0 : min(hi, max(lo, speed(atX: loc.x, w)))
        let s = (sens(atY: loc.y, h) * 10).rounded() / 10
        edit { $0[i] = Point(speed: v.rounded(), sensitivity: max(0.1, s)) }
    }
    /// Grabbing the line anywhere and moving it: a stick's curve bends through the pointer; a sensitivity curve
    /// gets a point where it was grabbed (or uses the one there), which then follows the pointer.
    private func dragLine(from start: CGPoint, to loc: CGPoint, _ w: CGFloat, _ h: CGFloat) {
        if lineDrag == nil {
            guard !lineDragMissed else { return }
            let v0 = speed(atX: start.x, w)
            guard abs(start.y - y(curveValue(v0), h)) <= 14 else { lineDragMissed = true; return }
            if isStick { lineDrag = -1 }
            else {
                let vr = v0.rounded()
                if let near = points.firstIndex(where: { abs(x($0.speed, w) - start.x) < 8 }) { lineDrag = near }
                else if points.count < Point.maxPoints, !points.contains(where: { abs($0.speed - vr) < 1 }) {
                    edit { $0.append(Point(speed: vr, sensitivity: max(0.1, (shown.sensitivity(atSpeed: vr) * 10).rounded() / 10))); $0.sort { $0.speed < $1.speed } }
                    lineDrag = points.firstIndex { abs($0.speed - vr) < 0.5 }
                } else { lineDragMissed = true; return }
            }
        }
        guard let i = lineDrag else { return }
        if i >= 0 { dragging = i; move(i, to: CGPoint(x: x(points.indices.contains(i) ? points[i].speed : 0, w), y: loc.y), w, h); return }
        // The stick's curve through the pointer: least + (1 − least)·m^c = push, at m of the way to Full push.
        let full = max(1, shown.stickFullSpeed), least = shown.stickMinimum
        let m = min(0.97, max(0.03, speed(atX: start.x, w) / full))
        let target = min(0.99, max(least + 0.005, sens(atY: loc.y, h) / 100))
        let c = min(4, max(0.25, log((target - least) / (1 - least)) / log(m)))
        change { $0.stickCurve = abs(c - 1) < 0.02 ? nil : (c * 100).rounded() / 100 }
    }
    private func add(_ loc: CGPoint, _ w: CGFloat, _ h: CGFloat) {
        guard points.count < Point.maxPoints else { return }
        let v = speed(atX: loc.x, w).rounded()
        guard !points.contains(where: { abs($0.speed - v) < 1 }) else { return }
        edit { $0.append(Point(speed: v, sensitivity: max(0.1, (sens(atY: loc.y, h) * 10).rounded() / 10))) }
        commit()
    }
    private func remove(_ i: Int) {
        guard points.count > 2 else { return }
        edit { $0.remove(at: i) }
        commit()
    }
}
