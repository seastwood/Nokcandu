// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import NokcanduCore

/// The profile's layers as a map: each layer a coloured tab (click to edit it, as with the tabs), joined by a line
/// for every way between two layers. An arrowhead at each end the way reaches: one end for one way, both for both
/// ways. A solid line is a toggle; a dashed one only a hold (letting go comes back). Built from
/// `PadLayerReach.links`, which reads the buttons as the controller does.
struct LayerMapView: View {
    let names: [String]
    let colors: [Color]
    let links: [PadLayerReach.Link]
    @Binding var selection: Int

    private struct Pair: Hashable { let a: Int, b: Int }
    private struct Line { var toA = false, toB = false, toggle = false }

    /// The pairs of layers joined, with which ends get an arrow and whether any way is a toggle.
    private var lines: [Pair: Line] {
        var out: [Pair: Line] = [:]
        for l in links {
            let p = Pair(a: min(l.from, l.to), b: max(l.from, l.to))
            var line = out[p] ?? Line()
            if l.to == p.b { line.toB = true; if l.back { line.toA = true } } else { line.toA = true; if l.back { line.toB = true } }
            if l.kind == .toggle { line.toggle = true }
            out[p] = line
        }
        return out
    }

    /// Where each layer sits: round an ellipse, the base layer at the top.
    private func positions(_ size: CGSize) -> [CGPoint] {
        let n = max(1, names.count)
        let c = CGPoint(x: size.width / 2, y: size.height / 2)
        let rx = max(40, size.width / 2 - 70), ry = max(30, size.height / 2 - 22)
        return (0..<n).map { i in
            let t = -Double.pi / 2 + 2 * Double.pi * Double(i) / Double(n)
            return CGPoint(x: c.x + rx * CGFloat(cos(t)), y: c.y + ry * CGFloat(sin(t)))
        }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 6) {
            GeometryReader { geo in
                let pos = positions(geo.size)
                ZStack(alignment: .topLeading) {
                    Canvas { ctx, _ in
                        for (p, line) in lines where pos.indices.contains(p.a) && pos.indices.contains(p.b) {
                            draw(ctx, from: pos[p.a], to: pos[p.b], line: line, color: .secondary)
                        }
                    }
                    ForEach(names.indices, id: \.self) { i in
                        node(i).position(pos[i])
                    }
                }
            }
            .frame(height: names.count > 5 ? 230 : 190)
            .background(RoundedRectangle(cornerRadius: 8).fill(Color.primary.opacity(0.03)))
            HStack(spacing: 14) {
                legend(dashed: false, text: "Toggle")
                legend(dashed: true, text: "Hold (letting go comes back)")
                Text("Arrows show which way: both ends, both ways.").foregroundStyle(.secondary)
            }
            .font(.caption)
        }
    }

    private func node(_ i: Int) -> some View {
        let on = i == selection
        return Button { selection = i } label: {
            HStack(spacing: 5) {
                Circle().fill(colors[i]).frame(width: 8, height: 8)
                Text(i == 0 ? "Base" : names[i]).lineLimit(1)
            }
            .padding(.horizontal, 10).padding(.vertical, 4)
            .background(RoundedRectangle(cornerRadius: 6).fill(on ? colors[i].opacity(0.28) : Color(nsColor: .controlBackgroundColor)))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(on ? colors[i] : Color.primary.opacity(0.15), lineWidth: on ? 1.5 : 1))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
        .fixedSize()
        .help(i == 0 ? "The base layer" : "Edit the \(names[i]) layer")
    }

    private func legend(dashed: Bool, text: String) -> some View {
        HStack(spacing: 4) {
            Path { $0.move(to: .init(x: 0, y: 4)); $0.addLine(to: .init(x: 18, y: 4)) }
                .stroke(Color.secondary, style: StrokeStyle(lineWidth: 1.5, dash: dashed ? [4, 3] : []))
                .frame(width: 18, height: 8)
            Text(text)
        }
    }

    /// A line between two layers, stopping short of each tab, with an arrowhead at each end it reaches.
    private func draw(_ ctx: GraphicsContext, from a: CGPoint, to b: CGPoint, line: Line, color: Color) {
        let dx = b.x - a.x, dy = b.y - a.y, len = max(1, hypot(dx, dy))
        let ux = dx / len, uy = dy / len
        // Stop at the tab's edge (tabs are wide and short: more room across than up and down).
        func trim(_ ux: CGFloat, _ uy: CGFloat) -> CGFloat { min(abs(42 / max(0.01, abs(ux))), abs(16 / max(0.01, abs(uy)))) + 4 }
        let start = CGPoint(x: a.x + ux * trim(ux, uy), y: a.y + uy * trim(ux, uy))
        let end = CGPoint(x: b.x - ux * trim(ux, uy), y: b.y - uy * trim(ux, uy))
        guard hypot(end.x - start.x, end.y - start.y) > 8 else { return }
        var path = Path(); path.move(to: start); path.addLine(to: end)
        ctx.stroke(path, with: .color(color.opacity(0.8)), style: StrokeStyle(lineWidth: 1.5, dash: line.toggle ? [] : [5, 4]))
        func head(at p: CGPoint, pointing vx: CGFloat, _ vy: CGFloat) {
            let s: CGFloat = 8, w: CGFloat = 4.5
            var h = Path()
            h.move(to: p)
            h.addLine(to: CGPoint(x: p.x - vx * s - vy * w, y: p.y - vy * s + vx * w))
            h.addLine(to: CGPoint(x: p.x - vx * s + vy * w, y: p.y - vy * s - vx * w))
            h.closeSubpath()
            ctx.fill(h, with: .color(color))
        }
        if line.toB { head(at: end, pointing: ux, uy) }
        if line.toA { head(at: start, pointing: -ux, -uy) }
    }
}
