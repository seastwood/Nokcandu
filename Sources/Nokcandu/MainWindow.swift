import SwiftUI
import AppKit

/// The main window and the Dock icon. Closing the window never quits: controller profiles, routines and streams
/// keep running. The Dock icon, opening the app again from Spotlight or Finder, and the menu bar's Open command
/// all bring the window back. With the menu bar menu on, the Dock icon is shown only while a window is open.
@MainActor enum MainWindow {
    static let id = "library"
    /// SwiftUI's action that opens the main window. Taken from a view that is on screen at launch (the window, or
    /// the menu bar icon) and kept, because it still works after that view has gone.
    private static var openAction: OpenWindowAction?
    private static var observers: [NSObjectProtocol] = []
    private static var menuBarOn = MenuBarSetting.on

    static func remember(_ action: OpenWindowAction) { openAction = action }

    static func isMain(_ w: NSWindow) -> Bool {
        w.identifier?.rawValue.hasPrefix(id + "-") == true || w.title == "Nokcandu"
    }

    /// A window the person works in: shown or in the Dock. Menu bar items, menus and floating notes don't count.
    static func counts(_ w: NSWindow) -> Bool {
        (w.isVisible || w.isMiniaturized) && w.canBecomeMain && !(w is NSPanel)
    }

    /// Brings the main window to the front, opening a new one if it was closed. False when it couldn't be opened
    /// because SwiftUI's action was never handed over.
    @discardableResult static func show() -> Bool {
        NSApp.setActivationPolicy(.regular)
        if NSApp.isHidden { NSApp.unhide(nil) }
        NSApp.activate(ignoringOtherApps: true)
        if let w = NSApp.windows.first(where: { isMain($0) && ($0.isVisible || $0.isMiniaturized) }) {
            if w.isMiniaturized { w.deminiaturize(nil) }
            w.makeKeyAndOrderFront(nil)
        } else if let openAction {
            openAction(id: id)
        } else {
            return false
        }
        return true
    }

    /// The Dock icon or opening the app again: when no window is on screen (all closed, or only minimized), the
    /// main window comes back. Otherwise the app comes to the front as it is, like other Mac apps. Returns whether
    /// AppKit should still do its own handling (only when the main window couldn't be opened here).
    static func reopen() -> Bool {
        if NSApp.isHidden { NSApp.unhide(nil) }
        if NSApp.windows.contains(where: { counts($0) && $0.isVisible }) {
            NSApp.setActivationPolicy(.regular)
            NSApp.activate(ignoringOtherApps: true)
            return false
        }
        return !show()
    }

    /// Keeps the Dock icon in step with the windows and the menu bar setting.
    static func startDockTracking() {
        guard observers.isEmpty else { return }
        let center = NotificationCenter.default
        // Only ever adds the Dock icon: SwiftUI may not have put a new window on screen yet when the app becomes
        // active, and taking the icon away then would make it flicker. Occlusion changes catch windows that are
        // ordered front without becoming key.
        for name in [NSWindow.didBecomeKeyNotification, NSWindow.didBecomeMainNotification,
                     NSWindow.didChangeOcclusionStateNotification, NSApplication.didBecomeActiveNotification] {
            observers.append(center.addObserver(forName: name, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { updateDock(removing: false) }
            })
        }
        // The icon goes only when a window closes or the menu bar menu is turned on.
        observers.append(center.addObserver(forName: NSWindow.willCloseNotification, object: nil, queue: .main) { note in
            let closing = note.object as? NSWindow
            MainActor.assumeIsolated {
                updateDock(closing: closing)
                // Closing can also end a sheet or a window behind it: look again once AppKit is done.
                DispatchQueue.main.async { updateDock() }
            }
        })
        observers.append(center.addObserver(forName: UserDefaults.didChangeNotification, object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                guard MenuBarSetting.on != menuBarOn else { return }
                menuBarOn = MenuBarSetting.on
                updateDock()
            }
        })
    }

    /// In the Dock while a window is open, and always when there is no menu bar menu to come back from.
    static func updateDock(closing: NSWindow? = nil, removing: Bool = true) {
        let open = NSApp.windows.contains { $0 !== closing && counts($0) }
        let policy: NSApplication.ActivationPolicy = open || !MenuBarSetting.on ? .regular : .accessory
        if policy == .accessory && !removing { return }
        if NSApp.activationPolicy() != policy { NSApp.setActivationPolicy(policy) }
    }
}
