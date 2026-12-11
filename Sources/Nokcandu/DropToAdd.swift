import SwiftUI
import UniformTypeIdentifiers
import NokcanduCore

/// Dropping things on the library window adds them: a setup program, disc images, a game folder, or games made
/// with Nokcandu (or a folder of them).
enum DropToAdd {
    enum Kind: Equatable {
        case installer(URL)
        case discs([URL])
        case gameFolder(URL)
        case folderOfGames(URL)            // a folder holding several game folders
        case nokcanduGames([URL])          // folders holding Nokcandu game apps
        case controllerProfiles([URL])     // profile files (.nokpad.json), a zip of them, or a folder of them
        case routines([URL])               // routine files (.nokroutine.json)
        case unknown(String)
    }

    static let discTypes = Set(Discs.imageTypes.map { $0.lowercased() })

    static func classify(_ urls: [URL]) -> Kind {
        let fm = FileManager.default
        guard !urls.isEmpty else { return .unknown("Nothing to add.") }
        let ext = Set(urls.map { $0.pathExtension.lowercased() })
        if urls.allSatisfy(RoutineFiles.isRoutineFile) { return .routines(urls) }
        if urls.allSatisfy(holdsControllerProfiles) { return .controllerProfiles(urls) }
        if ext.isSubset(of: discTypes) { return .discs(Discs.sorted(urls)) }
        if urls.count == 1, ["exe", "msi"].contains(urls[0].pathExtension.lowercased()) { return .installer(urls[0]) }
        if urls.allSatisfy({ $0.pathExtension == "app" && GameLibrary.inspect($0) != nil }) {
            return .nokcanduGames(Array(Set(urls.map { $0.deletingLastPathComponent() })))
        }
        if urls.count == 1, fm.isDirectory(urls[0]) {
            let found = LibraryDiscovery.folders(in: urls[0], depth: 3, known: [])
            if !found.isEmpty { return .nokcanduGames(found.map(\.folder)) }
            if !FolderOfGames.hasOwnProgram(urls[0]), FolderOfGames.scan(urls[0]).count > 1 { return .folderOfGames(urls[0]) }
            return .gameFolder(urls[0])
        }
        return .unknown("Drop a setup program (.exe or .msi), disc images, a game folder, games made with Nokcandu, controller profiles (their files or a zip of them), or routine files.")
    }
    /// A controller profile file, a zip with profile files in it, or a folder with them directly in it.
    static func holdsControllerProfiles(_ u: URL) -> Bool {
        let name = u.lastPathComponent.lowercased()
        if FileManager.default.isDirectory(u) { return PadProfiles.folderHasProfiles(u) }
        if name.hasSuffix(PadProfiles.fileSuffix) { return true }
        if u.pathExtension.lowercased() == "zip" { return PadProfiles.archiveHasProfiles(u) }
        if u.pathExtension.lowercased() == "json", let size = (try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size <= 16 << 20,
           let text = try? String(contentsOf: u, encoding: .utf8) { return PadProfiles.isProfileText(text) }
        return false
    }

    /// A name for the new game from what was dropped ("setup.exe" in "Age of Empires II" → "Age of Empires II").
    static func name(for u: URL) -> String {
        var base = u.deletingPathExtension().lastPathComponent
        let generic = ["setup", "install", "installer", "autorun", "launcher", "start", "game"]
        if generic.contains(base.lowercased()) { base = u.deletingLastPathComponent().lastPathComponent }
        base = base.replacingOccurrences(of: #"(?i)[ _-]*(disc|disk|cd|dvd)[ _-]*\d+$"#, with: "", options: .regularExpression)
        return base.replacingOccurrences(of: "_", with: " ").trimmingCharacters(in: .whitespaces)
    }
}

/// After dropping a game folder: where it is, or a copy where you choose.
struct DropFolderSheet: View {
    @EnvironmentObject var model: AppModel
    @Environment(\.dismiss) private var dismiss
    let folder: URL
    @State private var name = ""
    @State private var copy = false
    @State private var copyTo: URL?

    var body: some View {
        VStack(alignment: .leading, spacing: 12) {
            Text("Add \(folder.lastPathComponent)").font(.title2.bold())
            TextField("Game name", text: $name).textFieldStyle(.roundedBorder)
            Picker("Game files", selection: $copy) {
                Text("Use it where it is").tag(false)
                Text("Copy it").tag(true)
            }.pickerStyle(.radioGroup)
            if copy {
                CopyDestinationPicker(destination: $copyTo, source: folder)
            } else {
                Text("Nothing is copied. Nokcandu keeps this folder unchanged and tells you if the game changes files in it.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button("Add Game") {
                    model.installer.startCustom(name: name, source: .folder, library: model.games, inputs: [
                        "folderPath": folder.path, "folderMode": copy ? "copy" : "existing", "copyDestination": copy ? (copyTo?.path ?? "") : "",
                    ])
                    model.showInstaller = true
                    dismiss()
                }
                .keyboardShortcut(.defaultAction).disabled(name.trimmingCharacters(in: .whitespaces).isEmpty)
            }
        }
        .padding(22).frame(width: 520)
        .onAppear { name = DropToAdd.name(for: folder) }
    }
}
