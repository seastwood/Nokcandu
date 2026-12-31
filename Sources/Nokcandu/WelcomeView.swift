import SwiftUI
import NokcanduCore
import NokcanduAddonKit

/// First run: the remapper is on; Streams is an optional addon that can be turned on here or in Settings › Addons.
struct WelcomeView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss
    @State private var selectedFeatures = AppFeatures.current

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Welcome to Nokcandu").font(.title2.bold())
                    Text("Nokcandu is a controller remapper. Streams is an optional addon: turn it on here if you play from a gaming PC or a PlayStation, or anytime later in Settings › Addons.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            FeatureChoices(selection: $selectedFeatures, features: [.streams])
            Text("Turning Streams off keeps its saved profiles, paired PCs and settings.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            HStack {
                Spacer()
                Button("Continue") {
                    model.finishFeatureWelcome(selectedFeatures)
                    if let feature = selectedFeatures.visible.first { model.sidebarTab = feature }
                    dismiss()
                }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 560)
        .onDisappear { model.finishFeatureWelcome(model.features) }
    }
}

/// The same choices on first run and in General settings.
struct FeatureChoices: View {
    @Binding var selection: AppFeatures
    var features: [AppFeature] = AppFeature.allCases
    var body: some View {
        ForEach(features) { feature in
            Toggle(isOn: Binding(get: { selection.contains(feature) }, set: { on in
                var next = selection
                if on { next.enabled.insert(feature) } else { next.enabled.remove(feature) }
                selection = next
            })) {
                HStack(alignment: .top, spacing: 10) {
                    Image(systemName: feature.symbol).frame(width: 24).foregroundStyle(.tint)
                    VStack(alignment: .leading, spacing: 2) {
                        Text(feature.title).font(.body.weight(.semibold))
                        Text(feature.detail).font(.caption).foregroundStyle(.secondary)
                            .fixedSize(horizontal: false, vertical: true)
                    }.frame(maxWidth: .infinity, alignment: .leading)
                }.frame(maxWidth: .infinity, alignment: .leading)
            }.toggleStyle(.switch).padding(.vertical, 5)
        }
    }
}

/// Once, after updating from 0.16 or earlier with Windows games: they moved to Nokcandu-Launcher, and nothing of theirs
/// was changed.
struct GamesMovedView: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) var dismiss

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            HStack(spacing: 14) {
                Image(nsImage: NSApp.applicationIconImage).resizable().frame(width: 56, height: 56)
                VStack(alignment: .leading, spacing: 2) {
                    Text("Windows games moved to Nokcandu-Launcher").font(.title2.bold())
                    Text("Nokcandu is now a controller remapper and streaming client.")
                        .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
            }
            VStack(alignment: .leading, spacing: 8) {
                point("checkmark.shield", "Nothing was removed or changed: your game apps, saves, Windows environments and engines are where they were.")
                point("play.circle", "Your games still open from Finder, Launchpad or the Dock, as Mac apps.")
                point("square.stack.3d.up", "Installing, updating, fixing and moving Windows games is now done in Nokcandu-Launcher, a separate app.")
                point("gamecontroller", "Your controller profiles and streams are unchanged. Profiles still work in Nokcandu-Launcher games, either as each app's profile or used everywhere.")
            }
            HStack {
                Button("What Changed") { NSWorkspace.shared.open(GamesMovedNotice.guideURL) }
                Button("Get Nokcandu-Launcher") { NSWorkspace.shared.open(GamesMovedNotice.launcherURL) }
                Spacer()
                Button("OK") { dismiss() }.keyboardShortcut(.defaultAction).buttonStyle(.borderedProminent)
            }
        }
        .padding(24)
        .frame(width: 560)
        .onDisappear { GamesMovedNotice.markShown(defaults: .standard) }
    }

    func point(_ symbol: String, _ text: String) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Image(systemName: symbol).frame(width: 22).foregroundStyle(.tint)
            Text(text).fixedSize(horizontal: false, vertical: true)
        }
    }
}
