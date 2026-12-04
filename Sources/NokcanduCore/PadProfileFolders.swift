import Foundation

/// How controller profiles are sorted in the sidebar: folders (inside folders, as deep as you like) and which
/// folder each profile is in. Kept apart from the profiles themselves, so sharing or exporting a profile never
/// carries someone's folders, and a profile whose folder is gone simply shows at the top level.
public struct PadProfileFolders: Codable, Equatable, Sendable {
    public struct Folder: Codable, Equatable, Hashable, Identifiable, Sendable {
        public var id: String
        public var name: String
        /// The folder it's inside; nil: the top level.
        public var parent: String?
        public var collapsed: Bool
        public init(id: String = UUID().uuidString, name: String, parent: String? = nil, collapsed: Bool = false) {
            self.id = id; self.name = name; self.parent = parent; self.collapsed = collapsed
        }
    }
    public var folders: [Folder] = []
    /// Profile id → the folder it's in.
    public var placement: [String: String] = [:]
    public init() {}

    public static var file: URL { NokPaths.support.appendingPathComponent("controller-profile-folders.json") }
    public static func load(from url: URL = file) -> PadProfileFolders {
        guard let data = try? Data(contentsOf: url), var f = try? JSONDecoder().decode(PadProfileFolders.self, from: data) else { return PadProfileFolders() }
        f.repair()
        return f
    }
    public func save(to url: URL = file) throws {
        try FileManager.default.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try enc.encode(self).write(to: url, options: .atomic)
    }

    public func folder(_ id: String?) -> Folder? { id.flatMap { i in folders.first { $0.id == i } } }
    /// The folders directly inside `parent` (nil: the top level), by name.
    public func children(of parent: String?) -> [Folder] {
        folders.filter { $0.parent == parent }.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
    }
    /// The profiles directly inside `folder` (nil: the top level, including any whose folder no longer exists).
    public func profiles<P: Identifiable>(in folder: String?, of all: [P]) -> [P] where P.ID == String {
        all.filter { p in
            let f = placement[p.id].flatMap { self.folder($0) }?.id
            return f == folder
        }
    }
    /// Every folder as a path ("FPS / Tactical"), parents before children, for menus.
    public func paths() -> [(folder: Folder, path: String)] {
        var out: [(Folder, String)] = []
        func walk(_ parent: String?, _ prefix: String) {
            for f in children(of: parent) {
                let p = prefix.isEmpty ? f.name : prefix + " / " + f.name
                out.append((f, p)); walk(f.id, p)
            }
        }
        walk(nil, "")
        return out
    }
    /// Whether `folder` is `ancestor` or inside it.
    public func isInside(_ folder: String?, _ ancestor: String) -> Bool {
        var seen = Set<String>(), at = folder
        while let id = at, seen.insert(id).inserted {
            if id == ancestor { return true }
            at = self.folder(id)?.parent
        }
        return false
    }

    @discardableResult
    public mutating func add(_ name: String, in parent: String? = nil) -> Folder {
        let f = Folder(name: name, parent: folder(parent)?.id)
        folders.append(f)
        return f
    }
    public mutating func rename(_ id: String, to name: String) {
        if let i = folders.firstIndex(where: { $0.id == id }) { folders[i].name = name }
    }
    public mutating func setCollapsed(_ id: String, _ collapsed: Bool) {
        if let i = folders.firstIndex(where: { $0.id == id }) { folders[i].collapsed = collapsed }
    }
    /// Puts a profile in a folder (nil: the top level).
    public mutating func place(_ profile: String, in folder: String?) {
        placement[profile] = self.folder(folder)?.id
    }
    /// Moves a folder into another (nil: the top level). Refused when that would put it inside itself.
    @discardableResult
    public mutating func move(_ id: String, into parent: String?) -> Bool {
        guard let i = folders.firstIndex(where: { $0.id == id }) else { return false }
        if let parent { guard folder(parent) != nil, !isInside(parent, id) else { return false } }
        folders[i].parent = parent
        return true
    }
    /// Removes a folder; what was in it (profiles and folders) moves up into its parent. Profiles are never deleted.
    public mutating func remove(_ id: String) {
        guard let gone = folder(id) else { return }
        for i in folders.indices where folders[i].parent == id { folders[i].parent = gone.parent }
        for (p, f) in placement where f == id { placement[p] = gone.parent }
        folders.removeAll { $0.id == id }
    }
    /// Forgets profiles that no longer exist, so the file stays small.
    public mutating func prune(keeping ids: Set<String>) {
        placement = placement.filter { ids.contains($0.key) }
    }
    /// Brings back how imported profiles were sorted (`from`, read from an exported zip; `ids`: each shared
    /// profile's id → its id here). A folder already here with the same name in the same place is used rather than
    /// doubled; a profile already in a folder here stays where it is.
    public mutating func restore(_ from: PadProfileFolders, ids: [String: String]) {
        var here: [String: String] = [:]       // a folder in `from` → the folder here
        func resolve(_ f: Folder, _ seen: Set<String>) -> String? {
            if let h = here[f.id] { return h }
            guard !seen.contains(f.id) else { return nil }
            let parent = f.parent.flatMap { p in from.folder(p) }.flatMap { resolve($0, seen.union([f.id])) }
            let id: String
            if let same = folders.first(where: { $0.parent == parent && $0.name.caseInsensitiveCompare(f.name) == .orderedSame }) { id = same.id }
            else { let n = Folder(name: f.name, parent: parent, collapsed: f.collapsed); folders.append(n); id = n.id }
            here[f.id] = id
            return id
        }
        // Every folder, empty ones too, so the sorting comes back as it was.
        for f in from.folders { _ = resolve(f, []) }
        for (old, folderID) in from.placement.sorted(by: { $0.key < $1.key }) {
            guard let profile = ids[old], placement[profile] == nil, let f = from.folder(folderID), let target = resolve(f, []) else { continue }
            placement[profile] = target
        }
    }
    /// Mends a file edited by hand: parents that don't exist, or loops, go to the top level.
    public mutating func repair() {
        let ids = Set(folders.map(\.id))
        for i in folders.indices {
            if let p = folders[i].parent, !ids.contains(p) || isInside(p, folders[i].id) { folders[i].parent = nil }
        }
        placement = placement.filter { ids.contains($0.value) }
    }
}
