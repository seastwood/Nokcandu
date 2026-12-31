import SwiftUI
import UniformTypeIdentifiers
import NokcanduCore

/// Dropping files on Nokcandu's window imports them: controller profiles or routines.
enum DropToAdd {
    enum Kind: Equatable {
        case controllerProfiles([URL])     // profile files (.nokpad.json), a zip of them, or a folder of them
        case routines([URL])               // routine files (.nokroutine.json)
        case unknown(String)
    }

    static func classify(_ urls: [URL]) -> Kind {
        guard !urls.isEmpty else { return .unknown("Nothing to add.") }
        if urls.allSatisfy(RoutineFiles.isRoutineFile) { return .routines(urls) }
        if urls.allSatisfy(holdsControllerProfiles) { return .controllerProfiles(urls) }
        return .unknown("Drop controller profiles (their files or a zip of them) or routine files. Windows games moved to Nokcandu-Launcher.")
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
}
