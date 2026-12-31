import AppKit
import UniformTypeIdentifiers
import SwiftUI
import NokcanduCore
import NokcanduAddonKit

/// Controls → Routines → a routine: run it, set how it repeats, and edit or record its steps.
struct RoutinePage: View {
    let id: String
    @ObservedObject var routines = Routines.shared
    @State private var showWarning = false
    /// The page of steps shown, and which end of the list comes first (the newest steps on top, say).
    @State private var page = 0
    @AppStorage("routineStepsLastFirst") private var lastFirst = false

    var body: some View {
        if let r = routines.binding(id) {
            Form {
                warning
                runSection(r)
                stepsSection(r)
            }
            .formStyle(.grouped)
        } else {
            ContentUnavailableView("Routine not found", systemImage: "repeat.circle")
        }
    }

    // MARK: Warning

    private var warning: some View {
        Section {
            HStack(alignment: .top, spacing: 10) {
                Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.orange).font(.title3)
                VStack(alignment: .leading, spacing: 4) {
                    Text("Check the game's rules first").font(.headline)
                    Text(RoutineStore.warning).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            .padding(.vertical, 2)
        }
    }

    // MARK: Running

    @ViewBuilder private func runSection(_ r: Binding<Routine>) -> some View {
        let isRunning = routines.running == id
        Section {
            HStack(spacing: 12) {
                TextField("Name", text: r.name).textFieldStyle(.roundedBorder).font(.title3.weight(.semibold))
                Button { routines.toggle(id) } label: {
                    Label(isRunning ? "Stop" : "Run", systemImage: isRunning ? "stop.fill" : "play.fill").frame(minWidth: 70)
                }
                .buttonStyle(.borderedProminent).tint(isRunning ? .red : .accentColor).controlSize(.large)
                .disabled(r.wrappedValue.steps.isEmpty || routines.recording != nil)
            }
            if isRunning {
                Text(routines.countdown.map { "Starting in \($0)… switch to the game now." }
                     ?? (routines.paused ? "Paused until \(r.wrappedValue.appName ?? "its app") is in front." : "Running · pass \(routines.pass)\(r.wrappedValue.passes.map { " of \($0)" } ?? ""). Press Escape to stop."))
                    .font(.callout).foregroundStyle(routines.paused ? .orange : .green)
            }
            RoutineAppPicker(routine: r)
            Picker("Repeat", selection: r.repeatMode) {
                ForEach(Routine.Repeat.allCases, id: \.self) { Text($0.title).tag($0) }
            }
            if r.wrappedValue.repeatMode == .count {
                Stepper(value: r.count, in: 1...100_000) {
                    LabeledContent("Times") { Text("\(r.wrappedValue.count)").monospacedDigit() }
                }
            }
            if r.wrappedValue.repeatMode != .once {
                Toggle("Stop by itself", isOn: Binding(get: { r.wrappedValue.stopAfterMinutes != nil }, set: { r.wrappedValue.stopAfterMinutes = $0 ? 30 : nil }))
                if let m = r.wrappedValue.stopAfterMinutes {
                    Stepper(value: Binding(get: { m }, set: { r.wrappedValue.stopAfterMinutes = min(24 * 60, max(1, $0)) }), in: 1...(24 * 60), step: 5) {
                        LabeledContent("After") { Text("\(Int(m)) min").monospacedDigit() }
                    }
                }
            }
            Stepper(value: r.startDelay, in: 0...10, step: 1) {
                LabeledContent("Start after") { Text(r.wrappedValue.startDelay == 0 ? "At once" : "\(Int(r.wrappedValue.startDelay)) s").monospacedDigit() }
            }
            LabeledContent("Start and stop key") {
                HStack {
                    Text(r.wrappedValue.shortcut.map(PadProfiles.keyTitle) ?? "None").foregroundStyle(r.wrappedValue.shortcut == nil ? .secondary : .primary)
                    KeyRecordButton { k in r.wrappedValue.shortcut = k == 53 ? nil : k }
                    if r.wrappedValue.shortcut != nil { Button("Clear") { r.wrappedValue.shortcut = nil }.controlSize(.small) }
                }
            }
        } header: {
            Text("Run")
        } footer: {
            Text("Escape always stops a running routine, as do its key, the Stop button at the top of the screen and the menu bar. Everything it holds is let go. Choose a key the game doesn't use (F8, say): the game sees it too. Keys, mouse and controller go to the app or stream in front, and controller buttons to a stream's controller.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    // MARK: Steps

    /// Steps shown at a time: a long recording would otherwise build every row at once.
    static let pageSize = 50

    @ViewBuilder private func stepsSection(_ r: Binding<Routine>) -> some View {
        let recordingHere = routines.recording == id
        let count = r.wrappedValue.steps.count
        let pages = max(1, (count + Self.pageSize - 1) / Self.pageSize)
        let current = min(page, pages - 1)
        let range = (current * Self.pageSize)..<min(count, (current + 1) * Self.pageSize)
        // The steps on this page, as indices into the list (counted from the end with the last step first).
        let shown = range.map { lastFirst ? count - 1 - $0 : $0 }
        Section {
            // The controls first, so they're never a long scroll away.
            HStack(spacing: 10) {
                Menu("Add Step") {
                    ForEach(Routine.Step.Kind.allCases.filter { $0 != .path }, id: \.self) { k in
                        Button(k.title) {
                            guard r.wrappedValue.steps.count < Routine.maxSteps else { return }
                            r.wrappedValue.steps.append(Self.newStep(k))
                            page = lastFirst ? 0 : (r.wrappedValue.steps.count - 1) / Self.pageSize
                        }
                    }
                }
                .fixedSize()
                if recordingHere {
                    Button("Finish Recording") { routines.stopRecording(keep: true) }
                    Button("Cancel") { routines.stopRecording(keep: false) }
                } else {
                    Menu("Record") {
                        Button("Record, Replacing the Steps") { page = 0; routines.record(into: id, append: false) }
                        Button("Record and Add to the End") { routines.record(into: id, append: true) }
                    }
                    .fixedSize()
                    .disabled(routines.running != nil)
                }
                if r.wrappedValue.steps.contains(where: { $0.kind == .move }) {
                    Button("Join Movements into Paths") { r.wrappedValue.steps = Routine.joinMovements(r.wrappedValue.steps); page = 0 }
                        .help("Turns runs of mouse movements and short waits into single path steps, playing exactly as before.")
                }
                Spacer()
                Picker("Order", selection: $lastFirst) {
                    Text("First step first").tag(false)
                    Text("Last step first").tag(true)
                }
                .labelsHidden().fixedSize()
                .onChange(of: lastFirst) { _, _ in page = 0 }
                if count > 0 {
                    Button("Remove All", role: .destructive) { r.wrappedValue.steps = []; page = 0 }.controlSize(.small)
                }
            }
            if recordingHere {
                Text(routines.recordCountdown.map { "Recording starts in \($0)… switch to the game." } ?? "Recording keys, mouse buttons, movement and scrolling. Everything you type is recorded (macOS keeps password fields out), so don't type anything private. Press Escape to finish.")
                    .font(.callout).foregroundStyle(.red)
            }
            if count == 0 {
                Text("No steps yet. Add some, or record what you do.").foregroundStyle(.secondary)
            }
            ForEach(shown.map { ($0, r.wrappedValue.steps[$0].id) }, id: \.1) { i, _ in
                RoutineStepRow(index: i, step: Binding(get: { r.wrappedValue.steps.indices.contains(i) ? r.wrappedValue.steps[i] : Routine.Step(.wait) },
                                                       set: { if r.wrappedValue.steps.indices.contains(i) { r.wrappedValue.steps[i] = $0 } }),
                               count: count,
                               move: { d in let j = i + d; guard r.wrappedValue.steps.indices.contains(j) else { return }; r.wrappedValue.steps.swapAt(i, j) },
                               duplicate: { var c = r.wrappedValue.steps[i]; c.id = UUID().uuidString; r.wrappedValue.steps.insert(c, at: i + 1) },
                               remove: { r.wrappedValue.steps.remove(at: i) })
            }
            if pages > 1 {
                HStack {
                    Button { page = max(0, current - 1) } label: { Image(systemName: "chevron.left") }.disabled(current == 0)
                    Text(lastFirst ? "Steps \(count - range.lowerBound)–\(count - range.upperBound + 1) of \(count)" : "Steps \(range.lowerBound + 1)–\(range.upperBound) of \(count)").monospacedDigit()
                    Button { page = min(pages - 1, current + 1) } label: { Image(systemName: "chevron.right") }.disabled(current >= pages - 1)
                    Spacer()
                    Picker("Page", selection: Binding(get: { current }, set: { page = $0 })) {
                        ForEach(0..<pages, id: \.self) { p in Text("Page \(p + 1)").tag(p) }
                    }
                    .labelsHidden().fixedSize()
                }
                .buttonStyle(.borderless)
            }
        } header: {
            HStack {
                Text("Steps")
                Spacer()
                if count > 0 { Text("\(count) step\(count == 1 ? "" : "s") · one pass \(Self.seconds(r.wrappedValue.timeline.duration))").font(.caption).foregroundStyle(.secondary) }
            }
        } footer: {
            Text("Recording captures the keyboard and mouse after the start delay, each movement as one path step; add controller steps by hand. Steps that hold something down are let go when a pass ends or the routine stops. Routines stay on this Mac and are never included in problem reports or diagnostics.")
                .font(.caption).foregroundStyle(.secondary)
        }
    }

    static func newStep(_ k: Routine.Step.Kind) -> Routine.Step {
        switch k {
        case .key, .keyDown, .keyUp: Routine.Step(k, key: 14)
        case .click, .mouseDown, .mouseUp: Routine.Step(k, mouse: .left)
        case .path: Routine.Step(k)
        case .moveTo: Routine.Step(k, x: (CGEvent(source: nil)?.location.x ?? 0).rounded(), y: (CGEvent(source: nil)?.location.y ?? 0).rounded())
        case .move: Routine.Step(k, x: 100, y: 0, ms: 200)
        case .scroll: Routine.Step(k, amount: -3)
        case .button, .buttonDown, .buttonUp: Routine.Step(k, button: .a)
        case .stick: Routine.Step(k, x: 0, y: 1, stick: 0, ms: 500)
        case .type: Routine.Step(k, text: "gg")
        case .wait: Routine.Step(k, ms: 500)
        }
    }

    static func seconds(_ s: Double) -> String { s < 1 ? "\(Int((s * 1000).rounded())) ms" : String(format: "%.1f s", s) }
}

/// One step: what it does, and its details, in one row.
struct RoutineStepRow: View {
    let index: Int
    @Binding var step: Routine.Step
    let count: Int
    let move: (Int) -> Void
    let duplicate: () -> Void
    let remove: () -> Void

    private static let directions: [(String, Double, Double)] = [
        ("Up", 0, 1), ("Up right", 0.707, 0.707), ("Right", 1, 0), ("Down right", 0.707, -0.707),
        ("Down", 0, -1), ("Down left", -0.707, -0.707), ("Left", -1, 0), ("Up left", -0.707, 0.707),
    ]
    private static let controllerButtons: [PadProfiles.Input] = PadProfiles.Input.padButtons + [.lt, .rt]

    var body: some View {
        HStack(spacing: 8) {
            Text("\(index + 1)").font(.caption.monospacedDigit()).foregroundStyle(.secondary).frame(width: 24, alignment: .trailing)
            Picker("Step", selection: Binding(get: { step.kind }, set: { k in
                guard k != step.kind else { return }
                var n = RoutinePage.newStep(k); n.id = step.id
                // Keep what carries over (the key, the mouse button, the controller button).
                if k.usesKey, let key = step.key { n.key = key }
                if k.usesMouse, let m = step.mouse { n.mouse = m }
                if k.usesButton, let b = step.button { n.button = b }
                step = n
            })) { ForEach(Routine.Step.Kind.allCases.filter { $0 != .path || step.kind == .path }, id: \.self) { Text($0.title).tag($0) } }
                .labelsHidden().frame(width: 200)
            details
            Spacer(minLength: 0)
            Menu {
                Button("Move Up") { move(-1) }.disabled(index == 0)
                Button("Move Down") { move(1) }.disabled(index >= count - 1)
                Button("Duplicate") { duplicate() }
                Divider()
                Button("Remove", role: .destructive) { remove() }
            } label: { Image(systemName: "ellipsis.circle") }
                .menuStyle(.borderlessButton).menuIndicator(.hidden).fixedSize()
        }
    }

    @ViewBuilder private var details: some View {
        switch step.kind {
        case .key, .keyDown, .keyUp:
            // A menu, not a picker: its list of every key is only made when it's opened.
            Menu(PadProfiles.keyTitle(step.key ?? 14)) {
                ForEach(PadProfiles.keys) { k in Button(k.title) { step.key = k.code } }
            }
            .frame(width: 130)
            KeyRecordButton { step.key = $0 }
            if step.kind == .key { msField("held") }
        case .click, .mouseDown, .mouseUp:
            Picker("Button", selection: Binding(get: { step.mouse ?? .left }, set: { step.mouse = $0 })) {
                ForEach(PadProfiles.MouseButton.allCases, id: \.self) { Text($0.title).tag($0) }
            }.labelsHidden().frame(width: 130)
            if step.kind == .click { msField("held") }
        case .move:
            number("Right", Binding(get: { Int(step.x ?? 0) }, set: { step.x = Double($0) }), width: 60)
            number("Down", Binding(get: { Int(step.y ?? 0) }, set: { step.y = Double($0) }), width: 60)
            msField("over")
        case .path:
            let pts = step.path ?? []
            Text("\(pts.count) moves, \(pts.reduce(0) { $0 + $1.dx }) right, \(pts.reduce(0) { $0 + $1.dy }) down, over \(step.duration) ms")
                .foregroundStyle(.secondary).lineLimit(1)
        case .moveTo:
            number("X", Binding(get: { Int(step.x ?? 0) }, set: { step.x = Double($0) }), width: 60)
            number("Y", Binding(get: { Int(step.y ?? 0) }, set: { step.y = Double($0) }), width: 60)
            Text("from the top left").foregroundStyle(.secondary).font(.caption)
        case .scroll:
            Stepper(value: Binding(get: { step.amount ?? -3 }, set: { step.amount = $0 == 0 ? ((step.amount ?? 0) > 0 ? -1 : 1) : $0 }), in: -50...50) {
                Text("\(abs(step.amount ?? -3)) \((step.amount ?? -3) >= 0 ? "up" : "down")").monospacedDigit()
            }
        case .button, .buttonDown, .buttonUp:
            Picker("Button", selection: Binding(get: { step.button ?? .a }, set: { step.button = $0 })) {
                ForEach(Self.controllerButtons, id: \.self) { Text($0.title()).tag($0) }
            }.labelsHidden().frame(width: 150)
            if step.kind == .button { msField("held") }
        case .stick:
            Picker("Stick", selection: Binding(get: { step.stick ?? 0 }, set: { step.stick = $0 })) {
                Text("Left stick").tag(0); Text("Right stick").tag(1)
            }.labelsHidden().frame(width: 110)
            Picker("Direction", selection: Binding(get: { directionIndex }, set: { i in
                let m = strength; step.x = Self.directions[i].1 * m; step.y = Self.directions[i].2 * m
            })) { ForEach(Self.directions.indices, id: \.self) { Text(Self.directions[$0].0).tag($0) } }
                .labelsHidden().frame(width: 110)
            number("%", Binding(get: { Int((strength * 100).rounded()) }, set: { p in
                let m = Double(min(100, max(5, p))) / 100, d = Self.directions[directionIndex]
                step.x = d.1 * m; step.y = d.2 * m
            }), width: 44)
            msField("for")
        case .type:
            TextField("Text", text: Binding(get: { step.text ?? "" }, set: { step.text = String($0.prefix(500)) })).textFieldStyle(.roundedBorder).labelsHidden().frame(maxWidth: 220)
        case .wait:
            msField(nil)
        }
    }

    private var strength: Double { min(1, max(0.05, ((step.x ?? 0) * (step.x ?? 0) + (step.y ?? 1) * (step.y ?? 1)).squareRoot())) }
    private var directionIndex: Int {
        let a = atan2(step.x ?? 0, step.y ?? 1) * 180 / .pi
        return Int(((a + 360 + 22.5).truncatingRemainder(dividingBy: 360)) / 45) % 8
    }

    private func msField(_ label: String?) -> some View {
        HStack(spacing: 4) {
            if let label { Text(label).foregroundStyle(.secondary) }
            TextField("ms", value: Binding(get: { step.ms ?? Routine.Step.defaultMS(step.kind) }, set: { step.ms = min(Routine.maxStepMS, max(0, $0)) }), format: .number)
                .textFieldStyle(.roundedBorder).labelsHidden().frame(width: 70).multilineTextAlignment(.trailing)
            Text("ms").foregroundStyle(.secondary)
        }
    }
    private func number(_ label: String, _ v: Binding<Int>, width: CGFloat) -> some View {
        HStack(spacing: 4) {
            Text(label).foregroundStyle(.secondary)
            TextField(label, value: v, format: .number).textFieldStyle(.roundedBorder).labelsHidden().frame(width: width).multilineTextAlignment(.trailing)
        }
    }
}

/// Menu bar: run or stop a routine.
struct RoutinesMenu: View {
    @ObservedObject var routines = Routines.shared
    var body: some View {
        if !routines.list.isEmpty {
            Menu(routines.running.flatMap { routines.routine($0)?.name }.map { "Routine: \($0)" } ?? "Routines") {
                ForEach(routines.list) { r in
                    Button(routines.running == r.id ? "Stop \(r.name)" : "Run \(r.name)") { routines.toggle(r.id) }
                        .disabled(r.steps.isEmpty)
                }
            }
        }
    }
}

/// Where a routine works: any app (whatever is in front), or one app it waits for.
struct RoutineAppPicker: View {
    @Binding var routine: Routine

    private var running: [NSRunningApplication] {
        var seen = Set<String>()
        return NSWorkspace.shared.runningApplications
            .filter { $0.activationPolicy == .regular && $0.bundleIdentifier != nil }
            .filter { seen.insert($0.bundleIdentifier!).inserted }
            .sorted { ($0.localizedName ?? "").localizedCaseInsensitiveCompare($1.localizedName ?? "") == .orderedAscending }
    }

    var body: some View {
        LabeledContent {
            Menu {
                Button("Any App") { set(nil, nil, nil) }
                Divider()
                Section("Open Now") {
                    ForEach(running, id: \.processIdentifier) { a in
                        // Nokcandu itself: its stream windows.
                        let name = a.bundleIdentifier == Bundle.main.bundleIdentifier ? "Nokcandu (streams)" : a.localizedName ?? a.bundleIdentifier ?? "App"
                        Button(name) { set(a.bundleIdentifier, name, a.bundleURL?.path) }
                    }
                }
                Divider()
                Button("Choose an App…") { choose() }
            } label: {
                HStack(spacing: 6) {
                    if let p = routine.appPath { Image(nsImage: NSWorkspace.shared.icon(forFile: p)).resizable().frame(width: 16, height: 16) }
                    Text(routine.appName ?? "Any app")
                }
            }
            .fixedSize()
        } label: {
            HStack(spacing: 4) {
                Text("Works in")
                InfoButton("Any app: it plays into whatever is in front, as a controller profile does. One app: it plays only while that app is in front; switch away and it pauses and lets go of everything, and when you come back it starts its current pass again. Its start and stop key then works only in that app. For a game from a game launcher, choose the game's app.")
            }
        }
    }

    private func set(_ id: String?, _ name: String?, _ path: String?) {
        routine.appBundleID = id; routine.appName = name; routine.appPath = path
    }
    private func choose() {
        let p = NSOpenPanel()
        p.allowedContentTypes = [.application]
        p.directoryURL = URL(fileURLWithPath: "/Applications")
        p.prompt = "Choose"
        guard p.runModal() == .OK, let u = p.url else { return }
        let b = Bundle(url: u)
        set(b?.bundleIdentifier, FileManager.default.displayName(atPath: u.path).replacingOccurrences(of: ".app", with: ""), u.path)
    }
}

/// Routine files: export one or all, import from a file or one dropped on the window.
@MainActor
enum RoutineActions {
    static func export(_ id: String, model: AppModel) {
        let routines = Routines.shared
        routines.flushSave()
        guard let r = routines.routine(id) else { return }
        save([r], name: RoutineFiles.fileName(for: r), model: model)
    }
    static func exportAll(model: AppModel) {
        let routines = Routines.shared
        routines.flushSave()
        guard !routines.list.isEmpty else { model.say("There are no routines to export yet."); return }
        save(routines.list, name: RoutineFiles.allFileName, model: model)
    }
    private static func save(_ list: [Routine], name: String, model: AppModel) {
        let panel = NSSavePanel()
        panel.nameFieldStringValue = name
        panel.allowedContentTypes = [.json]
        panel.message = "Typed text in a routine is saved as it is. Share routines only with people you'd show it to."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        do {
            try RoutineFiles.data(list).write(to: url, options: .atomic)
            model.say(list.count == 1 ? "Saved “\(list[0].name)” as \(url.lastPathComponent)." : "Saved \(list.count) routines in \(url.lastPathComponent). Drop it on Nokcandu to add them, here or on another Mac.")
        } catch { model.fail(error) }
    }

    static func importFile(model: AppModel) {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.json]
        panel.allowsMultipleSelection = true
        panel.message = "Choose routine files (.nokroutine.json)."
        guard panel.runModal() == .OK, !panel.urls.isEmpty else { return }
        importFiles(panel.urls, model: model)
    }

    /// Reads the files, shows what the routines would do, and adds them (as new routines) if you agree.
    static func importFiles(_ urls: [URL], model: AppModel) {
        var incoming: [Routine] = []
        do { for u in urls { incoming += try RoutineFiles.read(u) } } catch { model.fail(error); return }
        let routines = Routines.shared
        routines.flushSave()
        let merged = RoutineFiles.merge(incoming, into: routines.list)
        guard !merged.added.isEmpty else {
            model.say(merged.overLimit > 0 ? "Nokcandu keeps up to \(RoutineStore.limit) routines; delete some to add more." : "Those routines are already here.")
            return
        }
        let alert = NSAlert()
        alert.messageText = merged.added.count == 1 ? "Add the routine “\(merged.added[0].name)”?" : "Add \(merged.added.count) routines?"
        let notes = RoutineFiles.reviewNotes(merged.added)
        alert.informativeText = "A routine presses keys, clicks and moves the mouse in whatever app is in front while it runs. Add only routines you trust; nothing runs until you start it."
            + (notes.isEmpty ? "" : "\n\nIt:\n• " + notes.prefix(12).joined(separator: "\n• ") + (notes.count > 12 ? "\n• and \(notes.count - 12) more" : ""))
        alert.alertStyle = notes.contains { $0.contains("types “") } ? .warning : .informational
        alert.addButton(withTitle: merged.added.count == 1 ? "Add Routine" : "Add Routines"); alert.addButton(withTitle: "Cancel")
        guard alert.runModal() == .alertFirstButtonReturn else { return }
        routines.list = merged.list
        model.profileSelection = "routine:" + merged.added[0].id
        var said = merged.added.count == 1 ? "Added “\(merged.added[0].name)”." : "Added \(merged.added.count) routines."
        if merged.alreadyHere > 0 { said += " \(merged.alreadyHere) already here." }
        if merged.overLimit > 0 { said += " \(merged.overLimit) not added: Nokcandu keeps up to \(RoutineStore.limit)." }
        model.say(said)
    }
}
