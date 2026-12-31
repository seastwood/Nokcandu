import AppKit
import ApplicationServices
import SwiftUI
import NokcanduCore
import NokcanduPadEngine

/// Runs and records routines (Controls → Routines). A routine's keys, mouse and controller go out the same way as a
/// controller profile's: to the stream in front, a connected launcher game's controller, or macOS. Escape always stops one, as
/// do its own key, the menu bar, the Stop button on screen and its page. Everything held is let go when it stops.
@MainActor
final class Routines: ObservableObject {
    static let shared = Routines()

    @Published var list: [Routine] = RoutineStore.load() { didSet { if list != oldValue { saveSoon() } } }
    /// The routine running (its id), the seconds left before it starts, and which pass it's on.
    @Published private(set) var running: String?
    @Published private(set) var countdown: Int?
    @Published private(set) var pass = 0
    /// Waiting for its app to come to the front.
    @Published private(set) var paused = false
    /// Recording into a routine (its id), and the seconds left before recording starts.
    @Published private(set) var recording: String?
    @Published private(set) var recordCountdown: Int?

    private var task: Task<Void, Never>?
    private var stopMonitor: Any?
    private var shortcutMonitor: Any?
    private var heldKeys = Set<Int>(), heldMouse = Set<Int>(), heldPad = Set<Int>(), movedAxes = Set<Int>()

    // MARK: Saving

    private var pendingSave: DispatchWorkItem?
    private func saveSoon() {
        pendingSave?.cancel()
        let w = DispatchWorkItem { [weak self] in MainActor.assumeIsolated { self?.flushSave() } }
        pendingSave = w
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.5, execute: w)
    }
    func flushSave() {
        pendingSave?.cancel(); pendingSave = nil
        do { try RoutineStore.save(list) } catch { NSLog("Nokcandu: routines not saved: \(error)") }
        watchShortcuts()
    }

    // MARK: Editing

    func routine(_ id: String) -> Routine? { list.first { $0.id == id } }
    func binding(_ id: String) -> Binding<Routine>? {
        guard list.contains(where: { $0.id == id }) else { return nil }
        return Binding(get: { self.list.first { $0.id == id } ?? Routine(name: "") },
                       set: { v in if let i = self.list.firstIndex(where: { $0.id == id }) { self.list[i] = v } })
    }
    @discardableResult func add(_ r: Routine) -> String? {
        guard list.count < RoutineStore.limit else { NSSound.beep(); return nil }
        var r = r
        r.id = UUID().uuidString
        let names = Set(list.map { $0.name.lowercased() })
        if names.contains(r.name.lowercased()) { var n = 2; while names.contains("\(r.name) \(n)".lowercased()) { n += 1 }; r.name = "\(r.name) \(n)" }
        list.append(r)
        return r.id
    }
    func delete(_ id: String) {
        if running == id { stop() }
        if recording == id { stopRecording(keep: false) }
        list.removeAll { $0.id == id }
    }

    // MARK: Running

    func toggle(_ id: String) { running == id ? stop() : start(id) }

    /// A controller button set to this routine: starts it, or stops it (or whichever routine is running). Mid-game,
    /// nothing modal: a routine whose warning hasn't been accepted yet says to run it once from its page.
    func toggleFromController(_ id: String) {
        if running != nil { stop(); return }
        if recording != nil { return }
        guard let r = routine(id) else {
            PadHUD.shared.show("That routine was deleted", symbol: "repeat.circle", force: true); return
        }
        guard UserDefaults.standard.bool(forKey: RoutineStore.acceptedKey) else {
            PadHUD.shared.show("Run “\(r.name)” once from Controls → Routines first", symbol: "exclamationmark.triangle", stay: 3, force: true); return
        }
        start(id)
        if running == id { PadHUD.shared.show("Starting “\(r.name)”", symbol: "play.circle", force: true) }
    }

    func start(_ id: String) {
        guard let r = routine(id), !r.steps.isEmpty else { NSSound.beep(); return }
        if running != nil { stop() }
        if recording != nil { stopRecording(keep: true) }
        guard acceptWarning() else { return }
        guard AXIsProcessTrusted() else {
            DesktopPad.shared.askForAccess()
            PadHUD.shared.show("Allow Nokcandu in Accessibility to run routines", symbol: "lock.shield", stay: 3, force: true)
            return
        }
        running = id; pass = 0
        watchStop()
        startTap()
        RoutineIndicator.shared.show()
        task = Task { @MainActor [weak self] in await self?.play(r) }
    }

    func stop() {
        guard running != nil || task != nil else { return }
        task?.cancel(); task = nil
        releaseAll()
        running = nil; countdown = nil; pass = 0; paused = false
        unwatchStop()
        if recording == nil { stopTap() }
        if recording == nil { RoutineIndicator.shared.hide() }
    }

    private func play(_ r: Routine) async {
        var left = Int(r.startDelay.rounded(.up))
        while left > 0 && !Task.isCancelled { countdown = left; await sleep(1); left -= 1 }
        countdown = nil
        let tl = r.timeline, began = CACurrentMediaTime(), limit = r.stopAfterMinutes.map { $0 * 60 }
        var n = 0
        passes: while !Task.isCancelled {
            if let p = r.passes, n >= p { break }
            if let limit, CACurrentMediaTime() - began >= limit { break }
            await waitForApp(r)
            if Task.isCancelled { return }
            n += 1; pass = n
            let start = CACurrentMediaTime()
            for e in tl.events {
                await sleep(until: start + e.at)
                if Task.isCancelled { return }
                // Its app went to the back: let go of everything and play this pass again once it's back.
                if !inItsApp(r) { releaseAll(); n -= 1; continue passes }
                perform(e.action)
            }
            await sleep(until: start + max(tl.duration, Routine.shortestPass))
            releaseAll()            // anything a pass leaves held is let go before the next
        }
        if !Task.isCancelled { stop() }
    }

    /// The routine's app is in front (always true for one that works in any app).
    private func inItsApp(_ r: Routine) -> Bool {
        let front = NSWorkspace.shared.frontmostApplication
        return r.worksIn(bundleID: front?.bundleIdentifier, path: front?.bundleURL?.path)
    }
    private func waitForApp(_ r: Routine) async {
        guard !inItsApp(r) else { return }
        releaseAll(); paused = true
        while !Task.isCancelled && !inItsApp(r) { await sleep(0.1) }
        paused = false
    }

    private func sleep(_ s: Double) async { try? await Task.sleep(for: .seconds(s), tolerance: .milliseconds(1)) }
    private func sleep(until t: Double) async {
        let d = t - CACurrentMediaTime()
        if d > 0 { await sleep(d) }
    }

    private func perform(_ a: Routine.Action) {
        let pad = DesktopPad.shared
        switch a {
        case .key(let k, let down): pad.routineKey(k, down); if down { heldKeys.insert(k) } else { heldKeys.remove(k) }
        case .mouse(let b, let down): pad.routineMouse(b, down); if down { heldMouse.insert(b) } else { heldMouse.remove(b) }
        case .move(let dx, let dy): pad.routineMove(dx, dy)
        case .moveTo(let x, let y): pad.routineMoveTo(CGPoint(x: x, y: y))
        case .scroll(let n): pad.routineWheel(n)
        case .pad(let i, let down):
            let b = Int(pe_input_named(i.rawValue))
            guard b >= 0, b < Int(PE_PAD_BUTTONS) else { return }
            pad.routinePad(button: b, down); if down { heldPad.insert(b) } else { heldPad.remove(b) }
        case .axis(let a, let v): pad.routinePad(axis: a, v); if v != 0 { movedAxes.insert(a) } else { movedAxes.remove(a) }
        case .text(let s): pad.typeText(s)
        }
    }

    private func releaseAll() {
        let pad = DesktopPad.shared
        for k in heldKeys { pad.routineKey(k, false) }
        for b in heldMouse { pad.routineMouse(b, false) }
        for b in heldPad { pad.routinePad(button: b, false) }
        for a in movedAxes { pad.routinePad(axis: a, 0) }
        heldKeys = []; heldMouse = []; heldPad = []; movedAxes = []
    }

    /// The warning, once, before the first routine ever runs (it stays on every routine's page).
    private func acceptWarning() -> Bool {
        if UserDefaults.standard.bool(forKey: RoutineStore.acceptedKey) { return true }
        NSApp.activate(ignoringOtherApps: true)
        let a = NSAlert()
        a.messageText = "Before you run a routine"
        a.informativeText = RoutineStore.warning + "\n\nEscape always stops a running routine."
        a.alertStyle = .warning
        a.addButton(withTitle: "I Understand, Run It")
        a.addButton(withTitle: "Cancel")
        guard a.runModal() == .alertFirstButtonReturn else { return false }
        UserDefaults.standard.set(true, forKey: RoutineStore.acceptedKey)
        return true
    }

    // MARK: Keys that stop and start routines

    /// Real key presses only: never a key a routine or a profile sent.
    private static func isReal(_ e: NSEvent) -> Bool { !(e.cgEvent.map { PadEventSource.isOwn($0, processID: getpid()) } ?? false) }

    private func watchStop() {
        guard stopMonitor == nil else { return }
        stopMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { e in
            guard Self.isReal(e), !e.isARepeat else { return }
            MainActor.assumeIsolated { Routines.shared.keyPressed(e.keyCode) }
        }
    }
    private func unwatchStop() { if let m = stopMonitor { NSEvent.removeMonitor(m) }; stopMonitor = nil }

    private func keyPressed(_ code: UInt16) {
        guard tap == nil else { return }       // the tap handles it
        if recording != nil { if code == 53 { stopRecording(keep: recordCountdown == nil) }; return }
        guard let id = running else { return }
        if code == 53 || Int(code) == routine(id)?.shortcut { stop() }
    }

    /// A key set to start and stop a routine works from anywhere while Nokcandu runs.
    func watchShortcuts() {
        let wanted = list.contains { $0.shortcut != nil }
        if !wanted { if let m = shortcutMonitor { NSEvent.removeMonitor(m) }; shortcutMonitor = nil; return }
        guard shortcutMonitor == nil else { return }
        shortcutMonitor = NSEvent.addGlobalMonitorForEvents(matching: .keyDown) { e in
            guard Self.isReal(e), !e.isARepeat else { return }
            let code = Int(e.keyCode)
            MainActor.assumeIsolated {
                let r = Routines.shared
                if let id = r.running { if r.routine(id)?.shortcut == code { r.stop() }; return }
                let front = NSWorkspace.shared.frontmostApplication
                if r.recording == nil, let hit = r.list.first(where: { $0.shortcut == code && $0.worksIn(bundleID: front?.bundleIdentifier, path: front?.bundleURL?.path) }) { r.start(hit.id) }
            }
        }
    }

    // MARK: Recording

    /// While recording: what Nokcandu itself sends (a remapped controller's keys, mouse and buttons) is recorded
    /// where it's sent, since the event monitors leave Nokcandu's own events out. Read on every output, so a plain flag.
    nonisolated(unsafe) static var capturingOutputs = false
    private var triggersHeld: Set<Int> = []
    private var recorded: [Routine.Recorded] = []
    private var recordStart = 0.0
    private var heldModifiers = Set<UInt16>()
    private var scrollRest = 0.0
    private var recordAppend = false
    private var recordTask: Task<Void, Never>?

    /// Records keys, mouse buttons, movement and scrolling in other apps (the game), after the routine's start delay.
    /// Escape finishes. `append`: added after the steps it has, else in place of them.
    func record(into id: String, append: Bool) {
        guard let r = routine(id) else { return }
        if running != nil { stop() }
        if recording != nil { stopRecording(keep: false) }
        guard AXIsProcessTrusted() else {
            DesktopPad.shared.askForAccess()
            PadHUD.shared.show("Allow Nokcandu in Accessibility to record", symbol: "lock.shield", stay: 3, force: true)
            return
        }
        recording = id; recordAppend = append; recorded = []; heldModifiers = []; scrollRest = 0
        watchStop()
        RoutineIndicator.shared.show()
        recordTask = Task { @MainActor [weak self] in
            guard let self else { return }
            var left = Int(max(1, r.startDelay).rounded(.up))
            while left > 0 && !Task.isCancelled { self.recordCountdown = left; await self.sleep(1); left -= 1 }
            guard !Task.isCancelled else { return }
            self.recordCountdown = nil
            self.recordStart = CACurrentMediaTime()
            Self.capturingOutputs = true
            self.startTap()
        }
    }

    // MARK: The recording tap

    private var tap: CFMachPort?, tapSource: CFRunLoopSource?
    private var moveRest = (x: 0.0, y: 0.0)
    /// Where the pointer was when recording started (screen points, top left of the main display).
    private var recordPointer: CGPoint?

    /// A listen-only event tap: sees every key, click, movement and scroll on its way to any app, changing nothing.
    /// (Event monitors missed the trackpad's movement and clicks.) Needs the Accessibility permission checked above.
    private func startTap() {
        guard tap == nil else { if recording != nil { moveRest = (0, 0); recordPointer = CGEvent(source: nil)?.location }; return }
        let types: [CGEventType] = [.keyDown, .keyUp, .flagsChanged, .leftMouseDown, .leftMouseUp, .rightMouseDown, .rightMouseUp,
                                    .otherMouseDown, .otherMouseUp, .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged, .scrollWheel]
        let mask = types.reduce(CGEventMask(0)) { $0 | (CGEventMask(1) << CGEventMask($1.rawValue)) }
        guard let port = CGEvent.tapCreate(tap: .cgSessionEventTap, place: .headInsertEventTap, options: .listenOnly, eventsOfInterest: mask,
                                           callback: { _, type, event, _ in
                                               MainActor.assumeIsolated { Routines.shared.tapped(type, event) }
                                               return Unmanaged.passUnretained(event)
                                           }, userInfo: nil) else {
            // Running still stops with Escape through the event monitor; recording needs the tap.
            if recording != nil {
                PadHUD.shared.show("Recording needs Nokcandu allowed in Accessibility and Input Monitoring", symbol: "lock.shield", stay: 4, force: true)
                stopRecording(keep: false)
            }
            return
        }
        let src = CFMachPortCreateRunLoopSource(nil, port, 0)
        CFRunLoopAddSource(CFRunLoopGetMain(), src, .commonModes)
        CGEvent.tapEnable(tap: port, enable: true)
        tap = port; tapSource = src; moveRest = (0, 0)
        recordPointer = CGEvent(source: nil)?.location
        // Recording over a stream: its host's pointer starts where the Mac's is, a spot playback can return to.
        if recording != nil, let p = recordPointer { DesktopPad.shared.alignStreamPointer(p) }
    }
    private func stopTap() {
        if let port = tap { CGEvent.tapEnable(tap: port, enable: false) }
        if let src = tapSource { CFRunLoopRemoveSource(CFRunLoopGetMain(), src, .commonModes) }
        tap = nil; tapSource = nil
    }

    private func tapped(_ type: CGEventType, _ e: CGEvent) {
        if type == .tapDisabledByTimeout || type == .tapDisabledByUserInput { if let port = tap { CGEvent.tapEnable(tap: port, enable: true) }; return }
        // What Nokcandu sends (a routine's or a profile's output) never stops anything, and a profile's output is
        // recorded where it's sent (recordOutput), not twice here.
        if PadEventSource.isOwn(e, processID: getpid()) { return }
        let key = Int(e.getIntegerValueField(.keyboardEventKeycode))
        // Escape stops a running routine or finishes recording, wherever the keyboard is (Nokcandu itself too).
        if type == .keyDown, e.getIntegerValueField(.keyboardEventAutorepeat) == 0 {
            if key == 53 {
                if recording != nil { stopRecording(keep: recordCountdown == nil) } else if running != nil { stop() }
                return
            }
            if let id = running, routine(id)?.shortcut == key { stop(); return }
        }
        guard recording != nil, recordCountdown == nil else { return }
        let t = CACurrentMediaTime() - recordStart
        func add(_ a: Routine.Action) { if recorded.count < 20_000 { recorded.append(.init(at: t, action: a)) } }
        // Clicks on the recording bar aren't part of the routine.
        // Only the recording bar itself (its Finish button): clicks on Nokcandu's own windows and menus are part of
        // the routine like any other app's.
        func onOwnWindow() -> Bool { RoutineIndicator.shared.contains(NSEvent.mouseLocation) }
        let button = Int(e.getIntegerValueField(.mouseEventButtonNumber))
        switch type {
        case .keyDown: if e.getIntegerValueField(.keyboardEventAutorepeat) == 0 { add(.key(key, true)) }
        case .keyUp: if key != 53 { add(.key(key, false)) }
        case .flagsChanged:
            let code = UInt16(key), down = !heldModifiers.contains(code)
            if down { heldModifiers.insert(code) } else { heldModifiers.remove(code) }
            add(.key(key, down))
        case .leftMouseDown, .rightMouseDown, .otherMouseDown:
            if !onOwnWindow() { add(.mouse(min(4, max(0, button)), true)) }
        case .leftMouseUp, .rightMouseUp, .otherMouseUp:
            // Only a button the recording saw go down (one pressed on Nokcandu's window stays out).
            let b = min(4, max(0, button))
            if recorded.contains(where: { $0.action == .mouse(b, true) }) { add(.mouse(b, false)) }
        case .mouseMoved, .leftMouseDragged, .rightMouseDragged, .otherMouseDragged:
            // Trackpads move in fractions of a pixel: kept until they add up to whole ones.
            moveRest.x += e.getDoubleValueField(.mouseEventDeltaX); moveRest.y += e.getDoubleValueField(.mouseEventDeltaY)
            let dx = Int(moveRest.x.rounded(.towardZero)), dy = Int(moveRest.y.rounded(.towardZero))
            if dx != 0 || dy != 0 { moveRest.x -= Double(dx); moveRest.y -= Double(dy); add(.move(dx, dy)) }
        case .scrollWheel:
            let continuous = e.getIntegerValueField(.scrollWheelEventIsContinuous) != 0
            scrollRest += continuous ? e.getDoubleValueField(.scrollWheelEventPointDeltaAxis1) / 10 : Double(e.getIntegerValueField(.scrollWheelEventDeltaAxis1))
            let n = Int(scrollRest.rounded(.towardZero))
            if n != 0 { scrollRest -= Double(n); add(.scroll(n)) }
        default: break
        }
    }

    /// Something Nokcandu sent while recording: keys, mouse and controller buttons from a profile. Triggers count as
    /// pressed past half way; stick movement isn't recorded.
    func recordOutput(_ a: Routine.Action) {
        guard recording != nil, recordCountdown == nil, recorded.count < 20_000 else { return }
        let t = CACurrentMediaTime() - recordStart
        switch a {
        case .axis(let ax, let v):
            guard ax == 4 || ax == 5 else { return }
            let down = triggersHeld.contains(ax) ? v > 13000 : v > 16384
            guard down != triggersHeld.contains(ax) else { return }
            if down { triggersHeld.insert(ax) } else { triggersHeld.remove(ax) }
            recorded.append(.init(at: t, action: .pad(ax == 4 ? .lt : .rt, down)))
        case .text: return
        default: recorded.append(.init(at: t, action: a))
        }
    }

    /// Finishes recording; `keep`: the recorded steps go into the routine.
    func stopRecording(keep: Bool) {
        guard let id = recording else { return }
        recordTask?.cancel(); recordTask = nil
        if running == nil { stopTap() }
        Self.capturingOutputs = false; triggersHeld = []
        // Anything still held when recording stopped is let go at the end.
        let end = CACurrentMediaTime() - recordStart
        var open = Set<Int>()
        for r in recorded { if case .key(let k, let d) = r.action { if d { open.insert(k) } else { open.remove(k) } } }
        var all = recorded + open.map { Routine.Recorded(at: end, action: .key($0, false)) }
        // Where the pointer was when recording started, so each pass starts from the same spot (when any mouse
        // action was recorded).
        if let start = recordPointer, all.contains(where: { if case .move = $0.action { return true }; if case .mouse = $0.action { return true }; if case .scroll = $0.action { return true }; return false }) {
            all.insert(.init(at: 0, action: .moveTo(start.x, start.y)), at: 0)
        }
        let steps = Routine.steps(from: all)
        if keep, recordCountdown == nil, !steps.isEmpty, let i = list.firstIndex(where: { $0.id == id }) {
            list[i].steps = Array(((recordAppend ? list[i].steps : []) + steps).prefix(Routine.maxSteps))
            PadHUD.shared.show("Recorded \(steps.count) step\(steps.count == 1 ? "" : "s")", symbol: "record.circle", force: true)
        }
        recording = nil; recordCountdown = nil; recorded = []
        unwatchStop()
        if running == nil { RoutineIndicator.shared.hide() }
    }
}

// MARK: - On screen while running

/// A small bar at the top of the screen while a routine runs or records: what it's doing, and a Stop button. It
/// never takes focus from the game; clicking Stop doesn't bring Nokcandu forward.
@MainActor
final class RoutineIndicator {
    static let shared = RoutineIndicator()
    private var panel: NSPanel?

    func show() {
        if panel == nil {
            let p = NSPanel(contentRect: NSRect(x: 0, y: 0, width: 420, height: 44), styleMask: [.borderless, .nonactivatingPanel], backing: .buffered, defer: true)
            p.isFloatingPanel = true
            p.level = .screenSaver
            p.collectionBehavior = [.canJoinAllSpaces, .fullScreenAuxiliary, .stationary, .ignoresCycle]
            p.backgroundColor = .clear; p.isOpaque = false; p.hasShadow = true; p.hidesOnDeactivate = false
            p.becomesKeyOnlyIfNeeded = true
            p.contentView = NSHostingView(rootView: RoutineIndicatorView())
            panel = p
        }
        guard let p = panel, let s = NSScreen.main else { return }
        let f = s.visibleFrame
        p.setFrame(NSRect(x: f.midX - 210, y: f.maxY - 56, width: 420, height: 44), display: true)
        p.orderFrontRegardless()
    }
    func hide() { panel?.orderOut(nil) }
    /// Whether a screen point is on the bar while it's showing.
    func contains(_ p: NSPoint) -> Bool { panel.map { $0.isVisible && $0.frame.contains(p) } ?? false }
}

private struct RoutineIndicatorView: View {
    @ObservedObject var routines = Routines.shared
    var body: some View {
        HStack(spacing: 10) {
            Image(systemName: routines.recording != nil ? "record.circle.fill" : "play.circle.fill")
                .foregroundStyle(routines.recording != nil ? .red : .green).font(.title3)
            Text(status).font(.callout.weight(.medium)).lineLimit(1)
            Spacer(minLength: 4)
            Text("esc").font(.caption.monospaced()).padding(.horizontal, 5).padding(.vertical, 1)
                .overlay(RoundedRectangle(cornerRadius: 4).stroke(.secondary.opacity(0.6)))
            Button(routines.recording != nil ? "Finish" : "Stop") {
                if routines.recording != nil { routines.stopRecording(keep: true) } else { routines.stop() }
            }
            .controlSize(.small)
        }
        .padding(.horizontal, 14).frame(width: 420, height: 44)
        .background(.regularMaterial, in: Capsule())
        .overlay(Capsule().stroke(Color(nsColor: .separatorColor)))
    }
    var status: String {
        if let id = routines.recording {
            let name = routines.routine(id)?.name ?? "Routine"
            return routines.recordCountdown.map { "Recording \(name) in \($0)…" } ?? "Recording \(name)"
        }
        let name = routines.running.flatMap { routines.routine($0)?.name } ?? "Routine"
        if let c = routines.countdown { return "\(name) starts in \(c)…" }
        if routines.paused { return "\(name) paused · waiting for \(routines.running.flatMap { routines.routine($0)?.appName } ?? "its app")" }
        return "\(name) · pass \(routines.pass)"
    }
}
