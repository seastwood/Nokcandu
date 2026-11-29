// SPDX-License-Identifier: GPL-3.0-only
import SwiftUI
import NokcanduCore

/// The profile's layers as a map: the layer tabs in their usual row (click one to edit it), with an arc above for
/// every way between two layers. An arrowhead at each end the way reaches: one end for one way, both for both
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

    /// Arc height for a pair: further apart, higher, so arcs nest instead of crossing.
    private func lift(_ p: Pair) -> CGFloat { 10 + CGFloat(p.b - p.a - 1) * 9 }
    private var arcSpace: CGFloat { (lines.keys.map(lift).max() ?? 0) + 10 }

    // The tabs in a row as usual, with the ways between them drawn as arcs above: a compact map that takes only
    // the arcs' height beyond the tabs (chosen with the user, November 28, 2026: "respect space").
    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            GeometryReader { geo in
                let n = max(1, names.count), slot = geo.size.width / CGFloat(n), space = arcSpace
                Canvas { ctx, _ in
                    for (p, line) in lines where names.indices.contains(p.a) && names.indices.contains(p.b) {
                        let a = CGPoint(x: slot * (CGFloat(p.a) + 0.5) + 6, y: space)
                        let b = CGPoint(x: slot * (CGFloat(p.b) + 0.5) - 6, y: space)
                        draw(ctx, from: a, to: b, height: lift(p), line: line)
                    }
                }
            }
            .frame(height: arcSpace)
            HStack(spacing: 4) { ForEach(names.indices, id: \.self) { node($0) } }
            HStack(spacing: 12) {
                legend(dashed: false, text: "Toggle")
                legend(dashed: true, text: "Hold (letting go comes back)")
                Text("Arrowheads show where each leads; both ends, both ways.").foregroundStyle(.secondary)
            }
            .font(.caption2)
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
            .frame(maxWidth: .infinity)
            .background(RoundedRectangle(cornerRadius: 6).fill(on ? colors[i].opacity(0.28) : Color.primary.opacity(0.05)))
            .overlay(RoundedRectangle(cornerRadius: 6).stroke(on ? colors[i] : .clear, lineWidth: 1.5))
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain)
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

    /// An arc over the tabs from one layer to another, with an arrowhead at each end it leads to.
    private func draw(_ ctx: GraphicsContext, from a: CGPoint, to b: CGPoint, height: CGFloat, line: Line) {
        let top = min(a.y, b.y) - height
        let c1 = CGPoint(x: a.x, y: top), c2 = CGPoint(x: b.x, y: top)
        var path = Path(); path.move(to: a); path.addCurve(to: b, control1: c1, control2: c2)
        let color = Color.secondary
        ctx.stroke(path, with: .color(color.opacity(0.85)), style: StrokeStyle(lineWidth: 1.5, dash: line.toggle ? [] : [4, 3]))
        // Arrowheads point down into the tab, the way the curve meets it.
        func head(at p: CGPoint) {
            var h = Path()
            h.move(to: CGPoint(x: p.x, y: p.y + 1))
            h.addLine(to: CGPoint(x: p.x - 4, y: p.y - 6))
            h.addLine(to: CGPoint(x: p.x + 4, y: p.y - 6))
            h.closeSubpath()
            ctx.fill(h, with: .color(color))
        }
        if line.toB { head(at: b) }
        if line.toA { head(at: a) }
    }
}
