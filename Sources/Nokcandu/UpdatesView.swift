import SwiftUI
import AppKit
import NokcanduCore

/// Keeps Nokcandu current: checks GitHub Releases, installs a new version (checked against GitHub's checksum and the
/// running app's signer) and can go back to an earlier one.
struct UpdatesView: View {
    @EnvironmentObject var model: AppModel
    /// Shown as a Settings tab (no title or Done button).
    var embedded = false
    @Environment(\.dismiss) var dismiss
    @State private var checking = false
    @State private var busy: String?          // what's running now
    @State private var log: [String] = []

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                VStack(alignment: .leading, spacing: 2) {
                    if !embedded { Text("Updates").font(.title2.bold()) }
                    Text((UserDefaults.standard.object(forKey: "lastAppUpdateCheck") as? Date).map { "Checked \($0.formatted(.relative(presentation: .named)))" } ?? "Not checked yet")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
                if checking { ProgressView().controlSize(.small) }
                Button("Check Now") { Task { checking = true; await model.checkForUpdates(); checking = false } }.disabled(checking)
                if !embedded { Button("Done") { dismiss() }.keyboardShortcut(.defaultAction) }
            }
            .padding(embedded ? 14 : 20)
            Divider()
            ScrollView {
                VStack(alignment: .leading, spacing: 20) {
                    appSection
                    if !model.updatePreferences.ignored.isEmpty {
                        HStack {
                            Text("Ignored versions remain available here. Newer versions notify you again.").font(.caption).foregroundStyle(.secondary)
                            Spacer()
                            Button("Restore Ignored Notifications") { model.restoreUpdateNotices() }
                        }
                    }
                    if !log.isEmpty {
                        Text(log.suffix(10).joined(separator: "\n")).font(.caption.monospaced()).foregroundStyle(.secondary)
                            .textSelection(.enabled).frame(maxWidth: .infinity, alignment: .leading)
                    }
                }
                .padding(20)
            }
        }
        .frame(width: 720, height: 640)
        .task { if UserDefaults.standard.object(forKey: "lastAppUpdateCheck") == nil { checking = true; await model.checkForUpdates(quiet: true); checking = false } }
    }

    // MARK: Nokcandu itself

    var appSection: some View {
        GroupBox {
            VStack(alignment: .leading, spacing: 8) {
                if let r = model.appUpdate {
                    HStack(alignment: .firstTextBaseline) {
                        VStack(alignment: .leading, spacing: 2) {
                            Text("Nokcandu \(r.version) is available").font(.body.bold())
                            Text("You have \(AppUpdate.currentVersion).").font(.caption).foregroundStyle(.secondary)
                        }
                        Spacer()
                        if busy == "app" { ProgressView().controlSize(.small) }
                        Button("Release Notes") { NSWorkspace.shared.open(r.page) }.buttonStyle(.link)
                        Button("Update & Restart") { updateApp(r) }.buttonStyle(.borderedProminent).disabled(busy != nil)
                    }
                    UpdateNoticeControl(notice: .app(r))
                    if !r.notes.isEmpty {
                        Text(r.notes).font(.caption).foregroundStyle(.secondary).lineLimit(8).textSelection(.enabled)
                    }
                } else {
                    Text("Nokcandu \(AppUpdate.currentVersion) — up to date.").foregroundStyle(.secondary)
                }
                Text("Updates come from github.com/\(AppUpdate.repo) and are checked against GitHub's published checksum before installing. The current app is saved for recovery before replacement. Your profiles and settings stay in place.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                AppRollbackSection()
            }
            .padding(6).frame(maxWidth: .infinity, alignment: .leading)
        } label: { Label("Nokcandu", systemImage: "app.badge") .font(.headline) }
    }

    func updateApp(_ r: AppUpdate.Release) {
        busy = "app"
        Task {
            do { try await AppUpdate.install(r, log: logger(), quit: { Task { @MainActor in NSApp.terminate(nil) } }) }
            catch { model.fail(error); busy = nil }
        }
    }

    func logger() -> @Sendable (String) -> Void { { line in Task { @MainActor in log.append(line) } } }
}

/// Dismissing a badge never installs a release or removes its Update button.
struct UpdateNoticeControl: View {
    @EnvironmentObject var model: AppModel
    let notice: UpdateNotice
    var body: some View {
        let ignored = model.updatePreferences.contains(notice)
        HStack(spacing: 8) {
            if ignored { Text("Notification ignored for this version").foregroundStyle(.secondary) }
            Button(ignored ? "Notify Again" : "Ignore This Version") { model.ignoreUpdate(notice, !ignored) }
                .buttonStyle(.link)
        }.font(.caption)
    }
}
