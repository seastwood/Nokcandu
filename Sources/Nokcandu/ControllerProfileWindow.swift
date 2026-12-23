import SwiftUI
import NokcanduCore

extension Notification.Name {
    static let padProfilesChanged = Notification.Name("nokcandu.padProfilesChanged")
    /// The sidebar's profile folders changed (only how profiles are sorted).
    static let padProfileFoldersChanged = Notification.Name("nokcandu.padProfileFoldersChanged")
}

/// Which profile a Controller Profile window edits. `gameID` is always empty now; it stays so windows saved by
/// earlier versions still restore.
struct PadEditorTarget: Codable, Hashable { var gameID: String = ""; var profileID: String? }

/// The Controller Profile window: finds the profile and saves every change.
struct ControllerProfileWindow: View {
    @EnvironmentObject var model: AppModel
    let target: PadEditorTarget

    var body: some View {
        if let id = target.profileID, let p = PadProfiles.profiles().first(where: { $0.id == id }) {
            ControllerProfileEditor(profile: p, all: PadProfiles.profiles()) { new in
                do {
                    try PadProfiles.store(new)
                    NotificationCenter.default.post(name: .padProfilesChanged, object: nil)
                } catch { model.fail(error) }
            }
            .navigationTitle(p.name)
        } else {
            ContentUnavailableView("Profile not found", systemImage: "gamecontroller", description: Text("It may have been deleted."))
                .frame(width: 420, height: 300)
        }
    }
}
