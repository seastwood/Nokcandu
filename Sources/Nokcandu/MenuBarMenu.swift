import SwiftUI
import NokcanduCore

/// The menu bar menu: streams, controller profiles, routines and the way back to Nokcandu's window.
struct MenuBarMenu: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.openWindow) private var openWindow

    var body: some View {
        StreamMenuBarSection()
        Divider()
        if model.remappingEnabled { DesktopPadMenu(); RoutinesMenu() }
        Divider()
        Button("Open Nokcandu") { show() }.keyboardShortcut("o")
        Divider()
        Button("Quit Nokcandu") { NSApp.terminate(nil) }.keyboardShortcut("q")
    }

    func show() {
        NSApp.activate(ignoringOtherApps: true)
        if !NSApp.windows.contains(where: { $0.isVisible && $0.title == "Nokcandu" }) { openWindow(id: "library") }
    }
}

enum MenuBarSetting {
    static let key = "menuBarMenu"
    static var on: Bool { UserDefaults.standard.object(forKey: key) as? Bool ?? true }
}


/// Menu bar: the controller on the Mac, on or off, and which profile.
struct DesktopPadMenu: View {
    @ObservedObject var pad = DesktopPad.shared
    var body: some View {
        Toggle("Controller Profiles", isOn: $pad.enabled)
        Menu(pad.everywhereID.flatMap { id in PadProfiles.profiles().first { $0.id == id }?.name }.map { "Everywhere: \($0)" } ?? "Use a Profile Everywhere") {
            ForEach(PadProfiles.profiles()) { p in
                Toggle(p.name, isOn: Binding(get: { pad.everywhereID == p.id }, set: { pad.everywhereID = $0 ? p.id : nil; if $0 { pad.enabled = true } }))
            }
            if pad.everywhereID != nil { Divider(); Button("Stop") { pad.everywhereID = nil } }
        }
        Toggle("Controller on the Mac", isOn: $pad.on).disabled(!pad.enabled)
        if pad.on && pad.enabled {
            Text(pad.status)
            Menu("Mac Profile") {
                ForEach(PadProfiles.profiles()) { p in
                    Toggle(p.name, isOn: Binding(get: { pad.profileID == p.id }, set: { if $0 { pad.profileID = p.id } }))
                }
            }
        }
    }
}
