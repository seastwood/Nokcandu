import Foundation

/// Ignoring a version only dismisses its notification; installation remains available in Updates.
public struct UpdateNotice: Hashable, Codable {
    /// Only Nokcandu itself now. Notices of other kinds saved by 0.16 and earlier (Wine engines, the cinematic fix,
    /// store games) are skipped when read.
    public enum Kind: String, Codable { case app }
    public var kind: Kind
    public var target: String
    public var version: String
    public init(kind: Kind, target: String = "", version: String) {
        self.kind = kind; self.target = target; self.version = version
    }
}

public struct UpdateNoticePreferences: Equatable {
    public static let defaultsKey = "ignoredUpdateNotices.v1"
    public private(set) var ignored: Set<UpdateNotice>
    public init(ignored: Set<UpdateNotice> = []) { self.ignored = ignored }
    public init(defaults: UserDefaults) {
        ignored = defaults.data(forKey: Self.defaultsKey).flatMap { try? JSONDecoder().decode([Lossy].self, from: $0) }
            .map { Set($0.compactMap(\.notice)) } ?? []
    }
    public func contains(_ notice: UpdateNotice) -> Bool { ignored.contains(notice) }
    public mutating func setIgnored(_ notice: UpdateNotice, _ value: Bool) {
        if value { ignored.insert(notice) } else { ignored.remove(notice) }
    }
    /// One saved notice, or nil for a kind this version doesn't have.
    private struct Lossy: Decodable {
        var notice: UpdateNotice?
        init(from decoder: Decoder) throws { notice = try? UpdateNotice(from: decoder) }
    }
    public mutating func reset() { ignored.removeAll() }
    public func save(to defaults: UserDefaults) { defaults.set(try? JSONEncoder().encode(ignored), forKey: Self.defaultsKey) }
}

public struct UpdateNoticeSummary: Equatable {
    public let count: Int
    public init(notices: [UpdateNotice], preferences: UpdateNoticePreferences) {
        count = Set(notices).filter { !preferences.contains($0) }.count
    }
}

/// Keep a successful app check across launches.
public enum AppUpdateAvailability {
    public static let defaultsKey = "availableAppUpdate.v1"
    public static func load(defaults: UserDefaults, currentVersion: String) -> AppUpdate.Release? {
        guard let data = defaults.data(forKey: defaultsKey),
              let release = try? JSONDecoder().decode(AppUpdate.Release.self, from: data),
              AppUpdate.isNewer(release.version, than: currentVersion) else { return nil }
        return release
    }
    public static func save(_ release: AppUpdate.Release?, defaults: UserDefaults) {
        if let release { defaults.set(try? JSONEncoder().encode(release), forKey: defaultsKey) }
        else { defaults.removeObject(forKey: defaultsKey) }
    }
}

extension UpdateNotice {
    public static func app(_ release: AppUpdate.Release) -> Self { .init(kind: .app, version: release.version) }
}
