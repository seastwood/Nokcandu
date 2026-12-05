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
    /// Over the internet: the console's device ID on PlayStation Network (32 bytes as 64 hexadecimal characters),
    /// from the signed-in account's console list. nil until Remote Play over the internet is set up for it.
    public var psnDeviceID: String?
    public init(ps5: Bool, target: Int, consoleID: String? = nil) { self.ps5 = ps5; self.target = target; self.consoleID = consoleID }
    public var modelName: String { ps5 ? "PS5" : "PS4" }
    /// What a PS4 is called by over PSN: PSN doesn't list PS4s, so (as chiaki-ng does) 32 'A's, and the console's
    /// own ID comes back in PSN's answer.
    public static let ps4PSNDeviceID = String(repeating: "41", count: 32)
    /// Linked to the account for Remote Play over the internet.
    public var internetReady: Bool { psnDeviceID.map(PlayStationPSN.isDeviceID) ?? false }
}

extension StreamHost {
    public var isPlayStation: Bool { playstation != nil }
    /// A console is ready to stream once registered and its keys are here.
    public var isPlayStationRegistered: Bool { playstation?.registered != nil && PlayStationKeys.load()[id] != nil }
    /// Ready for Remote Play over the internet: linked to a PSN console, with a PSN sign-in on this Mac.
    public var isPlayStationInternetReady: Bool { playstation?.internetReady == true && PlayStationPSN.load().signedIn }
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
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]
        try PlayStationSecrets.write(try enc.encode(all), to: url, what: "the console's Remote Play keys")
    }
    public static func set(_ keys: PlayStationKeys?, for hostID: String, file url: URL = file) throws {
        var all = load(from: url)
        all[hostID] = keys
        try save(all, to: url)
    }
}

/// Files only this user can read (the Remote Play keys, the PSN sign-in), written owner-only from the start: never
/// briefly readable by others.
enum PlayStationSecrets {
    static func write(_ data: Data, to url: URL, what: String) throws {
        let fm = FileManager.default
        try fm.createDirectory(at: url.deletingLastPathComponent(), withIntermediateDirectories: true)
        let tmp = url.deletingLastPathComponent().appendingPathComponent(".\(url.deletingPathExtension().lastPathComponent)-\(UUID().uuidString).json")
        guard fm.createFile(atPath: tmp.path, contents: data, attributes: [.posixPermissions: 0o600]) else {
            throw NokError("Couldn't save \(what).")
        }
        do {
            if fm.fileExists(atPath: url.path) { _ = try fm.replaceItemAt(url, withItemAt: tmp) } else { try fm.moveItem(at: tmp, to: url) }
        } catch { try? fm.removeItem(at: tmp); throw error }
        try? fm.setAttributes([.posixPermissions: 0o600], ofItemAtPath: url.path)
    }
}

/// The PlayStation Network sign-in kept for Remote Play over the internet (each stream asks PSN to introduce this
/// Mac and the console), in Application Support/Nokcandu/Streams/psn.json, readable by this user only. Signing in
/// gives an access token (about an hour) and a refresh token (about two months) that renews it.
public struct PlayStationPSN: Codable, Equatable, Sendable {
    /// This Mac's device ID on PSN, made once. Sony's sign-in is asked with it, and PSN only accepts the
    /// sign-in's token for Remote Play over the internet from the device it was made for.
    public var clientDUID: String
    public var accessToken: String?
    public var refreshToken: String?
    public var expires: Date?
    /// The signed-in account's ID (8 bytes, base64), as registration uses it.
    public var accountID: String?
    /// When the sign-in was made (shown on a console's page).
    public var signedInAt: Date?

    public init(clientDUID: String) { self.clientDUID = clientDUID }

    public var signedIn: Bool { refreshToken?.isEmpty == false && accountIDBytes != nil }
    public var accountIDBytes: Data? { accountID.flatMap { PlayStationAccount.bytes($0) } }
    /// The access token, if it's good for at least another minute.
    public func usableToken(now: Date = Date()) -> String? {
        guard let t = accessToken, !t.isEmpty, let e = expires, e.timeIntervalSince(now) > 60 else { return nil }
        return t
    }

    public static var file: URL { NokPaths.support.appendingPathComponent("Streams/psn.json") }
    public static let duidPrefix = "0000000700410080"

    /// A device ID of PSN's form: its prefix and 16 random bytes in hexadecimal (as chiaki-ng makes them).
    public static func newClientDUID() -> String {
        var g = SystemRandomNumberGenerator()
        return duidPrefix + (0..<16).map { _ in String(format: "%02x", UInt8.random(in: 0...255, using: &g)) }.joined()
    }
    public static func isClientDUID(_ s: String) -> Bool { s.count == 48 && s.hasPrefix(duidPrefix) && s.allSatisfy(\.isHexDigit) }
    /// A console's device ID: 64 hexadecimal characters.
    public static func isDeviceID(_ s: String) -> Bool { s.count == 64 && s.allSatisfy(\.isHexDigit) }

    /// What's saved, or a fresh record with a new device ID (not saved until something is signed in).
    public static func load(from url: URL = file) -> PlayStationPSN {
        if let data = try? Data(contentsOf: url), let p = try? JSONDecoder().decode(PlayStationPSN.self, from: data), isClientDUID(p.clientDUID) { return p }
        return PlayStationPSN(clientDUID: newClientDUID())
    }
    public func save(to url: URL = file) throws {
        let enc = JSONEncoder(); enc.outputFormatting = [.prettyPrinted, .sortedKeys]; enc.dateEncodingStrategy = .iso8601
        try PlayStationSecrets.write(try enc.encode(self), to: url, what: "the PlayStation Network sign-in")
    }
    /// Forgets the sign-in (keeps this Mac's device ID).
    public static func signOut(file url: URL = file) throws {
        var p = load(from: url)
        p.accessToken = nil; p.refreshToken = nil; p.expires = nil; p.signedInAt = nil
        try p.save(to: url)
    }
    /// The device ID Sony's sign-in should be asked with: the saved one, or a new one saved now.
    public static func clientDUIDForSignIn(file url: URL = file) -> String {
        let p = load(from: url)
        if !FileManager.default.fileExists(atPath: url.path) { try? p.save(to: url) }
        return p.clientDUID
    }

    private enum CodingKeys: String, CodingKey { case clientDUID, accessToken, refreshToken, expires, accountID, signedInAt }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self)
        clientDUID = try c.decode(String.self, forKey: .clientDUID)
        accessToken = try c.decodeIfPresent(String.self, forKey: .accessToken)
        refreshToken = try c.decodeIfPresent(String.self, forKey: .refreshToken)
        accountID = try c.decodeIfPresent(String.self, forKey: .accountID)
        // Dates as ISO 8601 (as saved), or as numbers from an older encoder.
        func date(_ k: CodingKeys) -> Date? {
            if let s = try? c.decodeIfPresent(String.self, forKey: k) { return ISO8601DateFormatter().date(from: s) }
            return (try? c.decodeIfPresent(Double.self, forKey: k)).flatMap { $0.map { Date(timeIntervalSinceReferenceDate: $0) } }
        }
        expires = date(.expires)
        signedInAt = date(.signedInAt)
    }
}

/// Lets one PSN token renewal run at a time; callers that come meanwhile get its result.
actor PlayStationTokenGate {
    static let shared = PlayStationTokenGate()
    private var running: Task<String, Error>?
    func run(_ make: @escaping @Sendable () async throws -> String) async throws -> String {
        if let t = running { return try await t.value }
        let t = Task { try await make() }
        running = t
        defer { running = nil }
        return try await t.value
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
    /// Sony's sign-in, for this Mac's PSN device ID (so the sign-in's token also works over the internet).
    public static var signInURL: URL { signInURL(duid: PlayStationPSN.clientDUIDForSignIn()) }
    public static func signInURL(duid: String) -> URL {
        var c = URLComponents(string: "https://auth.api.sonyentertainmentnetwork.com/2.0/oauth/authorize")!
        c.queryItems = [
            .init(name: "service_entity", value: "urn:service-entity:psn"), .init(name: "response_type", value: "code"),
            .init(name: "client_id", value: clientID), .init(name: "redirect_uri", value: redirect), .init(name: "scope", value: scope),
            // en_US as Sony's own Remote Play app and chiaki-ng ask: Sony's sign-in can stop with "Something went wrong"
            // for a language/region pair it doesn't have (en_DE, or a Mac region override like en_US@rg=gbzzzz).
            .init(name: "request_locale", value: "en_US"),
            .init(name: "ui", value: "pr"), .init(name: "service_logo", value: "ps"), .init(name: "layout_type", value: "popup"),
            .init(name: "smcid", value: "remoteplay"), .init(name: "prompt", value: "always"), .init(name: "PlatformPrivacyWs1", value: "minimal"),
            .init(name: "duid", value: duid),
        ]
        return c.url!
    }
    /// The code in Sony's redirect after signing in, if this is it.
    public static func code(fromRedirect url: URL) -> String? {
        if case .code(let c)? = redirect(url) { return c }
        return nil
    }

    /// What Sony's redirect page says: the sign-in's code, or why Sony stopped. Nil for any other address.
    public static func redirect(_ url: URL) -> Pasted? {
        // Exactly Sony's redirect page (scheme, host and path), not merely an address that starts like it.
        guard url.scheme?.lowercased() == "https", url.host?.lowercased() == "remoteplay.dl.playstation.net", url.path == "/remoteplay/redirect" else { return nil }
        let items = URLComponents(url: url, resolvingAgainstBaseURL: false)?.queryItems ?? []
        func value(_ n: String) -> String? { items.first { $0.name == n }?.value.flatMap { $0.isEmpty ? nil : $0 } }
        if let c = value("code") { return .code(c) }
        if let e = value("error") {
            let why = value("error_description") ?? e
            return .refused(e == "access_denied" ? "The sign-in was cancelled." : "Sony stopped the sign-in: \(why).")
        }
        return .problem("That's the page after signing in, but its address has no code. Copy the whole address, all the way to the end.")
    }

    /// Something pasted after signing in with a browser.
    public enum Pasted: Equatable, Sendable {
        case empty
        /// Sony's sign-in code, ready to use (once, within a few minutes).
        case code(String)
        /// Sony's redirect said why it stopped.
        case refused(String)
        /// Not usable, with what to do instead.
        case problem(String)
    }

    /// Reads what the user pasted after signing in with a browser: the whole address of the page Sony leaves them on
    /// (with or without "https://", in quotes or angle brackets), or just its code.
    public static func pasted(_ text: String) -> Pasted {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'`<>“”‘’")))
        if s.isEmpty { return .empty }
        let lower = s.lowercased()
        if lower.contains("://") || lower.hasPrefix("remoteplay.") || lower.hasPrefix("www.") || lower.contains(".com/") || lower.contains(".net/") {
            let withScheme = lower.contains("://") ? s : "https://" + s
            guard let url = URL(string: withScheme.filter { !$0.isWhitespace }), let host = url.host?.lowercased() else {
                return .problem("That isn't a whole address. Copy it again from the browser's address bar.")
            }
            if let r = redirect(url) { return r }
            if host.hasSuffix("sonyentertainmentnetwork.com") || host.hasSuffix("sony.com") || host.hasSuffix("playstation.com") {
                return .problem("That's Sony's sign-in page itself. Finish signing in first, then copy the address of the page the browser lands on (it starts with remoteplay.dl.playstation.net).")
            }
            return .problem("That address isn't from Sony's sign-in. After signing in, the browser lands on remoteplay.dl.playstation.net; copy that page's address.")
        }
        // Just the code.
        if s.count >= 4, s.count <= 512, s.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || "._~-".contains($0)) }) { return .code(s) }
        return .problem("That doesn't look like the page's address. Copy the whole address from the browser's address bar.")
    }
    /// The account ID from Sony's numeric user ID: the number as 8 bytes, least significant first.
    public static func bytes(userID: String) -> Data? {
        guard let n = UInt64(userID.trimmingCharacters(in: .whitespaces)), n != 0 else { return nil }
        return withUnsafeBytes(of: n.littleEndian) { Data($0) }
    }
    /// An account ID typed or pasted, in any form `entry` reads.
    public static func bytes(_ text: String) -> Data? {
        if case .valid(let d) = entry(text) { return d }
        return nil
    }

    /// What a typed or pasted account ID is.
    public enum Entry: Equatable, Sendable {
        case empty
        case valid(Data)
        /// Not an account ID, with why and what to do.
        case problem(String)
    }

    static let example = "x5/Ab0xnI3w="

    /// Reads an account ID however people find it written: base64 as chiaki-ng and other Remote Play apps and
    /// websites show it (with or without the closing "=", or in URL-safe form, with stray spaces or quotes), Sony's
    /// numeric user ID, or the 16-character hexadecimal form some tools show. Anything else gets a reason the user
    /// can act on: most often an online ID (the PSN name), which Remote Play can't use.
    public static func entry(_ text: String) -> Entry {
        let s = text.trimmingCharacters(in: .whitespacesAndNewlines.union(CharacterSet(charactersIn: "\"'`“”‘’")))
        if s.isEmpty { return .empty }
        let compact = s.filter { !$0.isWhitespace }
        func checked(_ d: Data) -> Entry {
            d == Data(count: 8) ? .problem("That's all zeros, which isn't anyone's account. Use Sign In above to get the right ID.") : .valid(d)
        }
        let digits = compact.allSatisfy { $0.isASCII && $0.isNumber }
        // Sony's numeric user ID (19 or 20 digits as Sony shows them; base64 is never this long for 8 bytes).
        if digits && compact.count >= 13 {
            guard let d = bytes(userID: compact) else { return .problem("That number is too large to be a PSN user ID. Check it was copied whole.") }
            return checked(d)
        }
        // Hexadecimal, as some tools show the ID (least significant byte first once converted, like the numeric one).
        if compact.count == 16, compact.allSatisfy(\.isHexDigit), compact.contains(where: \.isLetter), let n = UInt64(compact, radix: 16) {
            return checked(withUnsafeBytes(of: n.littleEndian) { Data($0) })
        }
        if let d = base64(compact) {
            if d.count == 8 { return checked(d) }
            if !looksLikeOnlineID(compact) {
                return .problem("That's \(d.count) byte\(d.count == 1 ? "" : "s") once decoded; an account ID is 8: 12 characters ending in =, like \(example). Check it was copied whole.")
            }
        }
        if looksLikeOnlineID(compact) {
            return .problem("That looks like an online ID (the PSN name people see). Remote Play needs the account ID instead, a code like \(example). Sign In above fills it in for you.")
        }
        return .problem("That isn't an account ID. It's 12 characters ending in =, like \(example), or Sony's long numeric user ID. Sign In above fills it in for you.")
    }

    /// PSN online IDs: 3–16 letters, digits, hyphens and underscores, starting with a letter.
    static func looksLikeOnlineID(_ s: String) -> Bool {
        (3...16).contains(s.count) && s.first?.isLetter == true && s.allSatisfy { $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-" || $0 == "_") }
    }

    /// Base64, standard or URL-safe, with or without padding. For 8 bytes (11 characters before "="), the last
    /// character carries only 4 bits, so one whose low bits are set (most of an online ID's last letters) isn't base64
    /// of 8 bytes at all.
    static func base64(_ s: String) -> Data? {
        var t = s.replacingOccurrences(of: "-", with: "+").replacingOccurrences(of: "_", with: "/")
        while t.hasSuffix("=") { t.removeLast() }
        guard !t.isEmpty, t.count % 4 != 1, t.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "+" || $0 == "/") }) else { return nil }
        let alphabet = Array("ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/")
        if let last = t.last, let v = alphabet.firstIndex(of: last) {
            if t.count % 4 == 3, v & 0b11 != 0 { return nil }
            if t.count % 4 == 2, v & 0b1111 != 0 { return nil }
        }
        t += String(repeating: "=", count: (4 - t.count % 4) % 4)
        return Data(base64Encoded: t)
    }
    /// Signs in with the code from the redirect, reads the account's ID, and keeps the sign-in (in psn.json) for
    /// Remote Play over the internet. Returns the account ID. Sony's requests, as its own Remote Play app makes them.
    public static func accountID(code: String, session: URLSession = .shared, file: URL = PlayStationPSN.file) async throws -> Data {
        let tokens: (access: String?, refresh: String?, expires: Date?)
        do { tokens = try await self.tokens(form: [.init(name: "grant_type", value: "authorization_code"), .init(name: "code", value: code)], session: session) }
        catch let r as SignInRefused {
            throw NokError("Sony didn't accept the sign-in code (HTTP \(r.status)). Each code works once, for a few minutes: sign in again.")
        }
        guard let access = tokens.access else { throw NokError("PlayStation Network didn't accept the sign-in. Try signing in again.") }
        let id = try await accountID(accessToken: access, session: session)
        var psn = PlayStationPSN.load(from: file)
        psn.accountID = id.base64EncodedString()
        psn.accessToken = access; psn.refreshToken = tokens.refresh; psn.expires = tokens.expires
        psn.signedInAt = Date()
        try? psn.save(to: file)
        return id
    }

    /// An access token good for a while yet: the saved one, or a renewed one (saved). Throws if signing in again is
    /// needed.
    public static func freshAccessToken(session: URLSession = .shared, file: URL = PlayStationPSN.file) async throws -> String {
        // One renewal at a time: Sony may replace the refresh token when renewing, so two at once (a stream starting
        // while the console list loads) could leave the saved one already used.
        try await PlayStationTokenGate.shared.run { try await renewIfNeeded(session: session, file: file) }
    }

    private static func renewIfNeeded(session: URLSession, file: URL) async throws -> String {
        var psn = PlayStationPSN.load(from: file)
        if let t = psn.usableToken() { return t }
        guard let refresh = psn.refreshToken, !refresh.isEmpty else {
            throw NokError("Sign in to PlayStation Network for Remote Play over the internet (on the console's page in Streams).")
        }
        let tokens: (access: String?, refresh: String?, expires: Date?)
        do {
            tokens = try await self.tokens(form: [.init(name: "grant_type", value: "refresh_token"), .init(name: "refresh_token", value: refresh)], session: session)
        } catch is SignInRefused {
            throw NokError("Your PlayStation Network sign-in has run out. Sign in again on the console's page in Streams.")
        }
        guard let access = tokens.access else { throw NokError("PlayStation Network didn't renew the sign-in. Sign in again on the console's page in Streams.") }
        psn.accessToken = access
        if let r = tokens.refresh, !r.isEmpty { psn.refreshToken = r }
        psn.expires = tokens.expires
        try? psn.save(to: file)
        return access
    }

    struct SignInRefused: Error { var status = 0 }

    /// Sony's token request (a code from the sign-in, or a refresh token).
    private static func tokens(form items: [URLQueryItem], session: URLSession) async throws -> (access: String?, refresh: String?, expires: Date?) {
        var token = URLRequest(url: tokenURL)
        token.httpMethod = "POST"
        token.setValue(basicAuth, forHTTPHeaderField: "Authorization")
        token.setValue("application/x-www-form-urlencoded", forHTTPHeaderField: "Content-Type")
        var form = URLComponents()
        form.queryItems = items + [.init(name: "scope", value: scope), .init(name: "redirect_uri", value: redirect)]
        token.httpBody = (form.percentEncodedQuery ?? "").replacingOccurrences(of: "+", with: "%2B").data(using: .utf8)
        let (data, response) = try await session.data(for: token)
        let status = (response as? HTTPURLResponse)?.statusCode ?? 0
        if status == 400 || status == 401 { throw SignInRefused(status: status) }
        guard status == 200, let json = try JSONSerialization.jsonObject(with: data) as? [String: Any] else {
            throw NokError("PlayStation Network didn't answer the sign-in (\(status)). Try again in a moment.")
        }
        let seconds = (json["expires_in"] as? NSNumber)?.doubleValue ?? 3600
        return (json["access_token"] as? String, json["refresh_token"] as? String, Date().addingTimeInterval(seconds))
    }

    /// The account's ID, from an access token.
    private static func accountID(accessToken access: String, session: URLSession) async throws -> Data {
        var info = URLRequest(url: tokenURL.appendingPathComponent(access))
        info.setValue(basicAuth, forHTTPHeaderField: "Authorization")
        info.setValue("application/json", forHTTPHeaderField: "Content-Type")
        let (data2, response2) = try await session.data(for: info)
        let status2 = (response2 as? HTTPURLResponse)?.statusCode ?? 0
        guard status2 == 200, let json2 = try JSONSerialization.jsonObject(with: data2) as? [String: Any] else {
            throw NokError("Signed in, but Sony didn't give the account's details (HTTP \(status2)). Try signing in again.")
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

    /// A console's profile for away from home: Remote Play over the internet (through PSN), otherwise as Home, with
    /// Sony's own bitrate for 1080p (the console lowers it itself when the connection can't keep up).
    public static func playStationAway(hostID: String, ps5: Bool) -> StreamProfile {
        var p = playStationStarter(hostID: hostID, ps5: ps5)
        p.name = "Away"
        p.route = .remote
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

    /// Links a console to its PSN device ID for Remote Play over the internet, and gives it an Away profile if none of
    /// its profiles goes over the internet yet. Returns that profile's ID (nil if one was there already).
    @discardableResult
    public mutating func linkPlayStation(hostID: String, psnDeviceID: String) -> String? {
        guard let i = hosts.firstIndex(where: { $0.id == hostID }), hosts[i].playstation != nil else { return nil }
        hosts[i].playstation?.psnDeviceID = psnDeviceID
        guard !profiles(for: hostID).contains(where: { $0.route.isRemote }) else { return nil }
        let p = StreamProfile.playStationAway(hostID: hostID, ps5: hosts[i].playstation?.ps5 ?? true)
        profiles.append(p)
        return p.id
    }

    /// Adds a console known only from the PSN account (for streaming over the internet without registering at home:
    /// an internet session registers this Mac through PSN each time). Updates one already added with that PSN ID.
    @discardableResult
    public mutating func addPlayStationFromPSN(name: String, ps5: Bool, psnDeviceID: String) -> String {
        if let h = hosts.first(where: { $0.playstation?.psnDeviceID == psnDeviceID }) {
            if !name.isEmpty, let i = hosts.firstIndex(where: { $0.id == h.id }) { hosts[i].name = name }
            linkPlayStation(hostID: h.id, psnDeviceID: psnDeviceID)
            return h.id
        }
        // The same console already added at home (PSN shows the console's own name, as discovery does): link that one
        // rather than adding it twice. A PS4's PSN ID is the same for every PS4, so only one unlinked PS4 qualifies.
        let unlinked = hosts.filter { $0.playstation?.ps5 == ps5 && $0.playstation?.psnDeviceID == nil }
        if let h = unlinked.first(where: { !name.isEmpty && $0.name.caseInsensitiveCompare(name) == .orderedSame })
            ?? (!ps5 && unlinked.count == 1 ? unlinked.first : nil) {
            linkPlayStation(hostID: h.id, psnDeviceID: psnDeviceID)
            return h.id
        }
        var console = PlayStationConsole(ps5: ps5, target: ps5 ? 1_000_100 : 1000)   // Chiaki's PS5_1 / PS4_10
        console.psnDeviceID = psnDeviceID
        var h = StreamHost(id: "ps-psn-" + psnDeviceID.prefix(16), name: name.isEmpty ? (ps5 ? "PS5" : "PS4") : name)
        h.playstation = console
        hosts.append(h)
        profiles.append(StreamProfile.playStationAway(hostID: h.id, ps5: ps5))
        return h.id
    }
}

/// Why a registration failed, in words the user can act on, from what the Remote Play library logged during it
/// (the console's own reason code where it sent one). Nil when nothing specific is known.
public enum PlayStationRegistrationHelp {
    public static func reason(fromLog lines: [String]) -> String? {
        let text = lines.joined(separator: "\n").lowercased()
        if let r = text.range(of: "application reason: 0x") {
            let code = String(text[r.upperBound...].prefix(while: \.isHexDigit))
            switch code {
            case "80108b02":
                return "The console doesn't know this PSN account. Use the account of a user on that console (it must have signed in to PSN on the console at least once). If you typed the account ID, check it's that user's."
            case "80108b09":
                return "The console didn't accept the PIN. It changes every time Link Device opens and lasts a few minutes: open Link Device again and type the new one."
            case "80108b10":
                return "Remote Play is already in use on the console (another device is connected). End it there, then try again."
            case "80108b11":
                return "The console and Nokcandu don't agree on the Remote Play version. Update the console's system software; if it's already current, please report it."
            case "80108b15":
                return "Remote Play stopped on the console. Restart the console, then try again."
            default:
                return "The console refused the registration (reason 0x\(code)). Open Link Device again for a fresh PIN and check the account."
            }
        }
        if text.contains("refused the registration search") {
            return "The console wasn't waiting for a device. Keep its Link Device screen (with the PIN) open while you press Register."
        }
        if text.contains("operation not permitted") || text.contains("no route to host") {
            return "macOS blocked Nokcandu from reaching devices on your network. Turn on Nokcandu in System Settings › Privacy & Security › Local Network, then try again."
        }
        if text.contains("timed out waiting for search response") || text.contains("failed to connect") || text.contains("tried all addresses") {
            return "The console didn't answer. Check it's on (not resting), on the same network as this Mac (no VPN or guest Wi-Fi in between), and that its Link Device screen is open."
        }
        if text.contains("received http code 403") || text.contains("received http code 401") {
            return "The console didn't accept the PIN or the account. Open Link Device again for a fresh PIN, and check it's the account of a user on that console."
        }
        return nil
    }
}
