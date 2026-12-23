import SwiftUI
import NokcanduCore

/// A PlayStation touchpad on the controller picture, worked as a trackpad: its zones, edge band, directions and
/// stick area, drawn to scale (the touchpad's own units: −1…1 across, −aspect…aspect up), each lit while held.
struct TouchpadFace: View {
    let settings: PadSteamTrackpadSettings
    let held: Set<PadProfiles.Input>
    var label: (PadProfiles.Input) -> String? = { _ in nil }
    /// The colour each input's mapping is drawn in, as on the rest of the picture (the layer it comes from).
    var color: (PadProfiles.Input) -> Color = { _ in .accentColor }
    let size: CGSize

    private var aspect: Double { PadTouchpadSurface.aspect }
    /// A touchpad point (its own units, y up) on the picture.
    private func at(_ x: Double, _ y: Double) -> CGPoint {
        CGPoint(x: (x + 1) / 2 * size.width, y: (aspect - y) / (2 * aspect) * size.height)
    }
    private func box(_ r: Double) -> CGRect {
        let a = at(-r, r * aspect), b = at(r, -r * aspect)
        return CGRect(x: a.x, y: a.y, width: b.x - a.x, height: b.y - a.y)
    }
    private func shown(_ i: PadProfiles.Input) -> String? { label(i).flatMap { $0 == "—" ? nil : $0 } }
    private var fontSize: CGFloat { max(7, size.height * 0.16) }
    private var font: Font { .system(size: fontSize, weight: .bold) }

    var body: some View {
        let s = PadTouchpadSurface.shaped(settings)
        let edge = PadSteamPadZones.edgeSize(s)
        ZStack(alignment: .topLeading) {
            if edge > 0 {
                let lit = held.contains(.lpedge)
                Rectangle().path(in: CGRect(origin: .zero, size: size))
                    .subtracting(Rectangle().path(in: box(1 - edge)))
                    .fill(color(.lpedge).opacity(lit ? 0.55 : 0.2))
                Rectangle().path(in: box(1 - edge)).stroke(Color.primary.opacity(0.3), style: StrokeStyle(lineWidth: 0.75, dash: [2, 2]))
            }
            if s.mode == .stick || s.mode == .directions {
                let dead = s.mode == .stick ? PadSteamPadStick.deadzone(s) : PadSteamPadZones.deadzone(s)
                Rectangle().path(in: box(dead)).stroke(Color.primary.opacity(0.35), lineWidth: 0.75)
                Path { p in p.move(to: at(-1, 0)); p.addLine(to: at(1, 0)); p.move(to: at(0, -aspect)); p.addLine(to: at(0, aspect)) }
                    .stroke(Color.primary.opacity(0.2), lineWidth: 0.75)
            }
            if s.mode == .dial {
                Path { p in p.addEllipse(in: CGRect(x: at(-0.3, 0).x, y: at(0, 0.3).y, width: at(0.3, 0).x - at(-0.3, 0).x, height: at(0, -0.3).y - at(0, 0.3).y)) }
                    .stroke(Color.primary.opacity(0.3), style: StrokeStyle(lineWidth: 1.2, dash: [4, 3]))
            }
            if let layout = s.zoneLayout, layout != .off { zoneLines(layout) }
            if s.mode == .directions {
                let d = PadProfiles.Input.padDirections(0)
                let places = [at(0, aspect * 0.62), at(0, -aspect * 0.62), at(-0.62, 0), at(0.62, 0)]
                ForEach(0..<4, id: \.self) { n in
                    tag(shown(d[n]) ?? ["▲", "▼", "◀", "▶"][n], lit: held.contains(d[n]), color: color(d[n])).position(places[n])
                }
            }
            Text(modeName(s.mode)).font(.system(size: max(6, size.height * 0.12))).foregroundStyle(.secondary)
                .position(x: size.width / 2, y: size.height - max(6, size.height * 0.1))
        }
        .frame(width: size.width, height: size.height)
        .clipShape(RoundedRectangle(cornerRadius: 8))
        .allowsHitTesting(false)
        .accessibilityHidden(true)
    }

    private func modeName(_ m: PadSteamTrackpadSettings.Mode) -> String {
        switch m {
        case .existing: ""; case .mouse: "Mouse"; case .trackball: "Trackball"; case .directions: "Directions"; case .stick: "Stick"
        case .velocityStick: "Mouse-like stick"; case .dial: "Scroll wheel"; case .absolute: "Absolute"; case .gestures: "Gestures"; case .buttons: "Buttons"
        }
    }

    private func tag(_ text: String, lit: Bool, color: Color) -> some View {
        Text(hint: text, size: fontSize).font(font).lineLimit(1).fixedSize()
            .foregroundStyle(lit ? color.inkOnFill : color.layerText)
            .padding(.horizontal, 2)
            .background(Capsule().fill(lit ? color : Color.black.opacity(0.4)))
    }

    @ViewBuilder private func zoneLines(_ layout: PadSteamZoneLayout) -> some View {
        Path { p in
            func line(_ a: CGPoint, _ b: CGPoint) { p.move(to: a); p.addLine(to: b) }
            switch layout {
            case .off: break
            case .leftRight: line(at(0, aspect), at(0, -aspect))
            case .topBottom: line(at(-1, 0), at(1, 0))
            case .quadrants: line(at(0, aspect), at(0, -aspect)); line(at(-1, 0), at(1, 0))
            case .cross:
                let c = 0.35
                p.addEllipse(in: CGRect(x: at(-c, 0).x, y: at(0, c).y, width: at(c, 0).x - at(-c, 0).x, height: at(0, -c).y - at(0, c).y))
                // Sides and top/bottom meet on the diagonals (|y| = |x|), out to the touchpad's corners.
                for (dx, dy) in [(-1.0, 1.0), (1, 1), (-1, -1), (1, -1)] {
                    let k = c / 2.0.squareRoot(), end = aspect
                    line(at(dx * k, dy * k), at(dx * end, dy * end))
                }
            case .ring4, .ring6, .ring8:
                let n = layout.slices ?? 4, c = PadSteamZoneLayout.ringCentre, w = 2 * Double.pi / Double(n)
                p.addEllipse(in: CGRect(x: at(-c, 0).x, y: at(0, c).y, width: at(c, 0).x - at(-c, 0).x, height: at(0, -c).y - at(0, c).y))
                for k in 0..<n {
                    let a = Double(k) * w + w / 2, dx = sin(a), dy = cos(a)
                    // Out from the free middle to where the spoke meets the touchpad's side.
                    let reach = min(1 / max(abs(dx), 1e-6), aspect / max(abs(dy), 1e-6))
                    line(at(dx * c, dy * c), at(dx * reach, dy * reach))
                }
            }
        }
        .stroke(Color.primary.opacity(0.35), style: StrokeStyle(lineWidth: 1, dash: [3, 2]))
        ForEach(Array(layout.names.indices), id: \.self) { n in
            let lit = held.contains(.padZoneTap(0, n)) || held.contains(.padZoneClick(0, n))
            let named = shown(.padZoneTap(0, n)) ?? shown(.padZoneClick(0, n))
            let tint = color(shown(.padZoneTap(0, n)) != nil || shown(.padZoneClick(0, n)) == nil ? .padZoneTap(0, n) : .padZoneClick(0, n))
            Group {
                if let named { tag(named, lit: lit, color: tint) }
                else { Circle().fill(lit ? tint : tint.opacity(0.4)).frame(width: lit ? 9 : 4, height: lit ? 9 : 4) }
            }
            .position(zoneCentre(layout, n))
        }
    }

    /// Where zone n's label sits.
    private func zoneCentre(_ layout: PadSteamZoneLayout, _ n: Int) -> CGPoint {
        let a = aspect
        switch layout {
        case .off: return at(0, 0)
        case .leftRight: return at(n == 0 ? -0.5 : 0.5, 0)
        case .topBottom: return at(0, n == 0 ? a / 2 : -a / 2)
        case .quadrants: return at(n % 2 == 0 ? -0.5 : 0.5, n < 2 ? a / 2 : -a / 2)
        case .cross: return [at(0, 0), at(0, a * 0.72), at(0, -a * 0.72), at(-0.68, 0), at(0.68, 0)][min(4, n)]
        case .ring4, .ring6, .ring8:
            let ang = Double(n) * 2 * Double.pi / Double(layout.slices ?? 4), dx = sin(ang), dy = cos(ang)
            let reach = min(1 / max(abs(dx), 1e-6), a / max(abs(dy), 1e-6)) * 0.72
            return at(dx * reach, dy * reach)
        }
    }
}
