import UniformTypeIdentifiers
import SwiftUI
import NokcanduCore

/// The sidebar's Profiles tab: controller profiles and keyboard layouts, organised like games. Selecting one
/// shows it on the right. Works with no games at all, for using Nokcandu just for its remapping.
struct ProfilesSidebar: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var pad = DesktopPad.shared
    @ObservedObject var devices = ControllerDevices.shared
    @ObservedObject var overlay = ControllerOverlay.shared
    @ObservedObject var routines = Routines.shared
    @ObservedObject var seats = MacControllerSeats.shared
    @State private var pads: [PadProfiles.Profile] = []
    @State private var layouts: [KeyRemap.Layout] = []
    @State private var padDefault: String?
    @State private var keysDefault: String?
    @State private var usage: [String: [String]] = [:]       // profile id → game names
    @State private var renaming: String?                      // "pad:<id>" or "keys:<id>"
    @State private var renameText = ""
    /// Folders for sorting controller profiles (only how the sidebar shows them).
    @State private var folders = PadProfileFolders.load()

    var body: some View {
        List(selection: $model.profileSelection) {
            Toggle(isOn: $pad.enabled) {
                VStack(alignment: .leading, spacing: 1) {
                    Text("Controller profiles").font(.headline)
                    Text(pad.enabled ? "On — games and apps use their profiles" : "Off — controllers work as they are everywhere").font(.caption).foregroundStyle(.secondary)
                }
            }
            .toggleStyle(.switch)
            .selectionDisabled()
            .padding(.vertical, 2)
            Section("Settings") {
                row(title: "Controllers", subtitle: controllersSubtitle, symbol: "gamecontroller.fill")
                    .tag("controllers")
                row(title: "Controller on the Mac", subtitle: pad.everywhereID != nil || pad.on ? pad.status : "Off — profiles apply only in games", symbol: "desktopcomputer")
                    .tag("mac")
                row(title: "Controller Settings", subtitle: "Gyro, notes, capture, headphones", symbol: "slider.horizontal.3")
                    .tag("settings")
                row(title: "3D Overlay", subtitle: overlaySubtitle, symbol: "cube.transparent")
                    .tag("overlay")
            }
            Section {
                if pads.isEmpty {
                    Text("None yet").foregroundStyle(.secondary).selectionDisabled()
                }
                folderContents(nil)
            } header: {
                // Dropping a profile or folder on the heading takes it out of its folder.
                Text("Controller Profiles")
                    .frame(maxWidth: .infinity, alignment: .leading).contentShape(Rectangle())
                    .dropDestination(for: String.self) { items, _ in drop(items, into: nil) }
            }
            Section("Keyboard Layouts") {
                if layouts.isEmpty {
                    Text("None yet").foregroundStyle(.secondary).selectionDisabled()
                }
                ForEach(layouts) { l in
                    row(title: l.name, subtitle: l.id == keysDefault ? "Default for all games" : "\(l.mappings.count) key\(l.mappings.count == 1 ? "" : "s")", symbol: "keyboard")
                        .tag("keys:" + l.id)
                }
            }
            Section {
                if routines.list.isEmpty {
                    Text("None yet").foregroundStyle(.secondary).selectionDisabled()
                }
                ForEach(routines.list) { r in
                    row(title: r.name, subtitle: routineSubtitle(r), symbol: routines.running == r.id ? "play.circle.fill" : routines.recording == r.id ? "record.circle" : "repeat.circle")
                        .tag("routine:" + r.id)
                }
            } header: {
                Text("Routines")
            }
        }
        // Right-click any profile or layout.
        .contextMenu(forSelectionType: String.self) { ids in
            if let id = ids.first {
                if id.hasPrefix("pad:"), let p = pads.first(where: { $0.id == String(id.dropFirst(4)) }) { padMenu(p) }
                else if id.hasPrefix("routine:"), let r = routines.routine(String(id.dropFirst(8))) {
                    Button(routines.running == r.id ? "Stop" : "Run") { routines.toggle(r.id) }.disabled(r.steps.isEmpty)
                    Button("Duplicate") { var c = r; c.name = r.name; if let n = routines.add(c) { model.profileSelection = "routine:" + n } }
                    Button("Export…") { RoutineActions.export(r.id, model: model) }
                    Divider()
                    Button("Delete", role: .destructive) { routines.delete(r.id); if model.profileSelection == id { model.profileSelection = "mac" } }
                }
                else if id.hasPrefix("keys:"), let l = layouts.first(where: { $0.id == String(id.dropFirst(5)) }) { layoutMenu(l) }
            }
        }
        .alert("Rename", isPresented: Binding(get: { renaming != nil }, set: { if !$0 { renaming = nil } })) {
            TextField("Name", text: $renameText)
            Button("Rename") { finishRename() }.disabled(renameText.trimmingCharacters(in: .whitespaces).isEmpty)
            Button("Cancel", role: .cancel) { renaming = nil }
        } message: { Text(renaming?.hasPrefix("newfolder:") == true || renaming?.hasPrefix("folder:") == true
                          ? "Folders only sort profiles here; games and sharing aren't affected." : "Games using it keep using it.") }
        .modifier(SidebarFooter {
            // Plain buttons, as at the bottom of Games and Streams (same look), each opening its menu.
            VStack(alignment: .leading, spacing: 8) {
                FooterMenuButton(title: "New Controller Profile", systemImage: "plus.circle") {
                    var items: [FooterMenuItem] = [.item("Blank Profile") { newPad(PadProfiles.Profile(name: "New Profile")) }, .divider]
                    items += (PadProfiles.starters() + [PadProfiles.desktopStarter(), PadProfiles.steamStarter()]).map { s in .item(s.name) { newPad(s) } }
                    items += [.divider,
                              .item("Import from File…") { ProfileActions.importFile(model: model) },
                              .item("Paste Shared Profile") { ProfileActions.importText(NSPasteboard.general.string(forType: .string) ?? "", model: model) },
                              .item("Import Steam Input Layout…") { ProfileActions.importSteamInput(model: model) },
                              .divider,
                              .item("Export All Controller Profiles…", enabled: !pads.isEmpty) { ProfileActions.exportAll(model: model) },
                              .divider,
                              .item("New Folder…") { renameText = "New Folder"; renaming = "newfolder:" }]
                    return items
                }
                FooterMenuButton(title: "New Keyboard Layout", systemImage: "plus.circle") {
                    var items: [FooterMenuItem] = [.item("Blank Layout") { newLayout() }]
                    if !layouts.isEmpty { items.append(.divider); items += layouts.map { l in .item("Copy of \(l.name)") { newLayout(from: l) } } }
                    return items
                }
                FooterMenuButton(title: "New Routine", systemImage: "plus.circle") {
                    [.item("Blank Routine") { newRoutine(.blank()) },
                     .item("Record a Routine") {
                         var r = Routine.blank(); r.name = "Recorded Routine"; r.steps = []
                         if let id = newRoutine(r) { routines.record(into: id, append: false) }
                     },
                     .divider,
                     .item("Auto Clicker") { newRoutine(.autoClicker()) },
                     .item("Hold a Key") { newRoutine(.holdKey()) },
                     .item("Press a Controller Button") { newRoutine(.buttonMasher()) },
                     .divider,
                     .item("Import from File…") { RoutineActions.importFile(model: model) },
                     .item("Export All Routines…", enabled: !routines.list.isEmpty) { RoutineActions.exportAll(model: model) }]
                }
            }
            .buttonStyle(.borderless)
            .labelStyle(AlignedIconLabelStyle())
            .padding(10)
            .frame(maxWidth: .infinity, alignment: .leading)
        })
        .onAppear(perform: load)
        .onReceive(NotificationCenter.default.publisher(for: .padProfilesChanged)) { _ in load() }
        .onChange(of: model.libraryRevision) { _, _ in load() }
    }

    @discardableResult func newRoutine(_ r: Routine) -> String? {
        guard let id = routines.add(r) else { return nil }
        model.profileSelection = "routine:" + id
        return id
    }
    func routineSubtitle(_ r: Routine) -> String {
        if routines.running == r.id { return routines.countdown.map { "Starting in \($0)…" } ?? (routines.paused ? "Paused · waiting for \(r.appName ?? "its app")" : "Running · pass \(routines.pass)") }
        if routines.recording == r.id { return "Recording…" }
        let steps = "\(r.steps.count) step\(r.steps.count == 1 ? "" : "s")"
        switch r.repeatMode { case .once: return steps; case .count: return "\(steps) · \(r.count)×"; case .untilStopped: return "\(steps) · until stopped" }
    }
    var overlaySubtitle: String {
        let o = overlay.settings
        switch o.mode {
        case .off: return "Off"
        case .onScreen: return overlay.hiddenByButton ? "Hidden with its button" : "Over games and streams"
        case .window: return overlay.hiddenByButton ? "Hidden with its button" : "In its own window"
        }
    }
    var controllersSubtitle: String {
        let n = devices.connected.count
        return n == 0 ? "None connected" : n == 1 ? "1 connected" : "\(n) connected"
    }
    func row(title: String, subtitle: String, symbol: String, active: Bool = false, activeText: String? = nil, icon: AnyView? = nil) -> some View {
        HStack(spacing: 10) {
            Group {
                if let icon { icon } else { Image(systemName: symbol).font(.title2).foregroundStyle(Color.accentColor) }
            }
            .frame(width: 32, height: 32)
                .overlay(alignment: .bottomTrailing) {
                    if active { Circle().fill(.green).frame(width: 10, height: 10).overlay(Circle().stroke(Color(nsColor: .windowBackgroundColor), lineWidth: 2)).offset(x: 2, y: 2) }
                }
            VStack(alignment: .leading, spacing: 2) {
                Text(title).font(.headline).lineLimit(1)
                Text(active ? (activeText ?? "Active · \(pad.activeWhere)") : subtitle).font(.caption).foregroundStyle(active ? AnyShapeStyle(.green) : AnyShapeStyle(.secondary)).lineLimit(1)
            }
        }
        .padding(.vertical, 2)
        .accessibilityElement(children: .combine)
        .accessibilityValue(active ? "Active" : "")
    }

    /// "Active · Player 1 · On the Mac" for every profile a connected controller is using now: the one the controller
    /// in use runs, and each one a controller runs on its own at the same time (GitHub issue 19). nil: not in use.
    func padActive(_ p: PadProfiles.Profile) -> String? {
        guard pad.enabled else { return nil }
        let main = pad.activeID == p.id
        let own = seats.running.filter { $0.value == p.id }.map(\.key)
        guard main || !own.isEmpty else { return nil }
        var keys = own
        if main, let k = seats.mainKey { keys.append(k) }
        let players = Set(keys.map { devices.slot($0) }).sorted()
        var parts = ["Active"]
        if players.count == 1 { parts.append("Player \(players[0])") }
        else if players.count > 1 { parts.append("Players " + players.map(String.init).joined(separator: ", ")) }
        parts.append(main ? pad.activeWhere : "On the Mac")
        return parts.joined(separator: " · ")
    }

    func padSubtitle(_ p: PadProfiles.Profile) -> String {
        var parts: [String] = []
        if p.id == padDefault { parts.append("Default") }
        if pad.profileID == p.id, pad.on { parts.append("Mac") }
        // Controllers with it as their own profile.
        let owners = devices.roster.controllers.filter { $0.fallbackProfileID == p.id }
        if owners.count == 1 { parts.append(owners[0].name) } else if owners.count > 1 { parts.append("\(owners.count) controllers") }
        let n = usage[p.id]?.count ?? 0
        if n > 0 { parts.append(n == 1 ? usage[p.id]![0] : "\(n) games") }
        // Mac apps set to use it.
        let apps = pad.rules.filter { $0.value == p.id }.keys.sorted()
        if apps.count == 1, let url = NSWorkspace.shared.urlForApplication(withBundleIdentifier: apps[0]) {
            parts.append(FileManager.default.displayName(atPath: url.path).replacingOccurrences(of: ".app", with: ""))
        } else if apps.count > 1 { parts.append("\(apps.count) apps") }
        return parts.isEmpty ? "Not in use" : parts.joined(separator: " · ")
    }

    @ViewBuilder func padMenu(_ p: PadProfiles.Profile) -> some View {
        Button(pad.everywhereID == p.id ? "Deactivate" : "Activate Everywhere") {
            pad.everywhereID = pad.everywhereID == p.id ? nil : p.id; if pad.everywhereID != nil { pad.enabled = true }
        }
        Menu("Use on the Mac") { UseOnMacItems(profile: p) }
        Button(p.id == padDefault ? "Stop Using as Default" : "Set as Default for All Games") { ProfileActions.setDefault(p.id == padDefault ? nil : p, model: model) }
        Divider()
        Button("Edit") { model.profileSelection = "pad:" + p.id }
        Button("Rename…") { renameText = p.name; renaming = "pad:" + p.id }
        Button("Duplicate") { ProfileActions.duplicate(p, model: model) }
        Menu("Move to Folder") {
            Button("None (top level)") { updateFolders { $0.place(p.id, in: nil) } }.disabled(folders.placement[p.id] == nil)
            if !folders.folders.isEmpty { Divider() }
            ForEach(folders.paths(), id: \.folder.id) { f in
                Button(f.path) { updateFolders { $0.place(p.id, in: f.folder.id) } }.disabled(folders.placement[p.id] == f.folder.id)
            }
            Divider()
            Button("New Folder…") { renameText = "New Folder"; renaming = "newfolder::" + p.id }
        }
        Divider()
        Button("Save as File…") { ProfileActions.export(p, model: model) }
        Button("Export All Controller Profiles…") { ProfileActions.exportAll(model: model) }
        Divider()
        Button("Delete", role: .destructive) { ProfileActions.delete(p, model: model); model.profileSelection = "mac" }
    }

    @ViewBuilder func layoutMenu(_ l: KeyRemap.Layout) -> some View {
        Button(l.id == keysDefault ? "Stop Using as Default" : "Set as Default for All Games") {
            try? KeyRemap.setDefault(l.id == keysDefault ? nil : l, environments: KeyRemap.environments(model.games), shared: KeyRemap.sharedFolders(model.games))
            load()
        }
        Divider()
        Button("Edit") { model.profileSelection = "keys:" + l.id }
        Button("Rename…") { renameText = l.name; renaming = "keys:" + l.id }
        Button("Duplicate") {
            let names = Set(layouts.map(\.name))
            var n = l.name + " copy", i = 2
            while names.contains(n) { n = "\(l.name) copy \(i)"; i += 1 }
            let c = KeyRemap.Layout(name: n, mappings: l.mappings)
            _ = try? KeyRemap.store(c, environments: [])
            load(); model.profileSelection = "keys:" + c.id
        }
        Divider()
        Button("Delete", role: .destructive) {
            try? KeyRemap.delete(l, environments: KeyRemap.environments(model.games), shared: KeyRemap.sharedFolders(model.games))
            load(); model.profileSelection = "mac"
        }
    }

    func finishRename() {
        PadProfileEdits.shared.flushAll()
        let n = renameText.trimmingCharacters(in: .whitespaces)
        guard let id = renaming, !n.isEmpty else { return }
        // "newfolder:<parent>" or "newfolder:<parent>:<profile to put in it>"; "folder:<id>" renames one.
        if id.hasPrefix("newfolder:") {
            let rest = id.dropFirst(10).split(separator: ":", maxSplits: 1, omittingEmptySubsequences: false).map(String.init)
            let parent = rest.first.flatMap { $0.isEmpty ? nil : $0 }, profile = rest.count > 1 && !rest[1].isEmpty ? rest[1] : nil
            updateFolders { f in
                let new = f.add(n, in: parent)
                if let profile { f.place(profile, in: new.id) }
            }
            renaming = nil; return
        }
        if id.hasPrefix("folder:") { updateFolders { $0.rename(String(id.dropFirst(7)), to: n) }; renaming = nil; return }
        if id.hasPrefix("pad:"), var p = PadProfiles.profiles().first(where: { $0.id == String(id.dropFirst(4)) }) {
            p.name = n
            do { try PadProfiles.store(p, environments: KeyRemap.environments(model.games), shared: KeyRemap.sharedFolders(model.games)) }
            catch { model.fail(error); return }
        } else if id.hasPrefix("keys:"), var l = layouts.first(where: { $0.id == String(id.dropFirst(5)) }) {
            l.name = n
            _ = try? KeyRemap.store(l, environments: [])
        }
        renaming = nil
        NotificationCenter.default.post(name: .padProfilesChanged, object: nil)
        load()
        // Show the page again with the new name.
        let sel = model.profileSelection
        model.profileSelection = nil
        DispatchQueue.main.async { model.profileSelection = sel }
    }

    // MARK: Folders

    /// A folder's contents: its folders (collapsible, by name), then its profiles.
    func folderContents(_ parent: String?) -> AnyView {
        AnyView(Group {
            ForEach(folders.children(of: parent)) { f in
                DisclosureGroup(isExpanded: Binding(get: { !(folders.folder(f.id)?.collapsed ?? false) },
                                                    set: { open in updateFolders { $0.setCollapsed(f.id, !open) } })) {
                    folderContents(f.id)
                } label: {
                    let count = folders.profiles(in: f.id, of: pads).count
                    Label {
                        HStack(spacing: 6) {
                            Text(f.name).font(.headline).lineLimit(1)
                            if count > 0 { Text(String(count)).font(.caption).foregroundStyle(.secondary) }
                        }
                    } icon: { Image(systemName: "folder").foregroundStyle(Color.accentColor) }
                        .contentShape(Rectangle())
                        .contextMenu { folderMenu(f) }
                        .draggable("folder:" + f.id)
                        .dropDestination(for: String.self) { items, _ in drop(items, into: f.id) }
                        .help("Drag profiles or folders here, or onto the Controller Profiles heading to take them out.")
                }
            }
            ForEach(folders.profiles(in: parent, of: pads)) { p in
                let active = padActive(p)
                row(title: p.name, subtitle: padSubtitle(p), symbol: "gamecontroller", active: active != nil, activeText: active,
                    icon: ControllerIcon.chosen(p).map { AnyView(ControllerIcon(family: $0)) })
                    .tag("pad:" + p.id)
                    .draggable("pad:" + p.id)
            }
        })
    }

    @ViewBuilder func folderMenu(_ f: PadProfileFolders.Folder) -> some View {
        Button("New Folder Inside…") { renameText = "New Folder"; renaming = "newfolder:" + f.id }
        Button("Rename…") { renameText = f.name; renaming = "folder:" + f.id }
        Menu("Move Folder To") {
            Button("Top Level") { updateFolders { $0.move(f.id, into: nil) } }.disabled(f.parent == nil)
            ForEach(folders.paths().filter { !folders.isInside($0.folder.id, f.id) }, id: \.folder.id) { t in
                Button(t.path) { updateFolders { $0.move(f.id, into: t.folder.id) } }.disabled(f.parent == t.folder.id)
            }
        }
        Divider()
        Button("Remove Folder") { updateFolders { $0.remove(f.id) } }
            .help("Its profiles and folders move up a level; no profile is deleted.")
    }

    /// Profiles or folders dropped on a folder (nil: the top level). A folder can't go inside itself.
    func drop(_ items: [String], into folder: String?) -> Bool {
        let ids = items.filter { $0.hasPrefix("pad:") }.map { String($0.dropFirst(4)) }.filter { id in pads.contains { $0.id == id } }
        let dirs = items.filter { $0.hasPrefix("folder:") }.map { String($0.dropFirst(7)) }.filter { $0 != folder }
        guard !ids.isEmpty || !dirs.isEmpty else { return false }
        var moved = false
        updateFolders { f in
            for id in ids { f.place(id, in: folder); moved = true }
            for d in dirs where f.move(d, into: folder) { moved = true }
        }
        return moved
    }

    func updateFolders(_ change: (inout PadProfileFolders) -> Void) {
        var f = folders
        change(&f)
        guard f != folders else { return }
        folders = f
        do { try f.save() } catch { model.fail(error) }
        NotificationCenter.default.post(name: .padProfileFoldersChanged, object: nil)
    }

    func load() {
        pads = PadProfiles.profiles()
        var f = PadProfileFolders.load(); f.prune(keeping: Set(pads.map(\.id)))
        if f != folders { folders = f }
        layouts = KeyRemap.layouts()
        padDefault = PadProfiles.defaultID()
        keysDefault = KeyRemap.defaultLayoutID()
        var u: [String: [String]] = [:]
        for g in model.games where !LibraryOrganizer.isLauncher(g) {
            if let p = DesktopPad.profile(for: g, all: pads) { u[p.id, default: []].append(g.name) }
        }
        usage = u
    }

    func newPad(_ starter: PadProfiles.Profile, keepName: Bool = false) {
        PadProfileEdits.shared.flushAll()
        var p = starter
        if !keepName { p.id = UUID().uuidString }
        var n = p.name, i = 2
        while pads.contains(where: { $0.name == n }) { n = "\(starter.name) \(i)"; i += 1 }
        p.name = n
        do { try PadProfiles.store(p, environments: []) }
        catch { model.fail(error); return }
        NotificationCenter.default.post(name: .padProfilesChanged, object: nil)
        model.profileSelection = "pad:" + p.id
    }

    func newLayout(from source: KeyRemap.Layout? = nil) {
        let base = source.map { "\($0.name) copy" } ?? "New Layout"
        var n = base, i = 2
        while layouts.contains(where: { $0.name == n }) { n = "\(base) \(i)"; i += 1 }
        let l = KeyRemap.Layout(name: n, mappings: source?.mappings ?? [])
        _ = try? KeyRemap.store(l, environments: [])
        load()
        model.profileSelection = "keys:" + l.id
    }
}

enum ProfileActions {
    /// A copy with a free name ("CS2 copy", "CS2 copy 2"…), selected so it can be changed straight away.
    @MainActor static func duplicate(_ p: PadProfiles.Profile, model: AppModel) {
        PadProfileEdits.shared.flushAll()
        let p = PadProfiles.profiles().first { $0.id == p.id } ?? p
        let names = Set(PadProfiles.profiles().map(\.name))
        var c = p; c.id = UUID().uuidString
        var n = p.name + " copy", i = 2
        while names.contains(n) { n = "\(p.name) copy \(i)"; i += 1 }
        c.name = n
        do { try PadProfiles.store(c, environments: []) }
        catch { model.fail(error); return }
        NotificationCenter.default.post(name: .padProfilesChanged, object: nil)
        model.profileSelection = "pad:" + c.id
        model.say("Made \(n). Change it, then choose it on the other game's Controls tab.")
    }
    @MainActor static func copy(_ p: PadProfiles.Profile, model: AppModel) {
        PadProfileEdits.shared.flushAll()
        let p = PadProfiles.profiles().first { $0.id == p.id } ?? p
        let text: String
        do { text = try PadProfiles.exportText(p, all: PadProfiles.profiles()) } catch { model.fail(error); return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(text, forType: .string)
        model.say("Copied \(p.name). Paste it into a message; the other person chooses New Controller Profile → Paste Shared Profile.")
    }
    /// A link that carries the whole profile: whoever opens it on a Mac with Nokcandu is asked to add it.
    @MainActor static func copyLink(_ p: PadProfiles.Profile, model: AppModel) {
        PadProfileEdits.shared.flushAll()
        let p = PadProfiles.profiles().first { $0.id == p.id } ?? p
        let text: String
        do { text = try PadProfiles.exportText(p, all: PadProfiles.profiles()) } catch { model.fail(error); return }
        guard let url = PadProfileLink.make(text) else { model.say("Couldn't make a link for \(p.name)."); return }
        NSPasteboard.general.clearContents()
        NSPasteboard.general.setString(url.absoluteString, forType: .string)
        model.say("Copied a link to \(p.name). Opening it on a Mac with Nokcandu offers to add the profile; nothing is uploaded.")
    }
    /// A profile link was opened: ask, then add it as a copy.
    @MainActor static func openLink(_ url: URL, model: AppModel) {
        guard let text = PadProfileLink.text(url), let list = try? PadProfiles.parseShared(text), let first = list.first else {
            model.say("That profile link is damaged or isn't a Nokcandu controller profile."); return
        }
        let alert = NSAlert()
        alert.messageText = "Add the controller profile “\(first.name)”?"
        let notes = PadProfileImportReview.notes(list)
        alert.informativeText = (list.count > 1 ? "It comes with \(list.count - 1) profile\(list.count == 2 ? "" : "s") it builds on. They're added as new profiles; nothing here is changed." : "It's added as a new profile; nothing here is changed.")
            + (notes.isEmpty ? "" : "\n\nAdd it only if you trust where the link came from. It:\n• " + notes.joined(separator: "\n• "))
        if !notes.isEmpty { alert.alertStyle = .warning }
        alert.addButton(withTitle: "Add Profile"); alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        importText(text, model: model, reviewed: true)
    }
    @MainActor static func export(_ p: PadProfiles.Profile, model: AppModel) {
        PadProfileEdits.shared.flushAll()
        let p = PadProfiles.profiles().first { $0.id == p.id } ?? p
        let panel = NSSavePanel()
        panel.nameFieldStringValue = p.name + ".nokpad.json"
        panel.allowedContentTypes = [.json]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do { try Data(try PadProfiles.exportText(p, all: PadProfiles.profiles()).utf8).write(to: url, options: .atomic); model.say("Saved \(p.name) as \(url.lastPathComponent).") }
        catch { model.fail(error) }
    }
    /// Every controller profile, one file each, in a zip: a backup, or to move or share them all at once.
    @MainActor static func exportAll(model: AppModel) {
        PadProfileEdits.shared.flushAll()
        let all = PadProfiles.profiles()
        guard !all.isEmpty else { model.say("There are no controller profiles to export yet."); return }
        let panel = NSSavePanel()
        panel.nameFieldStringValue = PadProfiles.archiveName
        panel.allowedContentTypes = [.zip]
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try PadProfiles.exportArchive(all, all: all, folders: PadProfileFolders.load(), to: url)
            model.say("Saved \(all.count) controller profile\(all.count == 1 ? "" : "s") in \(url.lastPathComponent), each checked, with your folders. To bring them back, or into Nokcandu on another Mac, drop the zip (or any one file from it) on Nokcandu.")
        } catch { model.fail(error) }
    }
    @MainActor static func importFile(model: AppModel) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json, .plainText, .zip]
        panel.allowsMultipleSelection = true
        panel.message = "Choose controller profile files, or a zip of them."
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        importFiles(panel.urls, model: model)
    }
    /// Profile files, zips of them or folders of them (chosen, or dropped on the window).
    @MainActor static func importFiles(_ urls: [URL], model: AppModel) {
        PadProfileEdits.shared.flushAll()
        do { finishImport(try PadProfiles.importFiles(urls, existing: PadProfiles.profiles()), model: model) }
        catch { model.fail(error) }
    }
    @MainActor static func importText(_ text: String, model: AppModel, reviewed: Bool = false) {
        PadProfileEdits.shared.flushAll()
        do {
            let read = try PadProfiles.parseSharedNoting(text)
            let merged = PadProfiles.merge([read.profiles], existing: PadProfiles.profiles(), skipIdentical: true)
            var result = PadProfiles.Imported(added: merged.added, alreadyHere: merged.alreadyHere)
            result.skippedSettings = read.skipped
            finishImport(result, model: model, reviewed: reviewed)
        } catch { model.fail(error) }
    }
    /// Before adding profiles from a file or link: what they'd type or press that's worth a second look.
    @MainActor static func confirmReview(_ profiles: [PadProfiles.Profile]) -> Bool {
        let notes = PadProfileImportReview.notes(profiles)
        guard !notes.isEmpty else { return true }
        let alert = NSAlert()
        alert.alertStyle = .warning
        alert.messageText = profiles.count == 1 ? "Add “\(profiles[0].name)”?" : "Add \(profiles.count) controller profiles?"
        alert.informativeText = "Add only profiles you trust. They:\n• " + notes.joined(separator: "\n• ")
        alert.addButton(withTitle: "Add"); alert.addButton(withTitle: "Cancel")
        return alert.runModal() == .alertFirstButtonReturn
    }
    /// A Steam Input layout (.vdf) as a new profile: Steam keeps each game's in Steam Controller Configs, and
    /// community layouts too. What couldn't come across is listed afterwards.
    @MainActor static func importSteamInput(model: AppModel) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [UTType(filenameExtension: "vdf") ?? .data]
        panel.allowsMultipleSelection = false
        panel.message = "Choose a Steam Input layout (.vdf). Steam keeps each game's in Steam Controller Configs, in a folder named for the game's number."
        let configs = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Steam/steamapps/common/Steam Controller Configs")
        if FileManager.default.fileExists(atPath: configs.path) { panel.directoryURL = configs }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            let text = try String(contentsOf: url, encoding: .utf8)
            // A game's layout sits in a folder named for its Steam app number.
            let folder = url.deletingLastPathComponent().lastPathComponent
            let fallback = Int(folder) != nil ? "Steam layout (app \(folder))" : url.deletingPathExtension().lastPathComponent
            let r = try SteamInputImport.profile(fromVDF: text, fallbackName: fallback)
            let merged = PadProfiles.merge([[r.profile]], existing: PadProfiles.profiles(), skipIdentical: false)
            finishImport(PadProfiles.Imported(added: merged.added, alreadyHere: merged.alreadyHere), model: model)
            if !r.notes.isEmpty {
                let alert = NSAlert()
                alert.messageText = "Imported “\(r.profile.name)”"
                alert.informativeText = "Some of the layout works differently here or couldn't come across:\n\n• " + r.notes.joined(separator: "\n• ")
                alert.runModal()
            }
        } catch { model.fail(error) }
    }
    @MainActor private static func finishImport(_ result: PadProfiles.Imported, model: AppModel, reviewed: Bool = false) {
        if !reviewed, !result.added.isEmpty, !confirmReview(result.added) { return }
        do {
            for p in result.added { try PadProfiles.store(p, environments: []) }
        } catch { model.fail(error); return }
        // A zip of all profiles brings back how they were sorted into folders.
        if let from = result.folders, !result.ids.isEmpty {
            var folders = PadProfileFolders.load()
            let before = folders
            folders.restore(from, ids: result.ids)
            if folders != before { do { try folders.save(); NotificationCenter.default.post(name: .padProfileFoldersChanged, object: nil) } catch { model.fail(error) } }
        }
        if !result.added.isEmpty || result.folders != nil { NotificationCenter.default.post(name: .padProfilesChanged, object: nil) }
        if let last = result.added.last { model.profileSelection = "pad:" + last.id }
        var parts: [String] = []
        if result.added.count == 1 { parts.append("Added \(result.added[0].name).") }
        else if result.added.count > 1 { parts.append("Added \(result.added.count) controller profiles.") }
        if !result.alreadyHere.isEmpty {
            parts.append(result.alreadyHere.count == 1 ? "\(result.alreadyHere[0]) is already here, unchanged." : "\(result.alreadyHere.count) are already here, unchanged.")
        }
        if !result.unreadable.isEmpty { parts.append("Not controller profiles: \(result.unreadable.joined(separator: ", ")).") }
        if !result.skippedSettings.isEmpty {
            parts.append("\(result.skippedSettings.count) setting\(result.skippedSettings.count == 1 ? " is" : "s are") from a newer Nokcandu and set to Nothing here; update Nokcandu and import again to keep \(result.skippedSettings.count == 1 ? "it" : "them").")
        }
        if result.added.isEmpty && result.alreadyHere.isEmpty { model.fail(NokError("That isn't a Nokcandu controller profile.")) }
        else { model.say(parts.joined(separator: " ")) }
    }
    @MainActor static func setDefault(_ p: PadProfiles.Profile?, model: AppModel) {
        PadProfileEdits.shared.flushAll()
        do {
            try PadProfiles.setDefault(p, environments: KeyRemap.environments(model.games), shared: KeyRemap.sharedFolders(model.games))
            NotificationCenter.default.post(name: .padProfilesChanged, object: nil)
            model.say(p.map { "\($0.name) is the default controller profile: games you haven't given another one use it." } ?? "No default controller profile.")
        } catch { model.fail(error) }
    }
    @MainActor static func delete(_ p: PadProfiles.Profile, model: AppModel) {
        PadProfileEdits.shared.flushAll()
        let p = PadProfiles.profiles().first { $0.id == p.id } ?? p
        do {
            try PadProfiles.delete(p, environments: KeyRemap.environments(model.games), shared: KeyRemap.sharedFolders(model.games))
            if DesktopPad.shared.profileID == p.id { DesktopPad.shared.profileID = nil }
            NotificationCenter.default.post(name: .padProfilesChanged, object: nil)
            model.say("Deleted \(p.name). Games that chose it keep a copy as their own.")
        } catch { model.fail(error) }
    }
}

/// The right side of the Profiles tab.
struct ProfilesTabDetail: View {
    @EnvironmentObject var model: AppModel

    var body: some View {
        let sel = model.profileSelection ?? "mac"
        Group {
            if sel.hasPrefix("pad:"), let p = PadProfiles.profiles().first(where: { $0.id == String(sel.dropFirst(4)) }) {
                PadProfilePage(profile: p).id(p.id + p.name)          // a rename from the sidebar reloads the editor
            } else if sel.hasPrefix("keys:"), let l = KeyRemap.layouts().first(where: { $0.id == String(sel.dropFirst(5)) }) {
                KeyLayoutPage(layout: l).id(l.id + l.name)
            } else if sel == "controllers" {
                ControllersPanel()
            } else if sel.hasPrefix("routine:") {
                RoutinePage(id: String(sel.dropFirst(8))).id(sel)
            } else if sel == "overlay" {
                Form { ControllerOverlaySettingsView() }.formStyle(.grouped)
            } else if sel == "settings" {
                // Everything about controllers that isn't one profile: in games, on the Mac and in streams.
                Form {
                    ControllerOwnershipSettings()
                    PadDSUSettings()
                    PadGyroAndNotesSettings()
                    DSXBridgeSettings()
                    PadCaptureSettings()
                    PadHeadTrackingSettings()
                    PadDiagnosticsSettings()
                }.formStyle(.grouped)
            } else {
                Form { DesktopPadSettings() }.formStyle(.grouped)
            }
        }
    }
}

struct PadProfilePage: View {
    @EnvironmentObject var model: AppModel
    @ObservedObject var pad = DesktopPad.shared
    let profile: PadProfiles.Profile

    var users: [String] {
        let all = PadProfiles.profiles()
        return model.games.filter { !LibraryOrganizer.isLauncher($0) && DesktopPad.profile(for: $0, all: all)?.id == profile.id }.map(\.name).sorted()
    }

    var isDefault: Bool { PadProfiles.defaultID() == profile.id }
    func toggleDefault() { ProfileActions.setDefault(isDefault ? nil : profile, model: model) }
    func remove() { ProfileActions.delete(profile, model: model); model.profileSelection = "mac" }

    var everywhereButton: some View {
        Button(pad.everywhereID == profile.id ? "Stop Using Everywhere" : "Use Everywhere") {
            pad.everywhereID = pad.everywhereID == profile.id ? nil : profile.id
            if pad.everywhereID != nil { pad.enabled = true }
        }
        .fixedSize()
        .help("Use this profile in every app and game, until you stop it — for streaming, or trying it anywhere.")
    }
    var macButton: some View {
        Menu(UseOnMacItems.inUse(profile.id) ? "Used on the Mac" : "Use on the Mac") { UseOnMacItems(profile: profile) }
            .fixedSize().help("Use this profile on the Mac: for every controller, or only on one of them")
    }
    @ViewBuilder var shareItems: some View {
        Button("Copy to Clipboard") { ProfileActions.copy(profile, model: model) }
        Button("Save as File…") { ProfileActions.export(profile, model: model) }
        Button("Copy Link") { ProfileActions.copyLink(profile, model: model) }
    }
    var moreMenu: some View {
        Menu {
            Button("Duplicate") { ProfileActions.duplicate(profile, model: model) }
            Menu("Share") { shareItems }
            Button(isDefault ? "Stop Using as Default" : "Set as Default") { toggleDefault() }
            Divider()
            Button("Delete Profile", role: .destructive) { remove() }
        } label: { Image(systemName: "ellipsis.circle") }
        .menuIndicator(.hidden).fixedSize()
        .help("Duplicate, share, set as the default or delete this profile")
        .accessibilityLabel("More profile actions")
    }

    /// Where the profile is used, short enough for one line under its name; the full sentence is its tooltip.
    var usageLine: String {
        users.isEmpty ? "Not used by any game yet" : "Used by " + ListFormatter.localizedString(byJoining: users)
    }
    var usageHelp: String {
        users.isEmpty ? "Not used by any game yet. Choose it on a game's Controls tab, set it as the default, or use it on the Mac."
                      : "Used by " + ListFormatter.localizedString(byJoining: users) + "."
    }
    /// Use Everywhere and Use on the Mac in one menu, for a narrow window.
    var useMenu: some View {
        Menu {
            Button(pad.everywhereID == profile.id ? "Stop Using Everywhere" : "Use Everywhere") {
                pad.everywhereID = pad.everywhereID == profile.id ? nil : profile.id
                if pad.everywhereID != nil { pad.enabled = true }
            }
            Menu("Use on the Mac") { UseOnMacItems(profile: profile) }
        } label: { Text("Use") }
        .fixedSize()
        .help("Use this profile everywhere (every app and game, until you stop it) or on the Mac.")
    }

    var body: some View {
        // The page's usage line and actions share the editor's header (title, actions, then the editor's controls),
        // so a narrow window doesn't stack a separate actions row above it.
        ControllerProfileEditor(profile: profile, own: false, gameName: "", all: PadProfiles.profiles(), embedded: true,
                                page: .init(subtitle: usageLine, subtitleHelp: usageHelp,
                                            full: AnyView(HStack(spacing: 10) {
                                                everywhereButton; macButton
                                                Button("Duplicate") { ProfileActions.duplicate(profile, model: model) }
                                                    .fixedSize().help("A copy to change for another game, leaving this one as it is.")
                                                Menu("Share") { shareItems }
                                                    .fixedSize()
                                                    .help("Send this profile to someone: they add it with New Controller Profile → Import.")
                                                Button(isDefault ? "Stop Using as Default" : "Set as Default") { toggleDefault() }.fixedSize()
                                                Button(role: .destructive) { remove() } label: { Image(systemName: "trash") }
                                                    .help("Delete this profile")
                                            }),
                                            medium: AnyView(HStack(spacing: 10) { everywhereButton; macButton; moreMenu }),
                                            compact: AnyView(HStack(spacing: 8) { useMenu; moreMenu }))) { p in
            do {
                try PadProfiles.store(p, environments: KeyRemap.environments(model.games), shared: KeyRemap.sharedFolders(model.games))
                NotificationCenter.default.post(name: .padProfilesChanged, object: nil)
            } catch { model.fail(error) }
        }
    }
}

/// A keyboard layout: keys that act as other keys while a game using it is in front.
struct KeyLayoutPage: View {
    @EnvironmentObject var model: AppModel
    @State var layout: KeyRemap.Layout

    var body: some View {
        Form {
            Section {
                TextField("Name", text: $layout.name)
                Toggle("Default for all games", isOn: Binding(get: { KeyRemap.defaultLayoutID() == layout.id }, set: { on in
                    try? KeyRemap.setDefault(on ? layout : nil, environments: KeyRemap.environments(model.games), shared: KeyRemap.sharedFolders(model.games))
                    model.objectWillChange.send()
                }))
            } header: {
                InspectorTitle(title: layout.name, subtitle: "Keyboard layout", symbol: "keyboard")
            } footer: {
                Text("Games following the default use it unless you choose something else on their Controls tab. Switching to another app puts your keyboard back.").font(.caption).foregroundStyle(.secondary)
            }
            Section("Keys") {
                ForEach(layout.mappings) { m in
                    HStack {
                        Picker("Key", selection: Binding(get: { m.from }, set: { new in
                            guard !layout.mappings.contains(where: { $0.from == new }), let i = layout.mappings.firstIndex(of: m) else { return }
                            layout.mappings[i].from = new
                        })) { ForEach(KeyRemap.keys) { Text($0.title).tag($0.code) } }
                            .labelsHidden().frame(width: 170)
                        Image(systemName: "arrow.right").foregroundStyle(.secondary)
                        Picker("Acts as", selection: Binding(get: { m.to ?? -1 }, set: { v in
                            guard let i = layout.mappings.firstIndex(of: m) else { return }
                            layout.mappings[i].to = v < 0 ? nil : v
                        })) {
                            Text("Nothing").tag(-1)
                            ForEach(KeyRemap.keys) { Text($0.title).tag($0.code) }
                        }.labelsHidden().frame(width: 170)
                        Spacer()
                        Button { layout.mappings.removeAll { $0.from == m.from } } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                    }
                }
                Button("Add Key") {
                    let used = Set(layout.mappings.map(\.from))
                    if let free = KeyRemap.keys.first(where: { !used.contains($0.code) }) { layout.mappings.append(KeyRemap.Mapping(from: free.code, to: free.code == 59 ? 62 : 59)) }
                }
            }
            Section {
                Button("Delete Layout", role: .destructive) {
                    try? KeyRemap.delete(layout, environments: KeyRemap.environments(model.games), shared: KeyRemap.sharedFolders(model.games))
                    model.profileSelection = "mac"
                    NotificationCenter.default.post(name: .padProfilesChanged, object: nil)
                }
            }
        }
        .formStyle(.grouped)
        .onChange(of: layout) { _, l in
            _ = try? KeyRemap.store(l, environments: KeyRemap.environments(model.games), shared: KeyRemap.sharedFolders(model.games))
            NotificationCenter.default.post(name: .padProfilesChanged, object: nil)
        }
    }
}

/// A profile's controller, small: the outline of the controller its labels are set to (the same outlines as the
/// overlay and the editor), with its sticks or trackpads as dots.
struct ControllerIcon: View {
    let family: Controllers.Family?
    /// Its width (the height follows); 30 in lists.
    var width: CGFloat = 30
    var color: Color = .accentColor
    /// Bigger pictures (the Controllers panel) also show the buttons, and light the ones held.
    var buttons = false
    var lit: Set<PadProfiles.Input> = []
    var body: some View {
        let body: AnyShape = {
            switch family {
            case .valve: return AnyShape(Steam2015Outline(points: OverlayLayout.steam2015Body))
            case .steam2026: return AnyShape(Steam2026IconShape())
            default: return AnyShape(LayoutOutlineShape(layout: ControllerPictureLayout.of(family)))
            }
        }()
        let w: CGFloat = width, h: CGFloat = width * 0.7
        ZStack {
            body.fill(color.opacity(0.22))
            body.stroke(color, lineWidth: max(1.2, width / 25))
            // What tells them apart at this size: the pads, the touchpad, where the sticks sit.
            ForEach(Array(marks.enumerated()), id: \.offset) { _, m in
                let on = m.input.map { lit.contains($0) } ?? false
                Group {
                    if m.square { RoundedRectangle(cornerRadius: max(1, width / 30)).fill(on ? Color.accentColor : color.opacity(buttons ? 0.7 : 1)) }
                    else { Circle().fill(on ? Color.accentColor : color.opacity(buttons ? 0.7 : 1)) }
                }
                .frame(width: m.rect.width * w * (on ? 1.15 : 1), height: m.rect.height * h * (on ? 1.15 : 1))
                .position(x: m.rect.midX * w, y: m.rect.midY * h)
            }
            if buttons {
                ForEach(Array(buttonMarks.enumerated()), id: \.offset) { _, b in
                    let on = lit.contains(b.0)
                    Circle().fill(on ? Color.accentColor : color.opacity(0.45))
                        .frame(width: w * (on ? 0.085 : 0.06), height: w * (on ? 0.085 : 0.06))
                        .shadow(color: on ? Color.accentColor.opacity(0.8) : .clear, radius: on ? 3 : 0)
                        .position(x: b.1.x * w, y: b.1.y * h)
                }
            }
        }
        .frame(width: w, height: h)
        .accessibilityHidden(true)
    }
}

extension ControllerIcon {
    /// The controller a profile's labels are set to; nil when none is chosen (the list then shows a generic
    /// controller). "xbox" is stored for Xbox, which the labels otherwise treat as no family.
    static func chosen(_ p: PadProfiles.Profile) -> Controllers.Family?? {
        guard let saved = p.controllerLabels, !saved.isEmpty else { return nil }
        if saved == "xbox" { return .some(nil) }
        guard let f = Controllers.Family(rawValue: saved) else { return nil }
        return .some(f)
    }

    struct Mark { var rect: CGRect; var square = false; var input: PadProfiles.Input? = nil }
    /// The face buttons, D-pad, shoulders and menu buttons where the overlay's layout has them (fractions, y down).
    var buttonMarks: [(PadProfiles.Input, CGPoint)] {
        guard family != .valve, family != .steam2026 else { return [] }
        let l = ControllerPictureLayout.of(family)
        let inputs: [PadProfiles.Input] = [.a, .b, .x, .y, .up, .down, .left, .right, .back, .start, .guide, .misc]
        return inputs.compactMap { i in l.place(i).map { (i, $0) } }
    }
    /// Fractions of the icon's box (y down).
    var marks: [Mark] {
        func dot(_ c: CGPoint, _ d: CGFloat) -> Mark { Mark(rect: CGRect(x: c.x - d / 2, y: c.y - d * 0.72, width: d, height: d * 1.43)) }
        func with(_ m: Mark, _ i: PadProfiles.Input) -> Mark { var m = m; m.input = i; return m }
        switch family {
        case .valve:
            return [with(dot(Steam2015Outline.place(-1.117, 0.242), 0.2), .touchpad), with(dot(Steam2015Outline.place(1.117, 0.242), 0.2), .rs)]
        case .steam2026:
            return [Mark(rect: CGRect(x: 0.23, y: 0.47, width: 0.15, height: 0.2), square: true, input: .touchpad), Mark(rect: CGRect(x: 0.62, y: 0.47, width: 0.15, height: 0.2), square: true, input: .rpclick),
                    with(dot(CGPoint(x: 0.35, y: 0.27), 0.1), .ls), with(dot(CGPoint(x: 0.65, y: 0.27), 0.1), .rs)]
        default:
            let l = ControllerPictureLayout.of(family)
            var m = l.sticks.enumerated().map { with(dot($0.element, 0.13), $0.offset == 0 ? .ls : .rs) }
            if let t = l.touchpad { m.append(Mark(rect: t.insetBy(dx: 0.03, dy: 0.04), square: true, input: .touchpad)) }
            return m
        }
    }
}

/// The Steam Controller (2026)'s outline from the editor's picture, fitted to the box.
struct Steam2026IconShape: Shape {
    func path(in r: CGRect) -> Path { Path(Steam2026PictureGeometry.shellPath(in: r)) }
}

/// An entry in a FooterMenuButton's menu.
enum FooterMenuItem {
    case item(String, enabled: Bool = true, () -> Void)
    case divider
}

/// A sidebar footer button that looks exactly like the plain buttons at the bottom of Games and Streams, and opens
/// a menu where it's clicked. (A SwiftUI Menu there draws its label in the primary colour whatever it's given.)
struct FooterMenuButton: View {
    let title: String
    let systemImage: String
    let items: () -> [FooterMenuItem]
    var body: some View {
        Button { FooterMenu.show(items()) } label: { Label(title, systemImage: systemImage) }
    }
}

@MainActor
private final class FooterMenu: NSObject {
    private var actions: [() -> Void] = []
    @objc private func choose(_ sender: NSMenuItem) {
        guard actions.indices.contains(sender.tag) else { return }
        let action = actions[sender.tag]
        DispatchQueue.main.async { action() }      // after the menu has closed
    }
    static func show(_ items: [FooterMenuItem]) {
        let target = FooterMenu()
        let menu = NSMenu()
        menu.autoenablesItems = false
        for entry in items {
            switch entry {
            case .divider: menu.addItem(.separator())
            case .item(let title, let enabled, let action):
                let item = NSMenuItem(title: title, action: #selector(choose(_:)), keyEquivalent: "")
                item.target = target; item.tag = target.actions.count; item.isEnabled = enabled
                target.actions.append(action)
                menu.addItem(item)
            }
        }
        // Opens at the pointer (on the button just clicked); popUp waits until the menu closes, keeping `target` alive.
        menu.popUp(positioning: nil, at: NSEvent.mouseLocation, in: nil)
        withExtendedLifetime(target) {}
    }
}

/// "Use on the Mac" for a profile: as the Mac's profile, or on one connected controller as its own profile
/// (GitHub issue 22). The Mac's profile is only used by a controller with no profile of its own, so choosing it
/// alone looked as if it did nothing while the controller in use had one; the menu names each controller instead,
/// says which ones keep their own profile, and turns on what a controller's choice needs to apply.
struct UseOnMacItems: View {
    let profile: PadProfiles.Profile
    @ObservedObject private var pad = DesktopPad.shared
    @ObservedObject private var devices = ControllerDevices.shared
    @ObservedObject private var seats = MacControllerSeats.shared

    static func pads() -> [ControllerDevices.Connected] { ControllerDevices.shared.connected.filter { $0.kind == .gamepad } }
    /// Whether the profile is used on the Mac in any of the ways this menu sets.
    static func inUse(_ id: String) -> Bool {
        let pad = DesktopPad.shared, devices = ControllerDevices.shared
        return pad.on && (pad.profileID == id || pads().contains { devices.ownProfile($0) == id })
    }

    var body: some View {
        let pads = Self.pads()
        let profiles = Dictionary(PadProfiles.profiles().map { ($0.id, $0.name) }, uniquingKeysWith: { a, _ in a })
        Toggle("As the Mac's Profile", isOn: Binding(get: { pad.on && pad.profileID == profile.id }, set: { on in
            if on { pad.profileID = profile.id; pad.on = true; pad.enabled = true } else { pad.on = false }
        }))
        // Player 1's controllers with a profile of their own keep it; the others aren't player 1 on the Mac.
        let keeping = pads.filter { c in devices.ownProfile(c).map { $0 != profile.id } ?? false }
        ForEach(keeping) { c in
            Text("\(name(c)) keeps its own: \(profiles[devices.ownProfile(c) ?? ""] ?? "a profile")")
        }
        if !pads.isEmpty { Divider() }
        ForEach(pads) { c in
            Toggle("Only on \(name(c)) · Player \(devices.slot(c.key))", isOn: Binding(get: { pad.on && devices.ownProfile(c) == profile.id }, set: { on in
                if on {
                    devices.setFallback(c.key, profile.id)
                    pad.on = true; pad.enabled = true
                    // A controller on another player runs a profile on the Mac only alongside the others.
                    if devices.slot(c.key) > 1 { seats.enabled = true }
                } else {
                    devices.setFallback(c.key, nil)
                }
            }))
        }
    }
    private func name(_ c: ControllerDevices.Connected) -> String { devices.remembered(c.key)?.name ?? c.name }
}
