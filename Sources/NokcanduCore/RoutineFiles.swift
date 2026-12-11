// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// Routines as files, to back them up or share them: one `.nokroutine.json` holding one routine or several.
/// Reading is strict about size and shape and lenient about each value (decoding clamps them, see `Routine`);
/// what a routine would type or press is shown before it's added (`reviewNotes`).
public enum RoutineFiles {
    public static let fileSuffix = ".nokroutine.json"
    public static let allFileName = "Routines.nokroutine.json"
    /// Larger files aren't read (a routine at its limits is well under this).
    public static let maxFileSize = 32 << 20
    public static let formatVersion = 1

    struct File: Codable {
        var nokroutine: Int
        var routines: [Routine]
    }

    public struct ReadError: LocalizedError {
        public let message: String
        public var errorDescription: String? { message }
    }

    /// The file's contents for these routines.
    public static func data(_ list: [Routine]) throws -> Data {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        return try enc.encode(File(nokroutine: formatVersion, routines: list.map { $0.sanitized() }))
    }

    /// The name a single routine's file gets.
    public static func fileName(for r: Routine) -> String {
        let bad = CharacterSet(charactersIn: "/:\\?%*|\"<>").union(.controlCharacters)
        let base = r.name.components(separatedBy: bad).joined(separator: " ").trimmingCharacters(in: .whitespaces)
        return String((base.isEmpty ? "Routine" : base).prefix(80)) + fileSuffix
    }

    /// Whether a file looks like a routines file (by name, or by its first bytes for a plain .json).
    public static func isRoutineFile(_ u: URL) -> Bool {
        let name = u.lastPathComponent.lowercased()
        if name.hasSuffix(fileSuffix) { return true }
        guard u.pathExtension.lowercased() == "json",
              let size = (try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize, size <= maxFileSize,
              let h = try? FileHandle(forReadingFrom: u) else { return false }
        defer { try? h.close() }
        let head = String(decoding: (try? h.read(upToCount: 256)) ?? Data(), as: UTF8.self)
        return head.contains("\"nokroutine\"")
    }

    /// The routines in a file's data.
    public static func read(_ data: Data) throws -> [Routine] {
        guard data.count <= maxFileSize else { throw ReadError(message: "That file is too large to be a routines file.") }
        guard let f = try? JSONDecoder().decode(File.self, from: data) else {
            throw ReadError(message: "That isn't a routines file Nokcandu can read.")
        }
        guard f.nokroutine <= formatVersion else {
            throw ReadError(message: "That routines file is from a newer Nokcandu. Update Nokcandu to add it.")
        }
        guard !f.routines.isEmpty else { throw ReadError(message: "That routines file has no routines in it.") }
        return f.routines.prefix(RoutineStore.limit).map { $0.sanitized() }
    }
    public static func read(_ u: URL) throws -> [Routine] {
        let size = (try? u.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= maxFileSize else { throw ReadError(message: "\(u.lastPathComponent) is too large to be a routines file.") }
        return try read(Data(contentsOf: u))
    }

    public struct Merged: Equatable {
        public var list: [Routine]
        public var added: [Routine]
        public var alreadyHere = 0
        public var overLimit = 0
    }

    /// Adds routines to a list: each gets a new id and a name not already used; one the same as a routine here
    /// (apart from id and name) isn't added again; a start/stop key another routine uses is cleared; the list
    /// stops at `RoutineStore.limit`.
    public static func merge(_ incoming: [Routine], into existing: [Routine]) -> Merged {
        var out = Merged(list: existing, added: [])
        func body(_ r: Routine) -> Routine { var r = r; r.id = ""; r.name = ""; return r }
        var bodies = Set(existing.map(body))
        for var r in incoming {
            guard !bodies.contains(body(r)) else { out.alreadyHere += 1; continue }
            guard out.list.count < RoutineStore.limit else { out.overLimit += 1; continue }
            r.id = UUID().uuidString
            let names = Set(out.list.map { $0.name.lowercased() })
            if names.contains(r.name.lowercased()) {
                var n = 2
                while names.contains("\(r.name) \(n)".lowercased()) { n += 1 }
                r.name = "\(r.name) \(n)"
            }
            if let k = r.shortcut, out.list.contains(where: { $0.shortcut == k }) { r.shortcut = nil }
            bodies.insert(body(r))
            out.list.append(r)
            out.added.append(r)
        }
        return out
    }

    /// What to look at before adding routines from a file: everything they type, and anything that makes them run
    /// on their own or for long.
    public static func reviewNotes(_ list: [Routine]) -> [String] {
        var notes: [String] = []
        for r in list {
            let typed = r.steps.filter { $0.kind == .type }.compactMap(\.text).filter { !$0.isEmpty }
            let prefix = list.count > 1 ? "“\(r.name)”: " : ""
            for t in typed.prefix(5) {
                let shown = t.count > 80 ? String(t.prefix(80)) + "…" : t
                notes.append(prefix + "types “\(shown.replacingOccurrences(of: "\n", with: "⏎"))”")
            }
            if typed.count > 5 { notes.append(prefix + "types text in \(typed.count - 5) more steps") }
            if r.appBundleID == nil && r.appPath == nil { notes.append(prefix + "works in any app, not one game") }
            if r.repeatMode == .untilStopped { notes.append(prefix + "repeats until stopped") }
        }
        return notes
    }
}

extension Routine {
    /// Within the limits Nokcandu keeps to, whatever a file said: steps, path points and typed text capped, and
    /// every timed value in range.
    public func sanitized() -> Routine {
        var r = self
        r.name = String(r.name.trimmingCharacters(in: .whitespacesAndNewlines).prefix(100))
        if r.name.isEmpty { r.name = "Routine" }
        r.steps = Array(r.steps.prefix(Self.maxSteps)).map { s in
            var s = s
            if let ms = s.ms { s.ms = max(0, min(Self.maxStepMS, ms)) }
            if let p = s.path { s.path = Array(p.prefix(Step.maxPathPoints)) }
            if let t = s.text { s.text = String(t.prefix(Self.maxTypedText)) }
            if let x = s.x, !x.isFinite { s.x = 0 }
            if let y = s.y, !y.isFinite { s.y = 0 }
            if let a = s.amount { s.amount = max(-1000, min(1000, a)) }
            return s
        }
        if let k = r.shortcut, !(0...127).contains(k) { r.shortcut = nil }
        return r
    }
    /// Characters a typing step can hold.
    public static let maxTypedText = 10_000
}
