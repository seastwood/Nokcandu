import SwiftUI
import NokcanduCore

/// How the profile editor shows the controller: compact (each mapping written beside its control) or schematic
/// (the controller smaller, every mapping in a column beside it, joined to its control by a line).
enum ControllerPictureStyle: String, CaseIterable {
    case compact, schematic
    var title: String { self == .compact ? "Compact" : "Schematic" }
    var symbol: String { self == .compact ? "gamecontroller" : "list.bullet.rectangle" }
}

// MARK: The picture's geometry

extension ControllerPicture {
    /// The largest scale the controls are drawn at.
    static let maxScale: CGFloat = 1.25
    /// The drawn body's place in a picture of `size`, and the scale its controls are drawn at.
    static func frame(_ size: CGSize) -> (body: CGRect, k: CGFloat) {
        let sw = min(size.width * 0.92, (size.height * 0.74) * aspect)
        let sh = sw / aspect
        // Below a 420 pt body the controls shrink with it (down to 0.62, still readable); above it they grow at
        // half the body's rate, so a big picture isn't a big body with small buttons, while the compact view's
        // captions (a fixed size, to stay readable) keep their room between the controls. The editor keeps the
        // picture within `ControllerProfileEditor.widestCompact` / `MappingSchematicView.widestPicture`.
        let r = sw / 420
        return (CGRect(x: (size.width - sw) / 2, y: size.height - sh - 2, width: sw, height: sh), max(0.62, r <= 1 ? r : min(maxScale, 1 + (r - 1) / 2)))
    }

    /// The short name on a button (as drawn on the picture).
    func short(_ i: I) -> String {
        if let l = custom?.label(i) { return l }
        return switch i {
        case .up: "▲"; case .down: "▼"; case .left: "◀"; case .right: "▶"
        case .ltfull, .rtfull: "full"
        case .guide where steamLayout: "Steam"
        // PlayStation: its face buttons' shapes, and Create and Options in words.
        case .a where psLayout: "✕"; case .b where psLayout: "○"; case .x where psLayout: "□"; case .y where psLayout: "△"
        case .back where psLayout: "Create"; case .start where psLayout: "Opt"; case .misc where psLayout: "Mute"
        case .back where steamLayout: "◀"
        case .start where steamLayout: "▶"
        case .paddle1 where steamLayout: "R Grip"
        case .paddle2 where steamLayout: "L Grip"
        default: i.title(family).count <= 3 ? i.title(family) : String(i.title(family).prefix(1))
        }
    }

    /// The small centre buttons show what's printed on them, as on the controller (no maker's logo): View's two
    /// windows, Menu's and Options' three lines, Share/Create's arrow, Nintendo's − + Home and Capture, Mute's
    /// microphone. A symbol stays legible however small the picture is drawn.
    func symbol(_ i: I) -> String? {
        guard !steamLayout, !steam2026Layout else { return nil }
        switch (i, family) {
        case (.back, .playstation): return "square.and.arrow.up"
        case (.start, .playstation): return "line.3.horizontal"
        case (.misc, .playstation): return "mic.slash.fill"
        case (.back, .nintendo): return "minus"
        case (.start, .nintendo): return "plus"
        case (.guide, .nintendo): return "house.fill"
        case (.misc, .nintendo): return "camera.fill"
        case (.back, _): return "rectangle.on.rectangle"
        case (.start, _): return "line.3.horizontal"
        case (.misc, _): return "square.and.arrow.up"
        default: return nil
        }
    }

    /// A button's drawn size at scale `k` (its capsule, at least as wide as its name).
    func chipSize(_ i: I, _ k: CGFloat) -> CGSize {
        // The small centre buttons are drawn smaller, as they are on the controller.
        if !steamLayout, [.back, .start, .guide, .misc].contains(i) {
            let side = 24 * k
            return CGSize(width: symbol(i) != nil ? side : max(side, CGFloat(short(i).count) * 6.6 * k + 8), height: side)
        }
        let round = ![.lb, .rb, .lt, .rt, .ltfull, .rtfull].contains(i)
        let minimum = (steamLayout && [.guide, .paddle1, .paddle2].contains(i) ? 44 : round ? (steamLayout ? 24 : 28) : 46) * k
        return CGSize(width: max(minimum, CGFloat(short(i).count) * 6.6 * k + 6), height: 28 * k)
    }

    /// The compact view's captions, each placed by `CompactCaptions` where it touches no control and no other caption.
    @ViewBuilder func fittedCaptions(_ size: CGSize) -> some View {
        let geo = geometry(size)
        let placed = compactCaptionPlaces(geo, size: size)
        ForEach(Array(placed.keys).sorted(), id: \.self) { id in
            if let p = placed[id], !p.crowded { fittedCaption(id, p) }
        }
    }

    func compactCaptionPlaces(_ geo: (body: CGRect, controls: [String: CGRect]), size: CGSize) -> [String: CompactCaptions.Placed] {
        let obstacles = geo.controls.filter { $0.key != SchematicID.dpadWell }.map(\.value)
        func centre(_ ids: [I]) -> CGPoint? {
            let r = ids.compactMap { geo.controls[$0.rawValue] }
            guard !r.isEmpty else { return nil }
            return CGPoint(x: r.map(\.midX).reduce(0, +) / CGFloat(r.count), y: r.map(\.midY).reduce(0, +) / CGFloat(r.count))
        }
        let middle = geo.body.midX
        func outward(_ r: CGRect, from c: CGPoint) -> CompactCaptions.Place {
            let dx = r.midX - c.x, dy = r.midY - c.y
            return abs(dx) > abs(dy) ? (dx < 0 ? .left : .right) : (dy < 0 ? .above : .below)
        }
        func side(_ r: CGRect) -> CompactCaptions.Place { r.midX < middle ? .left : .right }
        // Outward first: towards the picture's nearer edge.
        func diagonals(_ r: CGRect) -> [CompactCaptions.Place] {
            r.midX < middle ? [.belowLeft, .aboveLeft, .belowRight, .aboveRight] : [.belowRight, .aboveRight, .belowLeft, .aboveLeft]
        }
        var items: [CompactCaptions.Item] = []
        // Sticks first: the biggest captions (what the stick does, and its click).
        for s in 0..<2 {
            guard let r = geo.controls[SchematicID.stick(s)], stickCaption(s) != nil else { continue }
            items.append(.init(id: SchematicID.stick(s), control: r, places: [.below, .above, side(r)], height: stickCaptionClick(s) != nil ? 24 : 12, widths: [84, 72, 64]))
        }
        // The D-pad and face buttons: each caption outward from its cluster, so neighbours' captions never meet.
        let dpad: [I] = [.up, .down, .left, .right], face: [I] = [.a, .b, .x, .y]
        for cluster in steamLayout ? [face] : [dpad, face] {
            guard let c = centre(cluster) else { continue }
            for i in cluster where caption(i) != nil {
                guard let r = geo.controls[i.rawValue] else { continue }
                // Never towards the cluster's middle, where it would read as a neighbour's.
                let out = outward(r, from: c)
                let inward: Set<CompactCaptions.Place> = switch out {
                case .above: [.below, .belowLeft, .belowRight]
                case .below: [.above, .aboveLeft, .aboveRight]
                case .left: [.right, r.midY < c.y ? .belowRight : .aboveRight]
                default: [.left, r.midY < c.y ? .belowLeft : .aboveLeft]
                }
                let rest: [CompactCaptions.Place] = ([.below, .above, .left, .right] + diagonals(r)).filter { $0 != out && !inward.contains($0) }
                items.append(.init(id: i.rawValue, control: r, places: [out] + rest))
            }
        }
        let others = shown.filter { !dpad.contains($0) && !face.contains($0) && caption($0) != nil }
            .compactMap { i in geo.controls[i.rawValue].map { (i, $0) } }.sorted { $0.1.midY < $1.1.midY }
        for (i, r) in others {
            // Steam Controller (2015) and Nintendo: Back/− and Start/+ caption above, clear of the buttons below them.
            let above = (steamLayout || family == .nintendo) && [.back, .start].contains(i)
            let sides: [CompactCaptions.Place] = r.midX < middle ? [.left, .right] : [.right, .left]
            items.append(.init(id: i.rawValue, control: r, places: (above ? [.above, .below] : [.below, .above]) + sides + diagonals(r)))
        }
        // The original Steam Controller's left trackpad: its name.
        if steamLayout, let r = geo.controls[SchematicID.touchpad] {
            items.insert(.init(id: SchematicID.touchpad, control: r, places: [.below, .belowLeft, .belowRight, .above], widths: [84, 72]), at: 0)
        }
        return CompactCaptions.fit(items, obstacles: obstacles, bounds: CGRect(origin: .zero, size: size))
    }

    func caption(_ i: I) -> String? { label(i).flatMap { $0 == "—" ? nil : $0 } }
    func stickCaption(_ s: Int) -> String? {
        if steamLayout { return s == 1 ? (stickLabel(s) ?? "Right trackpad") : stickLabel(s) ?? "Joystick" }
        return stickLabel(s) ?? stickCaptionClick(s).map { _ in "Stick" }
    }
    func stickCaptionClick(_ s: Int) -> String? { caption(s == 0 ? .ls : .rs) }

    @ViewBuilder func fittedCaption(_ id: String, _ p: CompactCaptions.Placed) -> some View {
        let align: Alignment = p.place.alignment < 0 ? .trailing : p.place.alignment > 0 ? .leading : .center
        let hAlign: HorizontalAlignment = p.place.alignment < 0 ? .trailing : p.place.alignment > 0 ? .leading : .center
        if id == SchematicID.touchpad {
            Button { selection = .touchpad } label: {
                Text("Left trackpad").font(.caption2).lineLimit(1).minimumScaleFactor(0.7)
                    .frame(width: p.rect.width, height: p.rect.height, alignment: align).contentShape(Rectangle())
            }
            .buttonStyle(.plain).position(x: p.rect.midX, y: p.rect.midY).accessibilityHidden(true)
        } else if id.hasPrefix("stick"), let s = Int(id.dropFirst(5)) {
            let click = stickCaptionClick(s)
            Button { selection = .stick(s) } label: {
                VStack(alignment: hAlign, spacing: 0) {
                    if let m = stickCaption(s) { Text(hint: m, size: 10).font(.system(size: 10, weight: .semibold)).foregroundStyle(stickTint(s).layerText).lineLimit(1).minimumScaleFactor(0.6).photoBacking(custom != nil) }
                    if let click { Text(hint: "click: " + click, size: 9).font(.system(size: 9, weight: .medium)).foregroundStyle(mappingTint(s == 0 ? .ls : .rs).layerText.opacity(0.85)).lineLimit(1).minimumScaleFactor(0.6).photoBacking(custom != nil) }
                }
                .frame(width: p.rect.width, height: p.rect.height, alignment: align).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help([stickCaption(s), click.map { "click: " + $0 }].compactMap { $0 }.joined(separator: "\n"))
            .position(x: p.rect.midX, y: p.rect.midY).accessibilityHidden(true)
        } else if let i = I(rawValue: id), let text = caption(i) {
            Button { selection = .input(i) } label: {
                Text(hint: text, size: 10).font(.system(size: 10, weight: .medium)).foregroundStyle(mappingTint(i).layerText)
                    .lineLimit(1).minimumScaleFactor(0.6).photoBacking(custom != nil)
                    .frame(width: p.rect.width, height: p.rect.height, alignment: align).contentShape(Rectangle())
            }
            .buttonStyle(.plain).help(i.title(family) + ": " + text)
            .position(x: p.rect.midX, y: p.rect.midY).accessibilityHidden(true)
        }
    }

    /// Where every control is drawn in a picture of `size`, by schematic id (`SchematicID`), and the body's box.
    func geometry(_ size: CGSize) -> (body: CGRect, controls: [String: CGRect]) {
        var out: [String: CGRect] = [:]
        func box(_ c: CGPoint, _ w: CGFloat, _ h: CGFloat) -> CGRect { CGRect(x: c.x - w / 2, y: c.y - h / 2, width: w, height: h) }
        if let custom {
            let img = custom.imageRect(size)
            for (t, c) in custom.layout.targets { out[LoadedControllerLayout.key(t)] = ControllerLayout.rect(c, in: img) }
            out[SchematicID.gyro] = custom.gyroStrip(size)
            return (img, out)
        }
        if steam2026Layout {
            typealias G = Steam2026PictureGeometry
            let g = G(width: size.width)
            for c in G.Control.allCases { out[c.rawValue] = g.controlRect(c) }
            for side in 0..<2 { out[SchematicID.stick(side)] = g.stickRect(side); out[SchematicID.pad(side)] = g.padBounds(side) }
            out[SchematicID.gyro] = g.gyro.union(g.rumble)
            return (g.body, out)
        }
        let f = Self.frame(size), k = f.k
        let at = { (p: CGPoint) in CGPoint(x: f.body.minX + p.x * f.body.width, y: f.body.minY + p.y * f.body.height) }
        for i in shown {
            let size = chipSize(i, k)
            out[i.rawValue] = box(at(place(i)), size.width, size.height)
        }
        for s in 0..<2 {
            let d: CGFloat = (steamLayout && s == 1 ? Self.steamPadSize : steamLayout ? 48 : 54) * k
            out[SchematicID.stick(s)] = box(at(stickPlaces[s]), d, d)
        }
        if steamLayout {
            out[SchematicID.touchpad] = box(at(Steam2015Outline.place(-1.117, 0.242)), Self.steamPadSize * k, Self.steamPadSize * k)
        } else {
            let well = picture?.dpad?.size ?? CGSize(width: 0.17, height: 0.265)
            out[SchematicID.dpadWell] = box(at(dpadCenter), f.body.width * well.width * 0.5, f.body.height * well.height * 0.5)
            if let pad = picture?.touchpad {
                out[SchematicID.touchpad] = box(at(CGPoint(x: pad.midX, y: pad.midY)), f.body.width * pad.width, f.body.height * pad.height)
            }
        }
        // Gyro and Rumble, one above the other.
        var g = at(steamLayout ? Steam2015Outline.place(0, -1.25) : CGPoint(x: 0.5, y: 0.86)); g.y += 17 * k
        out[SchematicID.gyro] = box(g, 96, 58 + 12 * k)
        return (f.body, out)
    }
}

/// Names for the parts of the picture that aren't a single button (buttons are their input's raw value).
enum SchematicID {
    static func stick(_ s: Int) -> String { "stick\(s)" }
    static func pad(_ s: Int) -> String { "pad\(s)" }
    static let touchpad = "touchpad", gyro = "gyro", dpadWell = "dpadwell"
}

// MARK: The schematic view

/// The controller with every mapping in a column beside it, joined by lines that run straight or turn at 45°
/// or 90° (`MappingSchematic` lays them out and guarantees nothing overlaps or crosses). Each row is a button that
/// selects its control, so the settings beside the picture edit it, as clicking the control does.
struct MappingSchematicView: View {
    typealias I = PadProfiles.Input
    typealias Part = ControllerProfileEditor.Part
    /// The picture, drawn without its captions; its closures give the labels.
    let picture: ControllerPicture
    @Binding var selection: Part
    let width: CGFloat

    struct Row: Identifiable {
        var id: String
        var name: String
        var text: String?
        var part: Part
        var color: Color?
        var changed: Bool
    }
    struct Group: Identifiable {
        var id: String
        /// The controls its line may start from; the outermost (towards its column) is where it starts.
        var members: [String]
        /// Obstacles its line may cross (its own controls, and the D-pad's well).
        var own: Set<String>
        var rows: [Row]
        var side: MappingSchematic.Side?
        /// A custom layout's panel drawn as a cross (rows: top, right, bottom, left), three rows tall.
        var cross = false
        /// A custom layout's panel offset: how far below its controls (− above) the label should be, as a fraction
        /// of the picture's height.
        var preferredDY: CGFloat? = nil
    }

    static let rowHeight: CGFloat = 17
    static let padding: CGFloat = 3
    static func height(_ g: Group) -> CGFloat { CGFloat(g.cross ? 3 : g.rows.count) * rowHeight + 2 * padding }

    /// Everything the view draws, worked out for one width.
    struct Plan {
        var canvas: CGSize
        var picture: CGRect
        var labelWidth: CGFloat
        var groups: [Group]
        var placed: [String: MappingSchematic.Placed]
        var starts: [String: CGPoint]
        var problems: [String]
        /// The problems of the structure's best drawing (every group at its tallest), which decide the controller's
        /// size and place; the same on every layer.
        var structureProblems: [String] = []
    }

    var plan: Plan { Self.plan(picture: picture, width: width) }

    var body: some View {
        let p = plan
        ZStack(alignment: .topLeading) {
            picture.frame(width: p.picture.width, height: p.picture.height)
                .position(x: p.picture.midX, y: p.picture.midY)
            // Lines over the picture: they only cross the body, never another control (they start at their own's rim).
            Canvas { ctx, _ in
                for g in p.groups {
                    guard let placed = p.placed[g.id], let start = p.starts[g.id] else { continue }
                    let on = g.rows.contains { $0.part == selection }
                    var path = Path()
                    path.move(to: start)
                    for q in placed.path.dropFirst(firstAfter(start, in: placed.path)) { path.addLine(to: q) }
                    let color = on ? picture.tint : Color.secondary.opacity(0.55)
                    let t = placed.terminal
                    if on {
                        // The selected leader in the layer's colour as chosen, edged where that alone wouldn't show.
                        let edge = picture.tint.layerEdge
                        ctx.stroke(path, with: .color(edge), style: StrokeStyle(lineWidth: 3.5, lineCap: .round, lineJoin: .round))
                        ctx.fill(Path(ellipseIn: CGRect(x: t.x - 3, y: t.y - 3, width: 6, height: 6)), with: .color(edge))
                    }
                    ctx.stroke(path, with: .color(color), style: StrokeStyle(lineWidth: on ? 1.5 : 1, lineCap: .round, lineJoin: .round))
                    ctx.fill(Path(ellipseIn: CGRect(x: t.x - 2, y: t.y - 2, width: 4, height: 4)), with: .color(color))
                }
            }
            .allowsHitTesting(false).accessibilityHidden(true)
            ForEach(p.groups) { g in
                if let placed = p.placed[g.id] { label(g, placed) }
            }
        }
        .frame(width: p.canvas.width, height: p.canvas.height)
    }

    /// The index of the first path point after `start` (where the drawn line picks up the routed one).
    func firstAfter(_ start: CGPoint, in path: [CGPoint]) -> Int {
        guard path.count > 1 else { return path.count }
        for i in 1..<path.count {
            let a = path[i - 1], b = path[i]
            if MappingSchematic.pointDistance(start, a, b) < 0.01 { return i }
        }
        return 1
    }

    @ViewBuilder func label(_ g: Group, _ placed: MappingSchematic.Placed) -> some View {
        let left = placed.side == .left
        let tint = picture.tint
        let selected = g.rows.contains { $0.part == selection }
        VStack(spacing: 0) {
            if g.cross && g.rows.count == 4 {
                crossRows(g, left: left)
            } else {
            ForEach(g.rows) { r in
                let on = r.part == selection
                Button { selection = r.part } label: {
                    HStack(spacing: 5) {
                        if left { Spacer(minLength: 0); rowText(r, left: true) }
                        Text(r.name).font(.system(size: 9, weight: .semibold)).lineLimit(1).fixedSize()
                            .padding(.horizontal, 4).frame(minWidth: 20, minHeight: 13)
                            .background(RoundedRectangle(cornerRadius: 3).fill(on ? tint.opacity(0.35) : Color.primary.opacity(0.08)))
                            .overlay(alignment: left ? .topLeading : .topTrailing) {
                                if r.changed { Circle().fill(tint).overlay(Circle().stroke(tint.layerEdge, lineWidth: 1)).frame(width: 5, height: 5).offset(x: left ? -2 : 2, y: -2).help("Changed in this layer") }
                            }
                        if !left { rowText(r, left: false); Spacer(minLength: 0) }
                    }
                    .padding(.horizontal, 5)
                    .frame(height: Self.rowHeight)
                    .background(RoundedRectangle(cornerRadius: 3).fill(on ? tint.opacity(0.12) : .clear))
                    .contentShape(Rectangle())
                }
                .buttonStyle(.plain)
                .help(r.text.map { "\(r.name): \($0)" } ?? r.name)
                .accessibilityLabel(r.name + ": " + (r.text ?? "not set"))
            }
            }
        }
        .padding(.vertical, Self.padding)
        .frame(width: placed.label.width, height: placed.label.height)
        .background(RoundedRectangle(cornerRadius: 5).fill(Color(nsColor: .controlBackgroundColor)))
        .overlay(RoundedRectangle(cornerRadius: 5).layerStroke(selected ? tint : Color.secondary.opacity(0.3), lineWidth: selected ? 1.5 : 0.5, edged: selected))
        .position(x: placed.label.midX, y: placed.label.midY)
    }

    @ViewBuilder func rowText(_ r: Row, left: Bool) -> some View {
        if let t = r.text, t != "—" {
            Text(hint: t, size: 10).font(.system(size: 10, weight: .medium)).foregroundStyle((r.color ?? picture.tint).layerText)
                .lineLimit(1).truncationMode(.tail)
        } else {
            Text("—").font(.system(size: 10)).foregroundStyle(.tertiary)
        }
    }

    // MARK: Plan

    /// The schematic's controller at most (its controls stop growing there: `ControllerPicture.maxScale`), and the
    /// room kept beside it for each column and its lines' tracks.
    static let widestPicture: CGFloat = 580, reservedLabel: CGFloat = 116, reservedGutter: CGFloat = 26

    static func plan(picture: ControllerPicture, width: CGFloat) -> Plan {
        var groups = Self.groups(picture)
        var result = plan(groups, picture: picture, width: width)
        // A custom layout can box a control in (a small button between others): when the structure has no clean
        // drawing, a control whose line finds no way shares the panel of its nearest neighbour, and the drawing is
        // tried again. Decided from the structure alone, so it's the same on every layer.
        guard picture.custom != nil else { return result }
        for _ in 0..<4 where !result.structureProblems.isEmpty {
            guard let merged = mergeBlocked(groups, problems: result.structureProblems, picture: picture) else { break }
            groups = merged
            result = plan(groups, picture: picture, width: width)
        }
        return result
    }

    /// The groups with the first one whose line finds no way merged into the group nearest it (nil: none to merge).
    static func mergeBlocked(_ groups: [Group], problems: [String], picture: ControllerPicture) -> [Group]? {
        let ids = groups.map(\.id)
        let blocked = problems.compactMap { p -> String? in
            guard p.contains("no clear way") || p.contains("runs over") else { return nil }
            let id = String(p.prefix { $0 != ":" })
            return ids.contains(id) ? id : nil
        }
        guard let id = blocked.first, let b = groups.firstIndex(where: { $0.id == id }), groups.count > 1 else { return nil }
        let geo = picture.geometry(CGSize(width: 560, height: picture.custom?.height(for: 560) ?? 400)).controls
        func centre(_ g: Group) -> CGPoint? {
            let r = g.members.compactMap { geo[$0] }
            guard !r.isEmpty else { return nil }
            return CGPoint(x: r.map(\.midX).reduce(0, +) / CGFloat(r.count), y: r.map(\.midY).reduce(0, +) / CGFloat(r.count))
        }
        guard let c = centre(groups[b]) else { return nil }
        let others = groups.indices.filter { $0 != b }.compactMap { i in centre(groups[i]).map { (i, hypot($0.x - c.x, $0.y - c.y)) } }
        guard let near = others.min(by: { $0.1 < $1.1 })?.0 else { return nil }
        var out = groups
        out[near].members += groups[b].members
        out[near].own.formUnion(groups[b].own.union(groups[b].members))
        out[near].rows += groups[b].rows
        out[near].cross = false
        out.remove(at: b)
        return out
    }

    static func plan(_ groups: [Group], picture: ControllerPicture, width: CGFloat) -> Plan {
        let metrics = MappingSchematic.Metrics()
        // The controller's size and place, and the canvas's height, come from the width and the controller's
        // controls alone, never from a layer's mappings: switching layers or editing a mapping must not move or
        // resize it. They're chosen by laying out the controller's structure (every group at its tallest, columns
        // `probeLabel` wide); then the layer's own columns are laid out around that fixed controller, as wide as
        // its rows need (longer mappings are cut short in their row and shown whole in its tooltip).
        let structure = groups.map { g -> Group in
            var g = g
            let most = tallestRows(g, picture)
            while g.rows.count < most { g.rows.append(Row(id: "reserve\(g.rows.count)", name: "", text: nil, part: g.rows[0].part, color: nil, changed: false)) }
            return g
        }
        func probeLabel(_ pw: CGFloat) -> CGFloat { max(72, min(130, (width - pw) / 2 - 22)) }
        // The largest controller with room for its columns, up to `widestPicture`; smaller only when no clean
        // drawing fits there (narrow panes).
        let widest = min(widestPicture, max(160, width - 2 * (reservedLabel + reservedGutter)))
        var sizes = [widest]
        for label in [150, 130, 112] as [CGFloat] {
            for gutter in [22, 32, 44, 58] as [CGFloat] {
                let pw = min(widestPicture, max(160, width - 2 * (label + gutter)))
                if pw < widest, !sizes.contains(pw) { sizes.append(pw) }
            }
        }
        sizes.sort(by: >)
        var frame: (pw: CGFloat, canvasHeight: CGFloat, problems: [String])?
        for pw in sizes {
            let p = layout(structure, picture: picture, width: width, pw: pw, labelWidth: probeLabel(pw), canvasHeight: nil, metrics: metrics)
            if frame == nil || p.problems.count < frame!.problems.count { frame = (pw, p.canvas.height, p.problems) }
            if p.problems.isEmpty { break }
        }
        let structureProblems = frame!.problems
        let pw = frame!.pw, canvasHeight = frame!.canvasHeight
        // The layer's columns: both as wide as the widest row needs (the same on each side, for symmetry), within
        // the room beside the controller; narrower ones (longer mappings cut short) only when needed for a clean
        // drawing. The structure's width always fits, so the controller never has to give way.
        let needed = min(200, max(96, groups.flatMap(\.rows).map(rowWidth).max() ?? 0))
        let room = max(72, min(needed, (width - pw) / 2 - 22))
        var labels = [room]
        for l in [probeLabel(pw), 112, 96] where l < room && !labels.contains(l) { labels.append(l) }
        var best: Plan?
        for labelWidth in labels {
            var p = layout(groups, picture: picture, width: width, pw: pw, labelWidth: labelWidth, canvasHeight: canvasHeight, metrics: metrics)
            p.structureProblems = structureProblems
            if p.problems.isEmpty { return p }
            if best == nil || p.problems.count < best!.problems.count { best = p }
        }
        return best!
    }

    /// The most rows a group can have, whatever the layer maps: the PlayStation touchpad with its click and all
    /// four zones' touch and click.
    static func tallestRows(_ g: Group, _ picture: ControllerPicture) -> Int {
        if g.cross { return 3 }
        // The touchpad's zone rows at their most (eight), whatever the layer maps, besides the group's other rows
        // (a custom layout's group can hold other controls with it).
        guard g.members.contains(SchematicID.touchpad), picture.psLayout || picture.custom != nil else { return g.rows.count }
        let zones = Set((PadProfiles.Input.touchZones).map(\.rawValue))
        // (The structure pass's placeholder rows stand in for zones a layer doesn't map.)
        return g.rows.filter { !zones.contains($0.id) && !$0.id.hasPrefix("reserve") }.count + zones.count
    }

    /// The groups laid out around a controller `pw` wide, in columns `labelWidth` wide, on a canvas `canvasHeight`
    /// tall (nil: as tall as the controller and its columns need).
    static func layout(_ groups: [Group], picture: ControllerPicture, width: CGFloat, pw: CGFloat, labelWidth: CGFloat,
                       canvasHeight fixedHeight: CGFloat?, metrics: MappingSchematic.Metrics) -> Plan {
        let steam2026 = picture.family == .steam2026
        // The 2026 diagram's body takes 74% of its width; the rest is empty margin, so let it reach into the gutters.
        let frameWidth = steam2026 ? min(width - 2 * reservedLabel, pw / 0.8) : pw
        let ph = picture.custom.map { $0.height(for: frameWidth) } ?? (steam2026 ? Steam2026PictureGeometry.height(for: frameWidth) : pw * 400 / 560)
        var g = groups
        let geo = picture.geometry(CGSize(width: frameWidth, height: ph))
        assignSides(&g, geo: geo.controls, centre: frameWidth / 2, rows: { tallestRows($0, picture) })
        let heights = g.map { (CGFloat(tallestRows($0, picture)) * rowHeight + 2 * padding, $0.side) }
        let column = { (s: MappingSchematic.Side) in heights.filter { $0.1 == s }.map(\.0).reduce(0) { $0 + $1 + metrics.labelGap } }
        let canvasHeight = fixedHeight ?? ceil(max(ph + 8, column(.left), column(.right)) + 4)
        let origin = CGPoint(x: (width - frameWidth) / 2, y: ((canvasHeight - ph) / 2).rounded())
        let moved = geo.controls.mapValues { $0.offsetBy(dx: origin.x, dy: origin.y) }
        // Sticks and buttons are round (capsules); the triggers' and bumpers' capsules too. Pads, the touchpad,
        // the D-pad's well and the Gyro/Rumble pair are boxes.
        let boxes: Set<String> = [SchematicID.touchpad, SchematicID.gyro, SchematicID.dpadWell, SchematicID.pad(0), SchematicID.pad(1)]
        let obstacles = moved.map { MappingSchematic.Obstacle(id: $0.key, rect: $0.value, round: !boxes.contains($0.key)) }.sorted { $0.id < $1.id }
        var callouts: [MappingSchematic.Callout] = []
        var starts: [String: CGPoint] = [:]
        for group in g {
            guard let side = group.side, let anchorID = outermost(group.members, side: side, in: moved), let r = moved[anchorID] else { continue }
            // A custom layout's panel offset: the label's middle that far from its controls' middle.
            let preferredY = group.preferredDY.map { dy -> CGFloat in
                let rects = group.members.compactMap { moved[$0] }
                let mid = rects.map(\.midY).reduce(0, +) / CGFloat(max(1, rects.count))
                return mid + dy * geo.body.height
            }
            callouts.append(.init(id: group.id, anchor: CGPoint(x: r.midX, y: r.midY), side: side, height: Self.height(group), own: group.own.union([anchorID]), preferredY: preferredY))
            starts[group.id] = CGPoint(x: side == .left ? r.minX : r.maxX, y: r.midY)
        }
        let result = MappingSchematic.layout(callouts, obstacles: obstacles, inner: geo.body.offsetBy(dx: origin.x, dy: origin.y),
                                             canvas: CGSize(width: width, height: canvasHeight), labelWidth: labelWidth, metrics: metrics)
        var placed: [String: MappingSchematic.Placed] = [:]
        for p in result.placed { placed[p.id] = p }
        // Each line shows from where it leaves its control's rim.
        for p in result.placed {
            if let a = callouts.first(where: { $0.id == p.id }), let r = moved.first(where: { a.own.contains($0.key) && $0.value.contains(a.anchor) })?.value {
                starts[p.id] = MappingSchematic.exit(p.path, from: r).first ?? starts[p.id]
            }
        }
        return Plan(canvas: CGSize(width: width, height: canvasHeight), picture: CGRect(origin: origin, size: CGSize(width: frameWidth, height: ph)),
                    labelWidth: labelWidth, groups: g, placed: placed, starts: starts, problems: result.problems)
    }

    /// The width a row needs to show its name and mapping in full.
    static func rowWidth(_ r: Row) -> CGFloat {
        func measure(_ s: String, _ size: CGFloat, _ weight: NSFont.Weight) -> CGFloat {
            ceil((s as NSString).size(withAttributes: [.font: NSFont.systemFont(ofSize: size, weight: weight)]).width)
        }
        let name = max(20, measure(r.name, 9, .semibold) + 8)
        let text = measure(r.text.flatMap { $0 == "—" ? nil : $0 } ?? "—", 10, .medium)
        return 5 + name + 5 + text + 5 + 10
    }

    static func outermost(_ ids: [String], side: MappingSchematic.Side, in rects: [String: CGRect]) -> String? {
        let present = ids.filter { rects[$0] != nil }
        return side == .left ? present.min { rects[$0]!.midX < rects[$1]!.midX } : present.max { rects[$0]!.midX < rects[$1]!.midX }
    }

    /// Each group goes to the side its controls are on; the ones in the middle alternate, top to bottom, so the
    /// columns stay balanced.
    /// `rows`: how many rows a group counts as (its most, so the sides don't change with what a layer maps).
    static func assignSides(_ groups: inout [Group], geo: [String: CGRect], centre: CGFloat, rows: (Group) -> Int = { $0.rows.count }) {
        var middle: [Int] = []
        for i in groups.indices where groups[i].side == nil {
            let xs = groups[i].members.compactMap { geo[$0]?.midX }
            guard !xs.isEmpty else { continue }
            let x = xs.reduce(0, +) / CGFloat(xs.count)
            if abs(x - centre) < centre * 0.04 { middle.append(i) } else { groups[i].side = x < centre ? .left : .right }
        }
        middle.sort { (geo[groups[$0].members[0]]?.midY ?? 0) < (geo[groups[$1].members[0]]?.midY ?? 0) }
        for i in middle {
            let left = groups.filter { $0.side == .left }.reduce(0) { $0 + rows($1) }
            let right = groups.filter { $0.side == .right }.reduce(0) { $0 + rows($1) }
            groups[i].side = left <= right ? .left : .right
        }
        groups.removeAll { $0.side == nil }
    }

    /// The groups of rows for this controller: triggers, bumpers, sticks, the D-pad, the face buttons, the small
    /// buttons in the middle, back buttons and trackpads.
    static func groups(_ p: ControllerPicture) -> [Group] {
        if let custom = p.custom { return customGroups(p, custom) }
        let family = p.family
        let ps = p.psLayout, valve = p.steamLayout, s26 = p.steam2026Layout
        func row(_ i: I, _ name: String? = nil) -> Row {
            Row(id: i.rawValue, name: name ?? chip(i, p), text: p.label(i), part: .input(i), color: p.targetTint(i) ?? p.inheritedTint(i), changed: p.changed(i))
        }
        func group(_ id: String, _ inputs: [I], own: Set<String> = [], side: MappingSchematic.Side? = nil) -> Group {
            Group(id: id, members: inputs.map(\.rawValue), own: own, rows: inputs.map { row($0) }, side: side)
        }
        var out: [Group] = []
        let full = p.shown.contains(.ltfull) || s26
        out.append(group("lt", full ? [.lt, .ltfull] : [.lt], side: .left))
        out.append(group("rt", full ? [.rt, .rtfull] : [.rt], side: .right))
        out.append(group("lb", [.lb], side: .left))
        out.append(group("rb", [.rb], side: .right))
        // Sticks (on the original Steam Controller, its joystick and right trackpad).
        for s in 0..<2 {
            let click: I = s == 0 ? .ls : .rs
            let name = valve ? (s == 0 ? "Joy" : "R pad") : s == 0 ? "L stick" : "R stick"
            let what = p.stickLabel(s) ?? (valve && s == 1 ? "Trackpad" : "Stick")
            out.append(Group(id: SchematicID.stick(s), members: [SchematicID.stick(s)], own: [], rows: [
                Row(id: "stick\(s)", name: name, text: what, part: .stick(s), color: p.stickInheritedTint(s), changed: p.stickChanged(s)),
                row(click, ps ? (s == 0 ? "L3" : "R3") : valve ? (s == 0 ? "Joy ●" : "R ●") : s == 0 ? "LS ●" : "RS ●"),
            ], side: s == 0 ? .left : .right))
        }
        if !valve {
            out.append(group("dpad", [.up, .right, .down, .left], own: Set(([I.up, .right, .down, .left]).map(\.rawValue) + [SchematicID.dpadWell]), side: .left))
        }
        // Face buttons clockwise from the top, whatever their letters.
        let face: [I] = family == .nintendo ? [.x, .a, .b, .y] : [.y, .b, .a, .x]
        out.append(group("face", face, own: Set(face.map(\.rawValue)), side: .right))
        out.append(group("back", [.back]))
        out.append(group("start", [.start]))
        out.append(group("guide", [.guide]))
        if p.shown.contains(.misc) || s26 { out.append(group("misc", [.misc])) }
        if valve {
            out.append(Group(id: SchematicID.touchpad, members: [SchematicID.touchpad], own: [], rows: [
                Row(id: "lpad", name: "L pad", text: p.label(.touchpad), part: .touchpad, color: p.targetTint(.touchpad) ?? p.inheritedTint(.touchpad), changed: p.changed(.touchpad)),
            ], side: .left))
            out.append(group("paddle2", [.paddle2], side: .left))
            out.append(group("paddle1", [.paddle1], side: .right))
        }
        if s26 {
            out.append(group("lpaddles", [.paddle2, .paddle4], side: .left))
            out.append(group("rpaddles", [.paddle1, .paddle3], side: .right))
            for side in 0..<2 {
                let click: I = side == 0 ? .touchpad : .rpclick
                out.append(Group(id: SchematicID.pad(side), members: [SchematicID.pad(side)], own: [], rows: [
                    Row(id: "pad\(side)", name: side == 0 ? "L pad" : "R pad", text: p.label(click), part: .steamPad(side),
                        color: p.targetTint(click) ?? p.inheritedTint(click), changed: p.changed(click)),
                ], side: side == 0 ? .left : .right))
            }
        }
        if ps, p.picture?.touchpad != nil {
            // The touchpad: its click, and the zones the profile uses (top left, top right, bottom left, bottom right).
            var rows = [Row(id: "tpad", name: "Pad", text: p.label(.touchpad), part: .touchpad, color: p.targetTint(.touchpad) ?? p.inheritedTint(.touchpad), changed: p.changed(.touchpad))]
            let corners = ["◸", "◹", "◺", "◿"]
            for (n, (touch, click)) in zip([I.tz1, .tz2, .tz3, .tz4], [I.tc1, .tc2, .tc3, .tc4]).enumerated() {
                if p.mapped(touch) { rows.append(row(touch, corners[n] + " touch")) }
                if p.mapped(click) { rows.append(row(click, corners[n] + " click")) }
            }
            out.append(Group(id: SchematicID.touchpad, members: [SchematicID.touchpad], own: [], rows: rows, side: nil))
        }
        return out
    }

    /// A control's name in its row: what's printed on it, short.
    static func chip(_ i: I, _ p: ControllerPicture) -> String {
        if let l = p.custom?.label(i) { return l }
        let family = p.family
        switch i {
        case .ltfull, .rtfull:
            let t = (i == .ltfull ? I.lt : .rt).title(family)
            return t + " full"
        case .up, .down, .left, .right, .a, .b, .x, .y: return p.steam2026Layout ? Steam2026PictureGeometry.Control(rawValue: i.rawValue)?.title ?? i.title(family) : p.short(i)
        case .misc where family == .steam2026: return "QAM"
        case .paddle1, .paddle2, .paddle3, .paddle4:
            if family == .steam2026 { return Steam2026PictureGeometry.Control(rawValue: i.rawValue)?.title ?? i.title(family) }
            if family == .valve { return i == .paddle1 ? "R grip" : "L grip" }
            return "P" + String(i.rawValue.last!)
        default:
            let t = i.title(family)
            return t.count <= 7 ? t : p.short(i)
        }
    }
}
