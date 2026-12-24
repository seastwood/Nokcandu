import SwiftUI
import AppKit
import UniformTypeIdentifiers
import NokcanduCore

extension Notification.Name { static let controllerLayoutsChanged = Notification.Name("nokcandu.controllerLayoutsChanged") }

/// A custom controller layout with its image decoded, ready to draw.
struct LoadedControllerLayout: Equatable {
    let layout: ControllerLayout
    let image: NSImage?
    static func == (a: Self, b: Self) -> Bool { a.layout == b.layout }

    typealias Target = ControllerLayout.Target
    /// The layout's controls on the picture, by their geometry id (`SchematicID` for sticks and the touchpad, the
    /// input's raw value for the rest).
    static func key(_ t: Target) -> String {
        switch t {
        case .stick(let s): SchematicID.stick(s)
        case .input(.touchpad): SchematicID.touchpad
        case .input(let i): i.rawValue
        }
    }
    func label(_ i: PadProfiles.Input) -> String? { layout.control(.input(i))?.label }
    var inputs: [PadProfiles.Input] { layout.targets.compactMap { if case .input(let i) = $0.target, i != .touchpad { return i }; return nil } }
    var hasTouchpad: Bool { layout.control(.input(.touchpad)) != nil }
    func hasStick(_ s: Int) -> Bool { layout.control(.stick(s)) != nil }

    /// Room under the image for the Gyro and Rumble buttons.
    static let strip: CGFloat = 34
    /// The picture's height for a width: the image at its proportions, and the strip below it.
    func height(for width: CGFloat) -> CGFloat { (width / layout.drawnAspect).rounded() + Self.strip }
    /// The image's place in a picture of `size` (above the strip).
    func imageRect(_ size: CGSize) -> CGRect {
        layout.imageRect(in: CGSize(width: size.width, height: max(1, size.height - Self.strip)))
    }
    func gyroStrip(_ size: CGSize) -> CGRect {
        let img = imageRect(size)
        return CGRect(x: size.width / 2 - 92, y: img.maxY + 4, width: 184, height: Self.strip - 6)
    }
}

/// The custom controller layouts imported on this Mac, which controllers use which, and the controllers connected
/// now (to pick a profile's picture). Files live in `ControllerLayoutLibrary.standardFolder`.
@MainActor
final class ControllerLayoutStore: ObservableObject {
    static let shared = ControllerLayoutStore()
    @Published private(set) var layouts: [ControllerLayout] = []
    @Published private(set) var unreadable: [(file: String, problem: String)] = []
    @Published private(set) var assignments: [String: String] = [:]
    /// Connected gamepads' "VVVV:PPPP", in the order macOS lists them.
    @Published private(set) var connectedIDs: [String] = []
    private var images = ControllerLayoutImageCache<NSImage>()
    private var observers: [NSObjectProtocol] = []
    var library = ControllerLayoutLibrary()

    private init() {
        reload()
        observers.append(NotificationCenter.default.addObserver(forName: .hidDevicesChanged, object: nil, queue: .main) { [weak self] _ in
            MainActor.assumeIsolated { self?.refreshConnected() }
        })
    }

    func reload() {
        let scan = library.scan()
        // Layout checks (--ui-check, --mapping-check) never read the user's layouts.
        layouts = AppModel.inert ? [] : scan.layouts
        unreadable = AppModel.inert ? [] : scan.unreadable
        assignments = AppModel.inert ? [:] : library.assignments()
        images.keep(only: layouts)
        refreshConnected()
    }
    func refreshConnected() {
        guard !AppModel.inert else { return }
        let ids = Controllers.connected().filter { $0.kind == .gamepad && $0.vendorID != 0 }.map(\.ids)
        if ids != connectedIDs { connectedIDs = ids }
    }
    private func changed() {
        reload()
        NotificationCenter.default.post(name: .controllerLayoutsChanged, object: nil)
    }

    func image(_ l: ControllerLayout) -> NSImage? {
        images.image(for: l) { NSImage(data: $0) }
    }
    func loaded(_ id: String?) -> LoadedControllerLayout? {
        guard let id, let l = layouts.first(where: { $0.id == id }) else { return nil }
        return LoadedControllerLayout(layout: Self.withAspect(l, image(l)), image: image(l))
    }
    /// A layout being edited (Edit Layout), drawn with its saved image.
    func loadedDraft(_ l: ControllerLayout) -> LoadedControllerLayout {
        LoadedControllerLayout(layout: Self.withAspect(l, image(l)), image: image(l))
    }
    /// A layout whose image size couldn't be read from its bytes takes it from the decoded image.
    static func withAspect(_ l: ControllerLayout, _ image: NSImage?) -> ControllerLayout {
        guard l.aspect == nil, let s = image?.size, s.width > 0, s.height > 0 else { return l }
        var l = l; l.aspect = Double(s.width / s.height); return l
    }

    /// The layout a profile's picture uses (see `ControllerLayout.resolve`).
    func layoutID(for profile: PadProfiles.Profile) -> String? {
        ControllerLayout.resolve(profileChoice: profile.controllerLayout, connected: connectedIDs, assignments: assignments, available: Set(layouts.map(\.id)))
    }
    /// The layout connected controllers would give a profile that makes no choice of its own.
    var controllersLayoutID: String? {
        ControllerLayout.resolve(profileChoice: nil, connected: connectedIDs, assignments: assignments, available: Set(layouts.map(\.id)))
    }

    // MARK: Changes

    func save(_ layout: ControllerLayout) throws -> ControllerLayoutLibrary.Outcome {
        defer { changed() }
        return try library.save(layout)
    }
    func delete(_ id: String) throws {
        defer { changed() }
        try library.delete(id)
    }
    /// Saves a layout edited in the profile editor, keeping the version it replaces (`restorePrevious`).
    func saveEdit(_ layout: ControllerLayout) throws {
        defer { changed() }
        try library.save(layout, keepingPrevious: true)
    }
    func hasPrevious(_ id: String) -> Bool { FileManager.default.fileExists(atPath: library.previousURL(for: id).path) }
    func restorePrevious(_ id: String) throws {
        defer { changed() }
        try library.restorePrevious(id)
    }
    /// Saves a copy of a layout where the user chooses, to share it or send a corrected file back.
    static func export(_ layout: ControllerLayout) throws {
        let panel = NSSavePanel()
        panel.title = "Export “\(layout.name)”"
        panel.nameFieldStringValue = layout.name.replacingOccurrences(of: "/", with: "-") + "." + ControllerLayout.fileExtension
        panel.allowedContentTypes = [fileTypes[0]]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try layout.encoded().write(to: url, options: .atomic)
    }
    func assign(_ id: String?, to controller: String) {
        try? library.assign(id, to: controller)
        changed()
    }
    func users(of id: String) -> (controllers: [String], profiles: [String]) {
        library.users(of: id, profiles: PadProfiles.profiles())
    }
    func reveal(_ id: String?) {
        try? FileManager.default.createDirectory(at: library.folder, withIntermediateDirectories: true)
        if let id, FileManager.default.fileExists(atPath: library.url(for: id).path) { NSWorkspace.shared.activateFileViewerSelecting([library.url(for: id)]) }
        else { NSWorkspace.shared.open(library.folder) }
    }

    static var fileTypes: [UTType] { [UTType(filenameExtension: ControllerLayout.fileExtension) ?? .json, .json] }

    /// Asks for a layout file and reads it (nil: cancelled).
    static func chooseFile(title: String) -> URL? {
        let panel = NSOpenPanel()
        panel.title = title
        panel.allowedContentTypes = fileTypes
        panel.allowsMultipleSelection = false
        return panel.runModal() == .OK ? panel.url : nil
    }
    static func read(_ url: URL) -> Result<ControllerLayout.Parsed, ControllerLayout.Problem> {
        do { return .success(try ControllerLayout.parse(Data(contentsOf: url))) }
        catch let p as ControllerLayout.Problem { return .failure(p) }
        catch { return .failure(.init("Couldn't read “\(url.lastPathComponent)”: \(error.localizedDescription)")) }
    }

    /// Saves a list of a controller's controls with their layout names, for writing a layout.
    static func exportControls(name: String, ids: String?, family: Controllers.Family?, extras: Set<PadProfiles.Input>) {
        let panel = NSSavePanel()
        panel.title = "Export Controls"
        panel.nameFieldStringValue = name.replacingOccurrences(of: "/", with: "-") + " controls.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        try? ControllerLayout.controlList(name: name, ids: ids, family: family, extras: extras).write(to: url, options: .atomic)
    }
}

/// A layout file waiting for the user's answer (imported from a drop or the Import button).
struct PendingLayoutImport: Identifiable {
    var id: String { parsed.layout.id }
    let parsed: ControllerLayout.Parsed
    /// The layout with the same id already imported (importing replaces it).
    let existing: ControllerLayout?
    var message: String {
        var lines: [String] = []
        let l = parsed.layout
        lines.append("\(l.controls.count) controls" + (l.buttonStyle.map { ", \($0.title) button names" } ?? ""))
        if let e = existing { lines.append("It replaces the layout “\(e.name)” (same id). Profiles and controllers using it keep it.") }
        if !parsed.warnings.isEmpty { lines.append("Notes:\n• " + parsed.warnings.prefix(8).joined(separator: "\n• ") + (parsed.warnings.count > 8 ? "\n• …and \(parsed.warnings.count - 8) more" : "")) }
        return lines.joined(separator: "\n\n")
    }
}

// MARK: - Settings › Controllers › Layouts

/// Custom controller layouts: import, replace, reveal and delete, and the format's documentation.
struct ControllerLayoutsSection: View {
    @ObservedObject private var store = ControllerLayoutStore.shared
    @State private var pending: PendingLayoutImport?
    @State private var replacing: ControllerLayout?
    @State private var deleting: ControllerLayout?
    @State private var error: String?
    static let docsURL = URL(string: "https://github.com/seastwood/Nokcandu/blob/main/docs/custom-controller-layouts.md")!

    var body: some View {
        Section {
            VStack(alignment: .leading, spacing: 4) {
                Text("A picture of your own for any controller, drawn in the profile editor in place of the built-in one. A layout is a JSON file with the controller's image and where each control is on it; ControllerKeys layouts work too. To correct one (a button in the wrong place, two the wrong way round), open a profile that uses it and click Edit Layout.")
                    .font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                Link("Layout format and instructions for AI coding agents", destination: Self.docsURL).font(.callout)
            }
            if store.layouts.isEmpty {
                Text("No layouts yet. Import one, or add the example to see how it works.").foregroundStyle(.secondary)
            }
            ForEach(store.layouts) { l in row(l) }
            ForEach(store.unreadable, id: \.file) { bad in
                Label("\(bad.file): \(bad.problem)", systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange)
                    .fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Button("Import…") { importFile(replacing: nil) }
                if !store.layouts.contains(where: { $0.id == ControllerLayout.example.id }) {
                    Button("Add Example") { save(ControllerLayout.example) }
                        .help("An original example layout with every usual control, to try the views and to start from")
                }
                Spacer()
                Button("Open Folder") { store.reveal(nil) }
            }
            if let error {
                Label(error, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        } header: {
            Text("Layouts")
        }
        .alert(pending.map { $0.existing == nil ? "Import “\($0.parsed.layout.name)”?" : "Replace “\($0.existing!.name)”?" } ?? "",
               isPresented: Binding(get: { pending != nil }, set: { if !$0 { pending = nil } }), presenting: pending) { p in
            Button(p.existing == nil ? "Import" : "Replace") { save(p.parsed.layout) }
            Button("Cancel", role: .cancel) {}
        } message: { p in Text(p.message) }
        .confirmationDialog(deleting.map { "Delete the layout “\($0.name)”?" } ?? "", isPresented: Binding(get: { deleting != nil }, set: { if !$0 { deleting = nil } }),
                            titleVisibility: .visible, presenting: deleting) { l in
            Button("Delete", role: .destructive) {
                do { try store.delete(l.id); error = nil } catch { self.error = "Couldn't delete it: \(error.localizedDescription)" }
            }
        } message: { l in Text(deleteMessage(l)) }
    }

    func row(_ l: ControllerLayout) -> some View {
        let users = store.users(of: l.id)
        return HStack(spacing: 12) {
            Group {
                if let img = store.image(l) { Image(nsImage: img).resizable().aspectRatio(contentMode: .fit) }
                else { Image(systemName: "photo").foregroundStyle(.tertiary) }
            }
            .frame(width: 64, height: 44)
            VStack(alignment: .leading, spacing: 2) {
                Text(l.name).font(.body.weight(.medium)).lineLimit(1)
                Text(usage(l, users)).font(.caption).foregroundStyle(.secondary).lineLimit(2)
            }
            Spacer(minLength: 8)
            Menu {
                Button("Replace…") { importFile(replacing: l) }
                Button("Export…") {
                    do { try ControllerLayoutStore.export(l); error = nil } catch { self.error = "Couldn't export it: \(error.localizedDescription)" }
                }
                .help("Saves a copy of the layout, with any corrections made in the profile editor, to share")
                if store.hasPrevious(l.id) {
                    Button("Restore Previous Version") {
                        do { try store.restorePrevious(l.id); error = nil } catch { self.error = "Couldn't restore it: \(error.localizedDescription)" }
                    }
                    .help("Puts back the version before the last edit or restore. The version it replaces is kept, so choosing this again undoes it.")
                }
                Button("Show in Finder") { store.reveal(l.id) }
                Divider()
                Button("Delete…", role: .destructive) { deleting = l }
            } label: { Image(systemName: "ellipsis.circle") }
            .menuStyle(.borderlessButton).fixedSize()
            .accessibilityLabel("Actions for \(l.name)")
        }
        .padding(.vertical, 2)
    }

    func usage(_ l: ControllerLayout, _ users: (controllers: [String], profiles: [String])) -> String {
        var parts = ["\(l.controls.count) controls"]
        if !users.controllers.isEmpty { parts.append("controllers " + users.controllers.joined(separator: ", ")) }
        if !users.profiles.isEmpty { parts.append("profiles " + users.profiles.joined(separator: ", ")) }
        if users.controllers.isEmpty && users.profiles.isEmpty { parts.append("not chosen anywhere yet") }
        return parts.joined(separator: " · ")
    }

    func deleteMessage(_ l: ControllerLayout) -> String {
        let users = store.users(of: l.id)
        var lines: [String] = []
        if !users.profiles.isEmpty { lines.append("Profiles using it: " + users.profiles.joined(separator: ", ") + ".") }
        if !users.controllers.isEmpty { lines.append("Controllers using it: " + users.controllers.joined(separator: ", ") + ".") }
        if lines.isEmpty { lines.append("No profile or controller uses it.") }
        else { lines.append("They go back to the automatic picture. Their mappings don't change.") }
        return lines.joined(separator: "\n")
    }

    func importFile(replacing target: ControllerLayout?) {
        guard let url = ControllerLayoutStore.chooseFile(title: target == nil ? "Import Layout" : "Replace “\(target!.name)”") else { return }
        switch ControllerLayoutStore.read(url) {
        case .failure(let p): error = p.message
        case .success(var parsed):
            error = nil
            // Replace keeps the layout's id, so everything using it gets the revised file.
            if let target, parsed.layout.id != target.id {
                parsed.warnings.insert("The file's id “\(parsed.layout.id)” is replaced with this layout's, “\(target.id)”.", at: 0)
                parsed.layout.id = target.id
            }
            pending = PendingLayoutImport(parsed: parsed, existing: store.layouts.first { $0.id == parsed.layout.id })
        }
    }
    func save(_ l: ControllerLayout) {
        do { _ = try store.save(l); error = nil } catch { self.error = "Couldn't save the layout: \(error.localizedDescription)" }
    }
}

/// A controller's picture (Settings › Controllers, on its card): built in, or one of the custom layouts.
struct ControllerLayoutPicker: View {
    let ids: String
    let name: String
    let family: Controllers.Family?
    let extras: Set<PadProfiles.Input>
    @ObservedObject private var store = ControllerLayoutStore.shared

    var body: some View {
        LabeledContent {
            HStack(spacing: 8) {
                Picker("Picture", selection: Binding(get: { store.assignments[ids].flatMap { id in store.layouts.contains { $0.id == id } ? id : nil } ?? "" },
                                                     set: { store.assign($0.isEmpty ? nil : $0, to: ids) })) {
                    Text("Built in").tag("")
                    if !store.layouts.isEmpty { Divider() }
                    ForEach(store.layouts) { Text($0.name).tag($0.id) }
                }
                .labelsHidden().fixedSize()
                Button("Export Controls…") { ControllerLayoutStore.exportControls(name: name, ids: ids, family: family, extras: extras) }
                    .help("Saves this controller's controls with the names a layout file uses, to give an AI agent with a photo of the controller (see Layouts below)")
            }
        } label: {
            VStack(alignment: .leading, spacing: 1) {
                Text("Picture")
                Text("In the profile editor, for profiles that don't choose one").font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}

// MARK: - Drawing a custom layout

extension ControllerPicture {
    /// The layout's image, each control's region outlined over it in the colour its mapping comes in (the layer
    /// it switches to, Base's when inherited, else the edited layer's), filled while held, and outlined in the
    /// edited layer's colour when selected. Gyro and Rumble sit in a strip under the image.
    func customDiagram(_ custom: LoadedControllerLayout) -> some View {
        GeometryReader { geo in
            let img = custom.imageRect(geo.size)
            let strip = custom.gyroStrip(geo.size)
            ZStack {
                Group {
                    if let image = custom.image {
                        Image(nsImage: image).resizable().interpolation(.high)
                    } else {
                        RoundedRectangle(cornerRadius: 12).fill(Color.primary.opacity(0.08))
                            .overlay(Text("This layout's image can't be shown").font(.caption).foregroundStyle(.secondary))
                    }
                }
                .frame(width: img.width, height: img.height)
                .position(x: img.midX, y: img.midY)
                .accessibilityHidden(true)
                ForEach(custom.layout.targets.map(\.target), id: \.self) { t in
                    if let c = custom.layout.control(t) {
                        let r = ControllerLayout.rect(c, in: img)
                        customRegion(t, shape: custom.layout.shape(t), size: r.size).position(x: r.midX, y: r.midY)
                            .highPriorityGesture(layoutDrag(t, from: c.rect, image: img.size, resize: false), including: layoutMove == nil ? .subviews : .all)
                    }
                }
                if layoutMove != nil, let t = selection.layoutTarget, let c = custom.layout.control(t) {
                    // The selected region's corner: drag it to resize the region.
                    let r = ControllerLayout.rect(c, in: img)
                    RoundedRectangle(cornerRadius: 2).fill(tint).overlay(RoundedRectangle(cornerRadius: 2).stroke(Color.white, lineWidth: 1.5))
                        .frame(width: 11, height: 11)
                        .contentShape(Rectangle().inset(by: -5))
                        .position(x: r.maxX, y: r.maxY)
                        .gesture(layoutDrag(t, from: c.rect, image: img.size, resize: true))
                        .help("Drag to resize")
                        .accessibilityLabel("Resize \(t.title(family))")
                }
                if captions { fittedCaptions(geo.size) }
                HStack(spacing: 8) {
                    pictureButton("Gyro", "gyroscope", .gyro, 0.9).accessibilityLabel("Gyro settings")
                    pictureButton("Rumble", "waveform.path", .feedback, 0.9).accessibilityLabel("Rumble settings")
                }
                .position(x: strip.midX, y: strip.midY)
            }
        }
    }

    /// Edit Layout: moving a region (or, `resize`, its size from the bottom-right corner) by dragging it.
    func layoutDrag(_ t: ControllerLayout.Target, from rect: CGRect, image: CGSize, resize: Bool) -> some Gesture {
        DragGesture(minimumDistance: 3)
            .onChanged { g in
                guard let move = layoutMove, image.width > 0, image.height > 0 else { return }
                let began = layoutDragStart?.at != g.startLocation
                if began { layoutDragStart = (g.startLocation, rect); selection = ControllerProfileEditor.Part(layoutTarget: t) }
                let start = layoutDragStart?.rect ?? rect
                let dx = g.translation.width / image.width, dy = g.translation.height / image.height
                // Resizing stops at the image's edge (the region doesn't slide over to make room).
                move(t, resize ? CGRect(x: start.minX, y: start.minY, width: min(start.width + dx, 1 - start.minX), height: min(start.height + dy, 1 - start.minY))
                               : start.offsetBy(dx: dx, dy: dy), began)
            }
            .onEnded { _ in layoutDragStart = nil }
    }

    static func regionShape(_ s: ControllerLayout.Shape, _ size: CGSize) -> AnyShape {
        let m = min(size.width, size.height)
        switch s {
        case .circle: return AnyShape(Ellipse())
        case .pill: return AnyShape(Capsule())
        case .rounded: return AnyShape(RoundedRectangle(cornerRadius: m * 0.3, style: .continuous))
        case .arm: return AnyShape(RoundedRectangle(cornerRadius: m * 0.22, style: .continuous))
        }
    }

    @ViewBuilder func customRegion(_ t: ControllerLayout.Target, shape: ControllerLayout.Shape, size: CGSize) -> some View {
        let outline = Self.regionShape(shape, size)
        switch t {
        case .stick(let s):
            let click: I = s == 0 ? .ls : .rs
            let p = sticks.indices.contains(s) ? sticks[s] : .zero
            let selected = selection == .stick(s) || selection == .input(click)
            let color = stickTint(s)
            let mapped = stickLabel(s) != nil || self.mapped(click)
            Button { selection = .stick(s) } label: {
                ZStack {
                    regionBody(outline, color: color, mapped: mapped, held: pressed.contains(click), selected: selected)
                    let travel = max(2, min(size.width, size.height) / 2 - 5)
                    Circle().fill(Color.white.opacity(0.9)).overlay(Circle().stroke(Color.black.opacity(0.5), lineWidth: 1))
                        .frame(width: 8, height: 8).offset(x: p.x * travel, y: -p.y * travel)
                }
                .frame(width: size.width, height: size.height)
                .overlay(alignment: .topTrailing) { if stickChanged(s) || changed(click) { ChangeDot(color: tint) } }
                .contentShape(outline)
            }
            .buttonStyle(.plain)
            .help((s == 0 ? "Left stick" : "Right stick") + (stickLabel(s).map { ": \($0)" } ?? ""))
            .accessibilityLabel((s == 0 ? "Left stick" : "Right stick") + (stickLabel(s).map { ": \($0)" } ?? ""))
        case .input(let i):
            let touchpad = i == .touchpad
            let selected = touchpad ? selection == .touchpad || selection == .input(.touchpad) : selection == .input(i)
            Button { selection = touchpad ? .touchpad : .input(i) } label: {
                regionBody(outline, color: mappingTint(i), mapped: mapped(i), held: pressed.contains(i), selected: selected)
                    .overlay {
                        if touchpad, PadTouchpadSurface.isUsed(tester.touchpadSettings) {
                            TouchpadFace(settings: tester.touchpadSettings, held: pressed, label: label, color: mappingTint, size: size)
                        }
                    }
                    .frame(width: size.width, height: size.height)
                    .overlay(alignment: .topTrailing) { if changed(i) { ChangeDot(color: tint) } }
                    .contentShape(outline)
            }
            .buttonStyle(.plain)
            .help(i.title(family) + (label(i).map { ": \($0)" } ?? ""))
            .accessibilityLabel((touchpad ? "Touchpad settings" : i.title(family)) + (label(i).map { ": \($0)" } ?? ""))
        }
    }

    /// A region over the photo: readable on any image (a dark rim under the coloured outline).
    func regionBody(_ outline: AnyShape, color: Color, mapped: Bool, held: Bool, selected: Bool) -> some View {
        let line: CGFloat = selected ? 2.5 : mapped ? 1.75 : 1
        let stroke: Color = selected ? tint : mapped ? color : Color.white.opacity(0.7)
        return outline
            .fill(held ? color.opacity(0.55) : mapped ? color.opacity(0.18) : Color.white.opacity(0.001))
            .overlay(outline.stroke(Color.black.opacity(0.45), lineWidth: line + 1.5))
            .overlay(outline.stroke(stroke, lineWidth: line))
            .overlay { if selected { outline.layerStroke(tint, lineWidth: line, edged: true) } }
    }
}

extension ControllerProfileEditor.Part {
    /// The layout control a selected part is on the picture (nil: a part a layout doesn't place).
    var layoutTarget: ControllerLayout.Target? {
        switch self {
        case .stick(let s): .stick(s)
        case .touchpad: .input(.touchpad)
        case .input(let i): ControllerLayout.Target(pressed: i)
        default: nil
        }
    }
    init(layoutTarget t: ControllerLayout.Target) {
        switch t {
        case .stick(let s): self = .stick(s)
        case .input(.touchpad): self = .touchpad
        case .input(let i): self = .input(i)
        }
    }
}

// MARK: - A custom layout in the schematic view

extension MappingSchematicView {
    /// One panel per group of the layout (each control in no group has its own). A panel's `dx` picks its column
    /// (none: the side its controls are on, the middle ones alternating) and `dy` where it sits; `MappingSchematic`
    /// still keeps every panel inside the picture, off the controls and off the other panels.
    static func customGroups(_ p: ControllerPicture, _ custom: LoadedControllerLayout) -> [Group] {
        func row(_ i: I, _ name: String? = nil) -> Row {
            Row(id: i.rawValue, name: name ?? chip(i, p), text: p.label(i), part: .input(i), color: p.targetTint(i) ?? p.inheritedTint(i), changed: p.changed(i))
        }
        var out: [Group] = []
        for g in custom.layout.groups {
            let cross = g.arrangement == .cross
            var members = g.members
            if cross {
                // Clockwise from the top, as the built-in pictures list the D-pad and face buttons. The panel is a
                // list like every other (its controls' names lined up on the controller's side): drawn as a cross,
                // the left and right controls shared one row and cut their mappings short.
                let rects = members.compactMap { custom.layout.control($0)?.rect }
                let cx = rects.map(\.midX).reduce(0, +) / 4, cy = rects.map(\.midY).reduce(0, +) / 4
                func angle(_ t: ControllerLayout.Target) -> Double {
                    if case .input(let i) = t, let n = [I.up, .right, .down, .left].firstIndex(of: i) { return Double(n) }
                    guard let r = custom.layout.control(t)?.rect else { return 0 }
                    let a = atan2(Double(r.midX - cx), Double(cy - r.midY)) / (.pi / 2)
                    return a < -0.5 ? a + 4 : a
                }
                members.sort { angle($0) < angle($1) }
            }
            var rows: [Row] = []
            for t in members {
                switch t {
                case .stick(let s):
                    let click: I = s == 0 ? .ls : .rs
                    rows.append(Row(id: "stick\(s)", name: s == 0 ? "L stick" : "R stick", text: p.stickLabel(s) ?? "Stick", part: .stick(s),
                                    color: p.stickInheritedTint(s), changed: p.stickChanged(s)))
                    rows.append(row(click, p.psLayout ? (s == 0 ? "L3" : "R3") : s == 0 ? "LS ●" : "RS ●"))
                case .input(.touchpad):
                    rows.append(Row(id: "tpad", name: "Pad", text: p.label(.touchpad), part: .touchpad,
                                    color: p.targetTint(.touchpad) ?? p.inheritedTint(.touchpad), changed: p.changed(.touchpad)))
                    let corners = ["◸", "◹", "◺", "◿"]
                    for (n, (touch, click)) in zip([I.tz1, .tz2, .tz3, .tz4], [I.tc1, .tc2, .tc3, .tc4]).enumerated() {
                        if p.mapped(touch) { rows.append(row(touch, corners[n] + " touch")) }
                        if p.mapped(click) { rows.append(row(click, corners[n] + " click")) }
                    }
                case .input(let i):
                    rows.append(row(i))
                    if i == .lt || i == .rt, !cross { rows.append(row(i == .lt ? .ltfull : .rtfull)) }
                }
            }
            let keys = members.map(LoadedControllerLayout.key)
            let dx = g.panel?.dx ?? 0
            out.append(Group(id: keys.count == 1 ? keys[0] : g.id, members: keys, own: Set(keys), rows: rows,
                             side: dx < -0.001 ? .left : dx > 0.001 ? .right : nil,
                             preferredDY: g.panel?.dy.map { CGFloat($0) }))
        }
        return out
    }
}

extension View {
    /// A compact caption over a custom layout's photo: on a plate of the window's colour, so it reads on any image.
    @ViewBuilder func photoBacking(_ on: Bool) -> some View {
        if on {
            self.padding(.horizontal, 2).background(RoundedRectangle(cornerRadius: 3).fill(Color(nsColor: .windowBackgroundColor).opacity(0.85)))
        } else { self }
    }
}
