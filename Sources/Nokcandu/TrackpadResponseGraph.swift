// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import NokcanduCore

/// A trackpad's response to finger speed on one graph, with handles to drag, for the behaviours that have one:
/// - Mouse-like stick: how far the stick tilts (%) at each finger speed (pad widths a second). Handles: Least tilt
///   (up and down, at the start), the curve's bend (up and down, halfway) and Full tilt at (along).
/// - Trackpad mouse and trackball: how much the pointer's movement is multiplied by Acceleration at each speed.
///   Handles: the boost (up and down) at Full acceleration at (along).
/// Drawn from the same formulas the controller runs (PadVelocityStick.vector, PadSteamTrackpad.accelerationGain).
/// While dragging, the graph works on a copy and saves once on release, like the profile's sliders.
struct TrackpadResponseGraph: View {
    @Binding var settings: PadSteamTrackpadSettings
    @State private var draft: PadSteamTrackpadSettings?
    @State private var dragging: String?
    /// Grabbing the line itself: true once a drag is known to have started on it, false if it didn't.
    @State private var lineDrag: Bool?

    private var shown: PadSteamTrackpadSettings { draft ?? settings }
    private var isStick: Bool { shown.mode == .velocityStick }
    private let inset = EdgeInsets(top: 18, leading: 40, bottom: 34, trailing: 16)

    // MARK: The curves (the controller's own formulas)

    private var full: Double { isStick ? PadVelocityStick.fullSpeed(shown) : (shown.accelerationSpeed ?? PadSteamTrackpadSettings.defaultAccelerationSpeed) }
    private var maxSpeed: Double { max(2, full * 1.6) }
    private var amount: Double { shown.acceleration ?? 0 }
    private var curve: Double { min(4, max(0.25, shown.velocityCurve ?? 1)) }
    private var least: Double { min(0.6, max(0, shown.velocityMinimum ?? 0)) }
    /// Tilt 0…1 (stick) or gain 1… (mouse) at a finger speed.
    private func value(_ v: Double) -> Double {
        if isStick {
            let m = min(1, v / full)
            return m < 0.02 ? 0 : least + (1 - least) * pow(m, curve)
        }
        return PadSteamTrackpad.accelerationGain(speed: v, amount: amount, full: full, curve: shown.accelerationCurve)
    }
    private var maxValue: Double { isStick ? 1.1 : max(2, 1 + amount * 1.25) }
    private var minValue: Double { isStick ? 0 : 1 }

    private func x(_ v: Double, _ w: CGFloat) -> CGFloat { inset.leading + CGFloat(min(1, max(0, v / maxSpeed))) * (w - inset.leading - inset.trailing) }
    private func speed(atX px: CGFloat, _ w: CGFloat) -> Double { max(0, Double((px - inset.leading) / (w - inset.leading - inset.trailing))) * maxSpeed }
    private func y(_ s: Double, _ h: CGFloat) -> CGFloat { h - inset.bottom - CGFloat((s - minValue) / (maxValue - minValue)) * (h - inset.top - inset.bottom) }
    private func value(atY py: CGFloat, _ h: CGFloat) -> Double { minValue + Double((h - inset.bottom - py) / (h - inset.top - inset.bottom)) * (maxValue - minValue) }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                let w = geo.size.width, h = geo.size.height
                ZStack(alignment: .topLeading) {
                    Canvas { ctx, _ in draw(ctx, w, h) }
                        .contentShape(Rectangle())
                        .gesture(DragGesture(minimumDistance: 2)
                            .onChanged { d in
                                if lineDrag == nil { lineDrag = abs(d.startLocation.y - y(value(speed(atX: d.startLocation.x, w)), h)) <= 14 }
                                if lineDrag == true { bend(at: speed(atX: d.startLocation.x, w), to: d.location.y, h) }
                            }
                            .onEnded { _ in lineDrag = nil; commit() })
                    ForEach(handles(w, h), id: \.id) { hd in
                        Circle().fill(dragging == hd.id ? Color.accentColor : Color.primary.opacity(0.85))
                            .overlay(Circle().stroke(Color.accentColor, lineWidth: 2))
                            .frame(width: 11, height: 11)
                            .position(hd.at)
                            .gesture(DragGesture(minimumDistance: 0)
                                .onChanged { d in dragging = hd.id; drag(hd.id, to: d.location, w, h) }
                                .onEnded { _ in dragging = nil; commit() })
                            .help(hd.help)
                    }
                }
            }
            .frame(height: 170)
            Text(isStick ? "The stick's tilt for each finger speed. Drag the line up or down to bend it, or the dots: least tilt (left), the bend (middle), full tilt (right)."
                         : "How much faster than your sensitivity the pointer goes, for each finger speed. Drag the dot up for more acceleration and along for where it's all reached; drag the line up or down to change how it builds.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
        }
    }

    private struct Handle { let id: String; let at: CGPoint; let help: String }
    private func handles(_ w: CGFloat, _ h: CGFloat) -> [Handle] {
        if isStick {
            return [
                Handle(id: "least", at: CGPoint(x: x(full * 0.02, w), y: y(least, h)), help: String(format: "Least tilt %.0f%%. Drag up or down.", least * 100)),
                Handle(id: "bend", at: CGPoint(x: x(full / 2, w), y: y(value(full / 2), h)), help: String(format: "Response curve %.2f. Drag up for quicker off the centre, down for finer slow aim.", curve)),
                Handle(id: "full", at: CGPoint(x: x(full, w), y: y(1, h)), help: String(format: "Full tilt at %.1f pad widths a second. Drag left or right.", full)),
            ]
        }
        return [Handle(id: "accel", at: CGPoint(x: x(full, w), y: y(1 + amount, h)),
                       help: String(format: "+%.0f%% at %.1f pad widths a second. Drag up or down for the amount, left or right for the speed.", amount * 100, full))]
    }

    private func drag(_ id: String, to p: CGPoint, _ w: CGFloat, _ h: CGFloat) {
        var s = shown
        switch id {
        case "least":
            let v = min(0.5, max(0, value(atY: p.y, h)))
            s.velocityMinimum = v < 0.005 ? nil : (v * 100).rounded() / 100
        case "bend":
            // The curve through the dragged height halfway to full tilt: least + (1 − least)·0.5^c = y.
            let target = min(0.98, max(least + 0.01, value(atY: p.y, h)))
            let c = log((target - least) / (1 - least)) / log(0.5)
            let clamped = min(3, max(0.5, c))
            s.velocityCurve = abs(clamped - 1) < 0.02 ? nil : (clamped * 100).rounded() / 100
        case "full":
            s.velocityFullSpeed = (min(6, max(0.2, speed(atX: p.x, w))) * 10).rounded() / 10
        default:
            let a = min(3, max(0, value(atY: p.y, h) - 1))
            s.acceleration = a < 0.02 ? nil : (a * 100).rounded() / 100
            s.accelerationSpeed = (min(10, max(0.5, speed(atX: p.x, w))) * 10).rounded() / 10
        }
        draft = s
    }
    /// The line bent through the pointer at a finger speed: the stick's response curve, or how the acceleration
    /// builds (its curve), solved so the line passes through where it's dragged.
    private func bend(at v: Double, to py: CGFloat, _ h: CGFloat) {
        var s = shown
        let m = min(0.97, max(0.03, v / full))
        if isStick {
            let target = min(0.99, max(least + 0.005, value(atY: py, h)))
            let c = min(3, max(0.5, log((target - least) / (1 - least)) / log(m)))
            s.velocityCurve = abs(c - 1) < 0.02 ? nil : (c * 100).rounded() / 100
        } else {
            guard amount > 0 else { return }
            // Undo the smooth rise: the share of the boost wanted here, then the curve that reaches it at m.
            let share = min(0.99, max(0.01, (value(atY: py, h) - 1) / amount))
            let u = 0.5 - sin(asin(1 - 2 * share) / 3)
            let c = min(4, max(0.25, log(u) / log(m)))
            s.accelerationCurve = abs(c - 1) < 0.02 ? nil : (c * 100).rounded() / 100
        }
        draft = s
    }
    private func commit() {
        if let d = draft, d != settings { settings = d }
        draft = nil
    }

    private func draw(_ ctx: GraphicsContext, _ w: CGFloat, _ h: CGFloat) {
        let left = inset.leading, right = w - inset.trailing, top = inset.top, bottom = h - inset.bottom
        ctx.fill(Path(CGRect(x: left, y: top, width: right - left, height: bottom - top)), with: .color(.primary.opacity(0.04)))
        // Grid and labels.
        let ys: [Double] = isStick ? [0, 0.25, 0.5, 0.75, 1] : stride(from: 1.0, through: maxValue, by: maxValue > 3 ? 1 : 0.5).map { $0 }
        for v in ys {
            var line = Path(); line.move(to: CGPoint(x: left, y: y(v, h))); line.addLine(to: CGPoint(x: right, y: y(v, h)))
            ctx.stroke(line, with: .color(.primary.opacity(0.08)), lineWidth: 1)
            ctx.draw(Text(isStick ? "\(Int(v * 100))%" : String(format: "%g×", v)).font(.caption2).foregroundColor(.secondary),
                     at: CGPoint(x: left - 4, y: y(v, h)), anchor: .trailing)
        }
        let step = maxSpeed > 8 ? 2.0 : maxSpeed > 4 ? 1.0 : 0.5
        for v in stride(from: 0.0, through: maxSpeed, by: step) {
            ctx.draw(Text(String(format: "%g", v)).font(.caption2).foregroundColor(.secondary), at: CGPoint(x: x(v, w), y: bottom + 3), anchor: .top)
        }
        ctx.draw(Text("Finger speed (pad widths a second)").font(.caption2).foregroundColor(.secondary), at: CGPoint(x: (left + right) / 2, y: h - 2), anchor: .bottom)
        ctx.draw(Text(isStick ? "Stick tilt" : "Movement ×").font(.caption2).foregroundColor(.secondary), at: CGPoint(x: left + 4, y: 2), anchor: .topLeading)
        // Full tilt / full acceleration: a dashed line at its speed.
        var mark = Path(); mark.move(to: CGPoint(x: x(full, w), y: top)); mark.addLine(to: CGPoint(x: x(full, w), y: bottom))
        ctx.stroke(mark, with: .color(.accentColor.opacity(0.35)), style: StrokeStyle(lineWidth: 1, dash: [3, 3]))
        // The curve.
        var path = Path()
        let n = 120
        for i in 0...n {
            let v = maxSpeed * Double(i) / Double(n)
            let p = CGPoint(x: x(v, w), y: y(value(v), h))
            if i == 0 { path.move(to: p) } else { path.addLine(to: p) }
        }
        ctx.stroke(path, with: .color(.accentColor), style: StrokeStyle(lineWidth: 2, lineCap: .round, lineJoin: .round))
    }
}
