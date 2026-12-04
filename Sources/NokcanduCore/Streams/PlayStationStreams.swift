// SPDX-License-Identifier: GPL-3.0-only
// Streams from a PlayStation 5 or 4 (Sony's Remote Play, through chiaki-ng's library). The console is a stream
// host like a Sunshine PC, so it shares the Streams list, stream profiles and the stream window.
// See docs/playstation-remote-play.md.
import Foundation

/// What Nokcandu knows about a console it's registered with. The keys a stream needs are kept apart, in
/// `PlayStationKeys`, since streams.json isn't a place for secrets.
public struct PlayStationConsole: Codable, Hashable, Sendable {
    public var ps5: Bool
    /// The protocol version the console spoke when registered (Chiaki's `ChiakiTarget`).
    public var target: Int
    /// The console's own ID (from the network), so it's recognised at a new address.
    public var consoleID: String?
    public var systemVersion: String?
    /// Its Wi-Fi/Ethernet MAC, from registration.
    public var mac: String?
    /// When this Mac was registered with it.
    public var registered: Date?
    public init(ps5: Bool, target: Int, consoleID: String? = nil) { self.ps5 = ps5; self.target = target; self.consoleID = consoleID }
    public var modelName: String { ps5 ? "PS5" : "PS4" }
}

extension StreamHost {
    public var isPlayStation: Bool { playstation != nil }
    /// A console is ready to stream once registered and its keys are here.
    public var isPlayStationRegistered: Bool { playstation?.registered != nil && PlayStationKeys.load()[id] != nil }
}

/// The secrets a console gave at registration, and the PSN account they were made for: in
/// Application Support/Nokcandu/Streams/playstation.json, readable by this user only (as the stream identity is).
public struct PlayStationKeys: Codable, Equatable, Sendable {
    /// 16 bytes each, base64.
    public var registKey: String
    public var rpKey: String
    public var rpKeyType: UInt32 = 0
    /// The PSN account ID (8 bytes, base64) used to register.
    public var accountID: String
    public init(registKey: Data, rpKey: Data, rpKeyType: UInt32, accountID: Data) {
        self.registKey = registKey.base64EncodedString(); self.rpKey = rpKey.base64EncodedString()
        self.rpKeyType = rpKeyType; self.accountID = accountID.base64EncodedString()
    }

    public var registKeyBytes: Data? { Data(base64Encoded: registKey).flatMap { $0.count == 16 ? $0 : nil } }
    public var rpKeyBytes: Data? { Data(base64Encoded: rpKey).flatMap { $0.count == 16 ? $0 : nil } }
    public var accountIDBytes: Data? { PlayStationAccount.bytes(accountID) }
    public var isComplete: Bool { registKeyBytes != nil && rpKeyBytes != nil && accountIDBytes != nil }

    public static var file: URL { NokPaths.support.appendingPathComponent("Streams/playstation.json") }

    /// Every console's keys, by host ID.
    public static func load(from url: URL = file) -> [String: PlayStationKeys] {
        guard let data = try? Data(contentsOf: url), let all = try? JSONDecoder().decode([String: PlayStationKeys].self, from: data) else { return [:] }
        return all.filter { $0.value.isComplete }
    }
    public static func save(_ all: [String: PlayStationKeys], to url: URL = file) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        let data = try enc.encode(all)
        // Written owner-only from the start: never briefly readable by others.
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".playstation-\(UUID().uuidString).json")
        guard fm.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw NokError("Couldn't save the console's Remote Play keys.")
        }
        do {
            if fm.fileExists(atPath: url.path) { _ = try fm.replaceItemAt(url, withItemAt: tmp) } else { try fm.moveItem(at: tmp, to: url) }
        } catch { try? fm.removeItem(at: tmp); throw error }
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
    public static func set(_ keys: PlayStationKeys?, for hostID: String, file url: URL = file) throws {
        var all = load(from: url)
        all[hostID] = keys
        try save(all, to: url)
    }
}

/// PSN account IDs: what registration needs from the console's user.
public enum PlayStationAccount {
    /// Sony's sign-in for Remote Play apps, and where it sends the browser afterwards (with `?code=`).
    public static let clientID = "ba495a24-818c-472b-b12d-ff231c1b5745"
    public static let clientSecret = "mvaiZkRsAsI1IBkY"
    public static let redirect = "https://remoteplay.dl.playstation.net/remoteplay/redirect"
    public static let tokenURL = URL(string: "https://auth.api.sonyentertainmentnetwork.com/2.0/oauth/token")!
    public static let scope = "psn:clientapp referenceDataService:countryConfig.read pushNotification:webSocket.desktop.connect sessionManager:remotePlaySession.system.update"
    public static var signInURL: URL {
        var c = URLComponents(string: "https://auth.api.sonyentertainmentnetwork.com/2.0/oauth/authorize")!
        c.queryItems = [
            .init(name: "service_entity", value: "urn:service-entity:psn"), .init(name: "response_type", value: "code"),
            .init(name: "client_id", value: clientID), .init(name: "redirect_uri", value: redirect), .init(name: "scope", value: scope),
            .init(name: "request_locale", value: Locale.current.identifier.replacingOccurrences(of: "-", with: "_")),
            .init(name: "ui", value: "pr"), .init(name: "service_logo", value: "ps"), .init(name: "layout_type", value: "popup"),
            .init(name: "smcid", value: "remoteplay"), .init(name: "prompt", value: "always"), .init(name: "PlatformPrivacyWs1", value: "minimal"),
        ]
        return c.url!
    }
    /// The code in Sony's redirect after signing in, if this is it.
    public static func code(fromRedirect url: URL) -> String? {
        guard url.absoluteString.hasPrefix(redirect) else { return nil }
        return URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems?.first { $0.name == "code" }?.value.flatMap { $0.isEmpty ? nil : $0 }
    }
    /// The account ID from Sony's numeric user ID: the number as 8 bytes, least significant first.
    public static func bytes(userID: String) -> Data? {
        guard let n = UInt64(userID.trimmingCharacters(in: .whitespaces)), n != 0 else { return nil }
        return withUnsafeBytes(of: n.littleEndian) { Data($0) }
    }
    /// An account ID typed or pasted as base64 (as chiaki-ng and other Remote Play apps show it).
    public static func bytes(_ base64: String) -> Data? {
        guard let d = Data(base64Encoded: base64.trimmingCharacters(in: .whitespacesAndNewlines)), d.count == 8, d != Data(count: 8) else { return nil }
        return d
    }
    /// Signs in with the code from the redirect and reads the account's ID. Sony's requests, as its own Remote Play app makes them.
    public static func accountID(code: String, session: URLSession = .shared) async throws -> Data {
        var token = URLRequest(url: tokenURL)
        token.httpMethod = "POST"
        token.setValue(basicAuth, forHTTPHeaderField: "Authorization")
        token.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = [.init(name: "grant_type", value: "authorization_code"), .init(name: "code", value: code),
                           .init(name: "scope", value: scope), .init(name: "redirect_uri", value: redirect)]
        token.httpBody = (form.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        let (data, response) = try await session.data(for: token)
        guard (response as? HTTPURLResponse)?.statusCode == 200,
              let json = try JSONSerialization.jsonObject(with: data) as? [String: Any], let access = json["access_token"] as? String else {
            throw NokError("PlayStation Network didn't accept the sign-in. Try signing in again.")
        }
        var info = URLRequest(url: tokenURL.appendingPathComponent(access))
        info.setValue(basicAuth, forHTTPHeaderField: "Authorization")
        info.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (data2, response2) = try await session.data(for: info)
        guard (response2 as? HTTPURLResponse)?.statusCode == 200,
              let json2 = try JSONSerialization.jsonObject(with: data2) as? [String: Any] else {
            throw NokError("Couldn't read your PlayStation Network account. Try signing in again.")
        }
        let user = (json2["user_id"] as? String) ?? (json2["user_id"] as? NSNumber)?.stringValue ?? ""
        guard let id = bytes(userID: user) else { throw NokError("PlayStation Network didn't give an account ID.") }
        return id
    }
    private static var basicAuth: String { "Basic " + Data("\(clientID):\(clientSecret)".utf8).base64EncodedString() }
}

/// Sony's picture sizes for Remote Play (the console offers these and no others), its frame rates, and the
/// bitrate it uses for each unless one is chosen.
public enum PlayStationVideo {
    public struct Size: Hashable, Sendable { public let width: Int, height: Int, bitrate: Int, name: String }
    public static let sizes: [Size] = [
        .init(width: 640, height: 360, bitrate: 2000, name: "360p"),
        .init(width: 960, height: 540, bitrate: 6000, name: "540p"),
        .init(width: 1280, height: 720, bitrate: 10000, name: "720p"),
        .init(width: 1920, height: 1080, bitrate: 15000, name: "1080p"),
    ]
    public static let frameRates = [30, 60]
    /// The bitrates a console takes, in Kbit/s.
    public static let bitrateRange = 2000...50000
    /// The Remote Play size for a profile's picture: the largest that fits what it asks for (1080p when it asks for
    /// this Mac's display or more).
    public static func size(for v: StreamProfile.Video, ps5: Bool) -> Size {
        let all = ps5 ? sizes : sizes.filter { $0.height <= 1080 }
        guard let h = v.height else { return all.last! }
        return all.last(where: { $0.height <= h }) ?? all[0]
    }
    public static func fps(for v: StreamProfile.Video) -> Int { v.fps <= 30 ? 30 : 60 }
    public static func bitrate(for v: StreamProfile.Video, ps5: Bool) -> Int {
        if let b = v.bitrateKbps { return min(bitrateRange.upperBound, max(bitrateRange.lowerBound, b)) }
        return size(for: v, ps5: ps5).bitrate
    }
    /// 0 H.264, 1 HEVC, 2 HEVC with HDR (Chiaki's codec numbers). PS4s only send H.264.
    public static func codec(for v: StreamProfile.Video, ps5: Bool, hevcDecodes: Bool) -> Int32 {
        guard ps5 else { return 0 }
        switch v.codec {
        case .h264: return 0
        case .hevc, .automatic, .av1: return hevcDecodes ? (v.hdr ? 2 : 1) : 0
        }
    }
}

extension StreamProfile {
    /// A console's first profile: 1080p at 60 fps (Remote Play's most), HEVC on a PS5, and the lowest-latency
    /// picture Nokcandu has (Metal, V-sync off, each frame shown the moment it's decoded).
    public static func playStationStarter(hostID: String, ps5: Bool) -> StreamProfile {
        var p = StreamProfile(hostID: hostID, name: "Home")
        p.video.width = 1920; p.video.height = 1080; p.video.fps = 60
        p.video.codec = ps5 ? .hevc : .h264
        p.video.renderer = .metal; p.video.vsync = false
        p.video.pacing = .lowestLatency; p.video.frameBuffer = nil
        p.video.fullRange = false            // the console sends limited range
        p.window.fullScreen = true
        p.optimizeGameSettings = false
        return p
    }
}

extension StreamLibrary {
    /// Adds (or updates) a console after registration, with a first profile if it has none. Returns the host's ID.
    @discardableResult
    public mutating func addPlayStation(name: String, address: String, console: PlayStationConsole) -> String {
        let i = hosts.firstIndex { h in
            guard let pc = h.playstation else { return false }
            if let id = console.consoleID, let other = pc.consoleID { return id == other }
            return h.localAddress == address || h.manualAddress == address
        }
        var h = i.map { hosts[$0] } ?? StreamHost(id: "ps-" + (console.consoleID ?? UUID().uuidString), name: name)
        if !name.isEmpty { h.name = name }
        if StreamAddress.isPrivate(address) { h.localAddress = address } else { h.manualAddress = address }
        h.playstation = console
        h.macAddress = console.mac
        if let i { hosts[i] = h } else { hosts.append(h) }
        if profiles(for: h.id).isEmpty { profiles.append(StreamProfile.playStationStarter(hostID: h.id, ps5: console.ps5)) }
        return h.id
    }
}
