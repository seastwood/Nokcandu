import SwiftUI
import AppKit
import UniformTypeIdentifiers
import NokcanduCore

/// Editable settings for games added through Nokcandu: name, program, launch options, extra
/// environment variables and the disc image. Changes are journaled and regenerate the launcher.
struct GameSettingsSection: View {
    @EnvironmentObject var model: AppModel
    let game: InstalledGame

    @State private var draft: CustomGameConfig
    @State private var candidates: [CustomGames.ExeCandidate] = []
    @State private var envRows: [EnvRow]
    @State private var launcherEdited = false
    @State private var saving = false
    /// Fixes that have to be undone (and set up again) before the program can change.
    @State private var fixesToRedo: [CompatibilityFix]?

    struct EnvRow: Identifiable, Hashable { var id = UUID(); var key: String; var value: String }

    init(game: InstalledGame) {
        self.game = game
        let c = game.custom!
        _draft = State(initialValue: c)
        _envRows = State(initialValue: (c.environment ?? [:]).sorted { $0.key < $1.key }.map { EnvRow(key: $0.key, value: $0.value) })
    }

    var original: CustomGameConfig { game.custom! }
    var isSteam: Bool { game.usesSharedSteam }

    var environment: [String: String]? {
        let pairs = envRows.filter { !$0.key.trimmingCharacters(in: .whitespaces).isEmpty }
        return pairs.isEmpty ? nil : Dictionary(pairs.map { ($0.key.trimmingCharacters(in: .whitespaces), $0.value) }, uniquingKeysWith: { _, b in b })
    }
    var edited: CustomGameConfig { var c = draft; c.environment = isSteam ? original.environment : environment; return c }
    var dirty: Bool { edited != original }
    var invalidKeys: [String] { envRows.map(\.key).filter { !$0.isEmpty && !CustomGames.isValidEnvName($0) } }

    var body: some View {
        SettingsSection(title: "Launch", info: "How Nokcandu starts this game: its name, the Windows program Play opens, the options passed to it, and its disc image. Saving writes the game's launcher again (the small start-up script that opens Wine and the game).") {
                row("Name") {
                    TextField("Name", text: $draft.name).frame(maxWidth: 320)
                }
                if !isSteam {
                    row("Program") {
                        HStack {
                            Menu {
                                ForEach(candidates) { c in
                                    Button("\(c.url.lastPathComponent) — \(c.windowsPath)") { draft.exe = c.windowsPath }
                                }
                                Divider()
                                Button("Choose Another…") { chooseExe() }
                            } label: {
                                Text(draft.exe.split(separator: "\\").last.map(String.init) ?? draft.exe)
                            }
                            .frame(maxWidth: 320)
                            .onAppear(perform: loadCandidates)
                        }
                    }
                    Text(draft.exe).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                    SettingNote("The Windows program Play starts. Choose another if the game has a separate launcher or a fixed copy of its program.")
                }
                row("Launch options") {
                    TextField(isSteam ? "e.g. -novid -console" : "e.g. -window -opengl -nosound", text: $draft.arguments)
                        .font(.body.monospaced()).frame(maxWidth: 420)
                }
                if isSteam {
                    Text("Passed to the game when Steam starts it.").font(.caption).foregroundStyle(.secondary)
                }
                if let disc = draft.disc {
                    row("Disc image") {
                        HStack {
                            Text("\(disc.imageName) (label \(disc.volumeLabel.isEmpty ? "none" : disc.volumeLabel))").lineLimit(1).truncationMode(.middle)
                            Button("Replace…") { replaceDisc() }
                        }
                    }
                }
                if !isSteam {
                    DisclosureGroup("Advanced: environment variables") {
                        VStack(alignment: .leading, spacing: 6) {
                            Text("Added to the launcher after the graphics mode, so they can override it (for example WINEDLLOVERRIDES or DXVK_HUD=fps).")
                                .font(.caption).foregroundStyle(.secondary)
                            ForEach($envRows) { $r in
                                HStack {
                                    TextField("NAME", text: $r.key).font(.body.monospaced()).frame(width: 200)
                                    Text("=")
                                    TextField("value", text: $r.value).font(.body.monospaced())
                                    Button { envRows.removeAll { $0.id == r.id } } label: { Image(systemName: "minus.circle") }.buttonStyle(.borderless)
                                }
                            }
                            Button { envRows.append(EnvRow(key: "", value: "")) } label: { Label("Add Variable", systemImage: "plus") }
                                .buttonStyle(.borderless)
                            if !invalidKeys.isEmpty {
                                Text("Not allowed: \(invalidKeys.joined(separator: ", ")). Names use letters, digits and _; PATH, WINEPREFIX, HOME and DYLD_FALLBACK_LIBRARY_PATH are managed by Nokcandu.")
                                    .font(.caption).foregroundStyle(.orange)
                            }
                        }
                        .padding(.top, 4)
                    }.disclosureGroupStyle(WholeRowDisclosureStyle())
                    PendingSettingBadge(title: "Advanced: environment variables")
                }
                if launcherEdited {
                    Label("The launcher was edited outside Nokcandu. Saving will replace it (the old one is kept so it can be undone).", systemImage: "exclamationmark.triangle")
                        .font(.caption).foregroundStyle(.orange)
                }
                HStack {
                    Button("Save Changes") { save() }
                        .buttonStyle(.borderedProminent)
                        .disabled(!dirty || saving || !invalidKeys.isEmpty || draft.name.trimmingCharacters(in: .whitespaces).isEmpty)
                    Button("Revert") { revert() }.disabled(!dirty)
                    Spacer()
                    Button("Rebuild Launcher") { save(force: true, always: true) }
                        .help("Regenerates the launcher from these settings.")
                    InfoButton("Rebuild Launcher writes the game's start-up script again from these settings. Use it if the game stopped starting after an update or a change made outside Nokcandu. Settings, saves and fixes stay as they are.")
                }
        }
        .onAppear(perform: checkLauncher)
        .confirmationDialog("Change \(game.name)'s program?", isPresented: Binding(get: { fixesToRedo != nil }, set: { if !$0 { fixesToRedo = nil } })) {
            Button("Change Program") { changeProgram() }
            Button("Cancel", role: .cancel) { fixesToRedo = nil }
        } message: {
            Text("These fixes were set up for the current program, so Nokcandu undoes them first, switches the program, then sets them up again for the new one where they apply:\n\n"
                 + (fixesToRedo ?? []).map { "• " + $0.title }.joined(separator: "\n")
                 + "\n\nA restore point is taken first, so you can go back.")
        }
    }

    func changeProgram() {
        fixesToRedo = nil
        saving = true
        let c = edited, g = game
        model.changeSetting(for: g, title: "Game Settings", success: "Program changed; applicable fixes were set up again.", change: .custom(c, force: false, changeProgram: true), completion: { _ in saving = false })
    }

    func row<C: View>(_ label: String, @ViewBuilder _ content: () -> C) -> some View {
        HStack(alignment: .firstTextBaseline) {
            Text(label).foregroundStyle(.secondary).frame(width: 120, alignment: .leading)
            PendingSettingBadge(title: label)
            content()
        }
    }

    func loadCandidates() {
        let g = game
        Task {
            candidates = await Task.detached { CustomGames.executables(for: g) }.value
        }
    }

    func checkLauncher() {
        // Compare with the settings on disk, not the page's copy: Nokcandu itself may have just brought the
        // launcher up to date (after an update), which isn't an outside edit.
        let g = game
        Task {
            launcherEdited = await Task.detached(priority: .userInitiated) { () -> Bool in
                guard let l = g.launcherURL, let sha = try? Hashing.sha256(file: l),
                      let saved = CustomGameConfig.load(contents: g.contents)?.launcherSHA else { return false }
                return sha != saved
            }.value
        }
    }

    func chooseExe() {
        let p = NSOpenPanel()
        p.directoryURL = game.prefix.appendingPathComponent("drive_c")
        p.allowedContentTypes = [UTType(filenameExtension: "exe")].compactMap { $0 }
        guard p.runModal() == .OK, let u = p.url else { return }
        if let w = CustomGames.windowsPath(forUnix: u, prefix: game.prefix) { draft.exe = w }
        else { model.fail(NokError("Choose a program inside this game's C: drive. To add files, open the C: drive from Files & Tools.")) }
    }

    func replaceDisc() {
        let p = NSOpenPanel()
        p.allowedContentTypes = ["iso", "cdr"].compactMap { UTType(filenameExtension: $0) }
        guard p.runModal() == .OK, let u = p.url else { return }
        do { draft = try CustomGames.prepareDisc(u, for: game, current: draft) } catch { model.fail(error) }
    }

    func revert() {
        draft = original
        envRows = (original.environment ?? [:]).sorted { $0.key < $1.key }.map { EnvRow(key: $0.key, value: $0.value) }
    }

    func save(force: Bool = false, always: Bool = false) {
        guard dirty || always else { return }
        if edited.exe != original.exe {
            let fixes = CompatibilityFix.allCases.filter { CompatibilityFixes.isInstalled($0, for: game) }
            if !fixes.isEmpty { fixesToRedo = fixes; return }
        }
        saving = true
        let c = edited, g = game, f = force || launcherEdited
        model.changeSetting(for: g, title: "Game Settings", change: .custom(c, force: f, changeProgram: false), completion: { _ in saving = false })
    }
}

/// Folders and Windows tools for any game with a Windows environment.
struct FilesToolsSection: View {
    @EnvironmentObject var model: AppModel
    let game: InstalledGame

    var places: [WineTools.Place] { WineTools.places(for: game) }
    var hasWine: Bool { WineTools.hostContents(for: game) != nil }

    var body: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 12) {
                Text("Files").font(.subheadline.bold())
                FlowButtons(items: places.map { p in (p.title, p.symbol, { NSWorkspace.shared.open(p.url) }) })
                if hasWine {
                    DrivesSection(game: game).padding(.top, 4)
                    Text("Windows tools").font(.subheadline.bold()).padding(.top, 4)
                    if game.usesSharedSteam {
                        Text("These open the shared Steam's Windows environment, which all your Steam games use.")
                            .font(.caption).foregroundStyle(.secondary)
                    } else if game.recipe?.hasInstaller == true || game.recipe?.id.hasPrefix("custom") == false {
                        Text("This game uses a tested recipe; changes made here can affect it. Diagnostics will show what differs.")
                            .font(.caption).foregroundStyle(.secondary)
                    }
                    FlowButtons(items: WineTools.Tool.allCases.map { t in (t.title, t.symbol, { open(t) }) }
                                + [("Run a Windows Program…", "play.rectangle", runProgram),
                                   ("Microphone Access…", "mic", { NSWorkspace.shared.open(AppPrivacy.microphoneSettings) }),
                                   ("Force Quit Windows Programs", "xmark.octagon", stopAll)])
                }
            }
            .padding(6)
            .frame(maxWidth: .infinity, alignment: .leading)
        } label: { Text("Files & Tools").font(.headline) }
    }

    func open(_ t: WineTools.Tool) {
        do { try WineTools.open(t, for: game); model.say("Opening \(t.title)…") } catch { model.fail(error) }
    }

    func stopAll() {
        let g = game
        Task {
            do { try await WineTools.stopAll(for: g); model.say("Stopped all Windows programs for \(g.usesSharedSteam ? "Steam" : g.name).") }
            catch { model.fail(error) }
            model.refreshRunStates()
        }
    }

    func runProgram() {
        let p = NSOpenPanel()
        p.allowedContentTypes = ["exe", "msi", "bat"].compactMap { UTType(filenameExtension: $0) }
        p.message = "Choose a Windows program to run once in \(game.name)'s Windows environment (an installer, a patch, a tool…)."
        guard p.runModal() == .OK, let u = p.url else { return }
        do { try WineTools.runProgram(u, for: game); model.say("Starting \(u.lastPathComponent)…") } catch { model.fail(error) }
    }
}

/// Wrapping row of small bordered buttons.
struct FlowButtons: View {
    let items: [(String, String, () -> Void)]
    var body: some View {
        LazyVGrid(columns: [GridItem(.adaptive(minimum: 190), alignment: .leading)], alignment: .leading, spacing: 8) {
            ForEach(items.indices, id: \.self) { i in
                Button(action: items[i].2) { Label(items[i].0, systemImage: items[i].1).frame(maxWidth: .infinity, alignment: .leading) }
                    .buttonStyle(.bordered)
            }
        }
    }
}

/// Shows which program a game starts and lets you switch it on the spot (saved immediately, undoable).
struct ProgramPicker: View {
    @EnvironmentObject var model: AppModel
    let game: InstalledGame
    var onChange: () -> Void = {}
    @State private var exe: String
    @State private var candidates: [CustomGames.ExeCandidate] = []

    init(game: InstalledGame, onChange: @escaping () -> Void = {}) {
        self.game = game; self.onChange = onChange
        _exe = State(initialValue: game.custom?.exe ?? "")
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 4) {
            HStack {
                Text("Program").frame(width: 70, alignment: .leading)
                Menu {
                    ForEach(candidates) { c in
                        Button("\(c.url.lastPathComponent) — \(c.windowsPath)") { apply(c.windowsPath) }
                    }
                    Divider()
                    Button("Choose Another…", action: chooseOther)
                } label: { Text(exe.split(separator: "\\").last.map(String.init) ?? exe) }
                .frame(maxWidth: 320)
            }
            Text(exe).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
        }
        .task {
            let g = game
            candidates = await Task.detached { CustomGames.executables(for: g) }.value
        }
    }

    func apply(_ path: String) {
        guard var c = game.custom, path != c.exe else { return }
        c.exe = path
        do {
            try CustomGames.saveAll(c, to: game)
            exe = path
            model.say("\(game.name) now starts \(path.split(separator: "\\").last ?? "").")
            model.refresh(); onChange()
        } catch { model.fail(error) }
    }

    func chooseOther() {
        let p = NSOpenPanel()
        p.directoryURL = game.prefix.appendingPathComponent("drive_c")
        p.allowedContentTypes = [UTType(filenameExtension: "exe")].compactMap { $0 }
        guard p.runModal() == .OK, let u = p.url else { return }
        if let w = CustomGames.windowsPath(forUnix: u, prefix: game.prefix) { apply(w) }
        else { model.fail(NokError("Choose a program inside this game's C: drive.")) }
    }
}

/// Recipes supply defaults; players can override them without losing specialized launch preparation.
struct RecipeSettingsSection: View {
    @EnvironmentObject var model: AppModel
    let game: InstalledGame
    @State private var draft: RecipeSettings.Settings
    @State private var rows: [GameSettingsSection.EnvRow]
    @State private var saving = false

    init(game: InstalledGame) {
        self.game = game
        let value = PendingSettings.recipe(for: game) ?? RecipeSettings.load(game)
        _draft = State(initialValue: value)
        _rows = State(initialValue: value.environment.sorted { $0.key < $1.key }.map { .init(key: $0.key, value: $0.value) })
    }
    /// What's saved now (or waiting to be applied); the graphics mode is chosen on the Display tab.
    var current: RecipeSettings.Settings { PendingSettings.recipe(for: game) ?? RecipeSettings.load(game) }
    var edited: RecipeSettings.Settings {
        var value = draft
        value.environment = Dictionary(rows.filter { !$0.key.isEmpty }.map { ($0.key, $0.value) }, uniquingKeysWith: { _, b in b })
        value.graphics = current.graphics
        return value
    }
    var dirty: Bool { edited != current }
    var body: some View {
        SettingsSection(title: "Launch", info: "The recipe's own launch method is tested for this game. You can start another program, add options or environment variables, and go back to the recipe at any time. Changes apply after the game closes.") {
            SettingRow(title: "Program") {
                HStack {
                    Button(draft.program.isEmpty ? "Recipe launch method" : (draft.program as NSString).lastPathComponent) { chooseProgram() }
                    if !draft.program.isEmpty { Button("Use Recipe") { draft.program = "" } }
                }
            }
            if !draft.program.isEmpty {
                Text(draft.program).font(.caption.monospaced()).textSelection(.enabled)
                Text("A different program can bypass the recipe's required launcher. Use Recipe restores the tested launch method.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            SettingRow(title: "Launch options") { TextField("Additional game options", text: $draft.arguments).font(.body.monospaced()) }
            PendingSettingBadge(title: "Advanced environment variables")
            DisclosureGroup("Advanced environment variables") {
                ForEach($rows) { $row in
                    HStack {
                        TextField("NAME", text: $row.key).frame(width: 180)
                        TextField("value", text: $row.value)
                        Button { rows.removeAll { $0.id == row.id } } label: { Image(systemName: "minus.circle") }.buttonStyle(.plain)
                    }.font(.body.monospaced())
                }
                HStack { Button("Add Variable") { rows.append(.init(key: "", value: "")) }; Spacer() }
                Text("These override the recipe's variables. Microphone access remains controlled by the Microphone switch.").font(.caption).foregroundStyle(.secondary)
            }.disclosureGroupStyle(WholeRowDisclosureStyle())
            HStack {
                Button("Save Changes") { save() }.buttonStyle(.borderedProminent)
                    .disabled(saving || !dirty || rows.contains { !$0.key.isEmpty && !CustomGames.isValidEnvName($0.key) })
                Button("Revert") { revert() }.disabled(saving || !dirty)
                Spacer()
                Button("Recipe Defaults") { var d = RecipeSettings.Settings(); d.microphone = draft.microphone; draft = d; rows = [] }.disabled(saving)
            }
        }
    }
    func chooseProgram() {
        let panel = NSOpenPanel()
        panel.directoryURL = game.prefix.appendingPathComponent("drive_c")
        panel.allowedContentTypes = [UTType(filenameExtension: "exe")].compactMap { $0 }
        guard panel.runModal() == .OK, let url = panel.url else { return }
        if let path = CustomGames.windowsPath(forUnix: url, prefix: game.prefix) { draft.program = path }
        else { model.fail(NokError("Choose a program inside this game's Windows environment.")) }
    }
    func revert() {
        draft = current
        rows = draft.environment.sorted { $0.key < $1.key }.map { .init(key: $0.key, value: $0.value) }
    }
    func save() {
        saving = true
        let value = edited
        model.changeSetting(for: game, title: "Launch", success: "Launch settings saved.", change: .recipe(value), completion: { _ in saving = false })
    }
}
