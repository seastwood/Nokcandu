import AppKit
import UserNotifications
import NokcanduCore

/// Mac notifications for things that happen while Nokcandu is in the background (a controller low on battery).
/// While Nokcandu is in front, its own banner and Recent Activity are enough, so nothing is posted.
@MainActor
final class Notifier: NSObject, UNUserNotificationCenterDelegate {
    static let shared = Notifier()
    private var asked = false

    static var enabled: Bool {
        get { UserDefaults.standard.object(forKey: "macNotifications") as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: "macNotifications") }
    }

    func start() {
        UNUserNotificationCenter.current().delegate = self
    }

    static func post(title: String, body: String) {
        guard enabled, NSApp?.isActive != true else { return }
        if DesktopPad.shared.playing && PadNotificationPreferences.holdWhilePlaying() {
            shared.held.hold(Note(title: title, body: body)); return
        }
        shared.post(title: title, body: body)
    }

    struct Note: Equatable { let title: String, body: String }
    private var held = HeldNotifications<Note>()
    /// The game or stream left the front: what waited is posted now (or dropped, with Nokcandu in front, whose own
    /// banner and Recent Activity have it).
    func playingEnded() {
        let notes = held.release()
        guard Self.enabled, NSApp?.isActive != true else { return }
        for n in notes { post(title: n.title, body: n.body) }
    }

    private func post(title: String, body: String) {
        let center = UNUserNotificationCenter.current()
        let send = {
            let content = UNMutableNotificationContent()
            content.title = title; content.body = body
            center.add(UNNotificationRequest(identifier: UUID().uuidString, content: content, trigger: nil))
        }
        if asked { send(); return }
        asked = true
        center.requestAuthorization(options: [.alert, .sound]) { granted, _ in if granted { send() } }
    }

    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, didReceive response: UNNotificationResponse,
                                            withCompletionHandler completionHandler: @escaping () -> Void) {
        Task { @MainActor in
            NSApp.activate(ignoringOtherApps: true)
            completionHandler()
        }
    }
    nonisolated func userNotificationCenter(_ center: UNUserNotificationCenter, willPresent notification: UNNotification,
                                            withCompletionHandler completionHandler: @escaping (UNNotificationPresentationOptions) -> Void) {
        completionHandler([.banner])
    }
}
