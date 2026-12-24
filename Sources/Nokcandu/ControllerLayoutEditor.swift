import SwiftUI
import NokcanduCore

/// Edit Layout: correcting a custom controller layout on the profile editor's picture. Click a region, then say
/// which control it really is (choosing one already on the picture swaps the two, so a Home and Capture placed the
/// wrong way round take one click) or press it on the controller; rename it, change its outline, drag it to move it
/// or its corner to resize it, add a control that's missing or remove one. Nothing is written until Save, which
/// replaces the layout's file (same id, so every profile and controller using it gets the correction) and keeps
/// the version before (Settings › Controllers › Layouts › Restore Previous Version).
extension ControllerProfileEditor {
    var editingLayout: Bool { layoutDraft != nil }

    /// The layout as it was when the edit began.
    var layoutBeforeEdit: ControllerLayout? { layoutDraft == nil ? nil : layoutEditBase }
    var layoutEdited: Bool { layoutDraft != nil && layoutDraft != layoutBeforeEdit }

    func beginLayoutEdit(_ id: String) {
        guard let l = layoutStore.layouts.first(where: { $0.id == id }) else { return }
        assigner.on = false
        layoutUndo = []
        layoutUndoKey = nil
        layoutListening = false
        layoutEditError = nil
        layoutDraft = l
        layoutEditBase = l
        if selection.layoutTarget.flatMap({ l.control($0) }) == nil, let first = l.targets.first?.target {
            selection = Part(layoutTarget: first)
        }
        revealSettings()
    }
    func endLayoutEdit() {
        layoutDraft = nil
        layoutEditBase = nil
        layoutUndo = []
        layoutListening = false
        layoutEditError = nil
    }
    func saveLayoutEdit() {
        guard var l = layoutDraft else { return }
        if l.name.trimmingCharacters(in: .whitespaces).isEmpty { l.name = layoutBeforeEdit?.name ?? "Custom controller" }
        guard l != layoutBeforeEdit else { endLayoutEdit(); return }
        do {
            try layoutStore.saveEdit(l)
            endLayoutEdit()
        } catch {
            layoutEditError = "Couldn't save the layout: \(error.localizedDescription)"
        }
    }
    /// The layout replaced or deleted elsewhere (Settings, a dropped file) while it is edited: the edit ends, so
    /// Save can't bring back a deleted layout or overwrite a newer version with a draft of the old one.
    /// `layouts`: the new list (`@Published` sends it before the store holds it).
    func layoutsChanged(_ layouts: [ControllerLayout]) {
        guard let base = layoutEditBase, layouts.first(where: { $0.id == base.id }) != base else { return }
        endLayoutEdit()
    }
    /// One change to the draft. `step` names a change that goes on (typing a name, a drag): its changes after the
    /// first make one undo step.
    func editLayout(_ l: ControllerLayout, step: String? = nil, continuing: Bool = false) {
        guard let d = layoutDraft, l != d else { return }
        if !continuing && (step == nil || step != layoutUndoKey) { layoutUndo.append(d) }
        layoutUndoKey = step
        layoutDraft = l
    }
    func undoLayoutEdit() {
        guard let last = layoutUndo.popLast() else { return }
        layoutUndoKey = nil
        layoutDraft = last
        if selection.layoutTarget.flatMap({ last.control($0) }) == nil, let first = last.targets.first?.target {
            selection = Part(layoutTarget: first)
        }
    }
    /// Dragging a region on the picture.
    func moveLayoutControl(_ t: ControllerLayout.Target, to rect: CGRect, began: Bool) {
        guard let d = layoutDraft else { return }
        editLayout(d.moving(t, to: rect), step: "move", continuing: !began)
    }
    /// A press on the controller while waiting for one: the selected region is the control pressed.
    func layoutPressed(_ now: Set<PadProfiles.Input>) {
        defer { layoutLastPressed = now }
        guard layoutListening, let d = layoutDraft, let t = selection.layoutTarget, d.control(t) != nil else { return }
        guard let pressed = now.subtracting(layoutLastPressed).compactMap({ ControllerLayout.Target(pressed: $0) })
                .sorted(by: { $0.name < $1.name }).first else { return }
        layoutListening = false
        editLayout(d.reassigning(t, to: pressed))
        selection = Part(layoutTarget: pressed)
    }

    /// Above the picture while editing: what to do, Cancel and Save.
    var layoutEditBar: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack(spacing: 8) {
                Image(systemName: "pencil.and.outline").foregroundStyle(Color.accentColor)
                VStack(alignment: .leading, spacing: 1) {
                    Text("Editing the layout “\(layoutDraft?.name ?? "")”").font(.callout.weight(.medium)).lineLimit(1)
                    Text("Click a control, then choose what it is or press it on the controller. Drag a control to move it, its corner to resize it.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                Spacer(minLength: 8)
                Button("Cancel") { endLayoutEdit() }
                    .help(layoutEdited ? "Leave without saving the changes" : "Leave Edit Layout")
                // No Return shortcut: Return in the name fields would save and leave.
                Button("Save") { saveLayoutEdit() }
                    .buttonStyle(.borderedProminent)
                    .disabled(!layoutEdited)
                    .help("Replace the layout's file with these changes, for every profile and controller using it. The version before is kept: Settings › Controllers › Layouts › Restore Previous Version.")
            }
            if let e = layoutEditError {
                Label(e, systemImage: "exclamationmark.triangle").font(.caption).foregroundStyle(.orange).fixedSize(horizontal: false, vertical: true)
            }
        }
        .padding(8)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 8).fill(Color.accentColor.opacity(0.12)))
    }

    /// The settings panel while editing: the selected region, and the layout's name and button names.
    @ViewBuilder var layoutInspector: some View {
        if let draft = layoutDraft {
            let fam = draft.buttonStyle?.family
            if let t = selection.layoutTarget, let c = draft.control(t) {
                Section {
                    Picker("This is", selection: Binding(get: { t }, set: { new in
                        editLayout(draft.reassigning(t, to: new))
                        selection = Part(layoutTarget: new)
                    })) {
                        ForEach(ControllerLayout.placeableTargets, id: \.self) { o in
                            Text(o == t || draft.control(o) == nil ? o.title(fam) : "\(o.title(fam)) (swap)").tag(o)
                        }
                    }
                    .help("The control this region is on the controller. Choosing one already on the picture swaps the two regions' controls.")
                    if layoutListening {
                        HStack {
                            Label("Press the button on the controller…", systemImage: "gamecontroller").foregroundStyle(Color.accentColor)
                            Spacer()
                            Button("Cancel") { layoutListening = false }
                        }
                    } else {
                        Button { layoutListening = true } label: { Label("Press It on the Controller", systemImage: "hand.point.up.left") }
                            .help("Then press the button this region is on the controller (click a stick for a stick). With the controller connected.")
                    }
                    TextField("Name on the picture", text: Binding(get: { c.label ?? "" }, set: { editLayout(draft.relabelling(t, $0), step: "label:\(t.name)") }),
                              prompt: Text(t.title(fam)))
                        .help("Shown in place of the button names' usual one, e.g. the symbol printed on the button. Up to 12 characters.")
                    Picker("Outline", selection: Binding(get: { c.shape }, set: { editLayout(draft.reshaping(t, $0)) })) {
                        Text("Usual (\(ControllerLayout.defaultShape(t).rawValue.capitalized))").tag(ControllerLayout.Shape?.none)
                        ForEach(ControllerLayout.Shape.allCases, id: \.self) { Text($0.rawValue.capitalized).tag(Optional($0)) }
                    }
                    Button(role: .destructive) {
                        let after = draft.removing(t)
                        editLayout(after)
                        if let first = after.targets.first?.target { selection = Part(layoutTarget: first) }
                    } label: { Label("Remove from the Picture", systemImage: "minus.circle") }
                        .disabled(draft.controls.count <= 1)
                } header: {
                    InspectorTitle(title: t.title(fam), subtitle: "On the picture · " + (c.label.map { "shown as “\($0)”" } ?? "its usual name"), symbol: "rectangle.dashed")
                } footer: {
                    Text("Swapped buttons: choose the other one in This is, or click Press It on the Controller and press the button this region really is.")
                        .font(.caption).foregroundStyle(.secondary)
                }
            } else {
                Section {
                    Text("Click a control on the picture to say which button it is, rename it or remove it.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            Section {
                TextField("Name", text: Binding(get: { draft.name }, set: { name in var l = draft; l.name = name; editLayout(l, step: "name") }))
                Picker("Button names", selection: Binding(get: { draft.buttonStyle ?? .xbox }, set: { s in var l = draft; l.buttonStyle = s; editLayout(l) })) {
                    ForEach(ControllerLayout.ButtonStyle.allCases, id: \.self) { Text($0.title).tag($0) }
                }
                if !draft.unplacedTargets.isEmpty {
                    Menu {
                        ForEach(draft.unplacedTargets, id: \.self) { o in
                            Button(o.title(fam)) { editLayout(draft.adding(o)); selection = Part(layoutTarget: o) }
                        }
                    } label: { Label("Add a Control", systemImage: "plus.circle") }
                        .help("Puts a control that isn't on the picture yet in its middle, to drag where it is")
                }
                Button { undoLayoutEdit() } label: { Label("Undo", systemImage: "arrow.uturn.backward") }
                    .disabled(layoutUndo.isEmpty)
            } header: {
                Text("Layout")
            } footer: {
                Text("Save replaces the layout's file for every profile and controller using it. The version before is kept: Settings › Controllers › Layouts › Restore Previous Version. Export… there saves a copy to share.")
                    .font(.caption).foregroundStyle(.secondary)
            }
        }
    }
}
