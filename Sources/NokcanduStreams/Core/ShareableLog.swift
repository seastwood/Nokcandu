// SPDX-License-Identifier: GPL-3.0-only
// Stream logs that are safe to post anywhere (Discord, GitHub, forums). Nokcandu never writes secrets to the log in
// the first place (no tokens, sign-in codes, PINs, passcodes, keys or account IDs); this is the second line of
// defence, applied to every line as it's written to Streams.log and again to anything copied from it. Kept: what
// troubleshooting needs and identifies no one (home-network addresses like 192.168.1.20, console models, codecs,
// error codes and HTTP statuses).
import Foundation
import NokcanduCore

public enum ShareableLog {
    /// Who this Mac is, for taking names out.
    public struct Identity: Sendable {
        public var home: String, user: String, fullName: String, macName: String, hostName: String
        /// Names people gave other computers and consoles; replaced whole with "<host>".
        public var otherNames: [String] = []
        public init(home: String, user: String, fullName: String, macName: String, hostName: String, otherNames: [String] = []) {
            self.home = home; self.user = user; self.fullName = fullName; self.macName = macName; self.hostName = hostName
            self.otherNames = otherNames
        }
        public static var current: Identity {
            Identity(home: NSHomeDirectory(), user: NSUserName(), fullName: NSFullUserName(), macName: Host.current().localizedName ?? "",
                     hostName: localHostName())
        }
    }

    /// gethostname (fast; ProcessInfo's hostName can wait on the network).
    static func localHostName() -> String {
        var buf = [CChar](repeating: 0, count: 256)
        return gethostname(&buf, buf.count) == 0 ? String(cString: buf) : ""
    }

    /// Every line made safe to share.
    public static func clean(_ text: String, identity: Identity = .current) -> String {
        text.split(separator: "\n", omittingEmptySubsequences: false).map { cleanLine(String($0), identity: identity) }.joined(separator: "\n")
    }

    public static func cleanLine(_ line: String, identity id: Identity) -> String {
        var s = line
        // Addresses on the internet and in URLs, before anything else changes their shape.
        s = sub(urlQuery, s, "$1?…")
        s = sub(bearer, s, "$1 <hidden>")
        s = sub(jwt, s, "<hidden>")
        s = sub(secretPair, s, "$1=<hidden>")
        for n in id.otherNames where n.count >= 3 {
            s = s.replacingOccurrences(of: n, with: "<host>", options: .caseInsensitive)
        }
        // PSN JSON bodies, session UUIDs, long hexadecimal IDs, public IPv4/IPv6 addresses.
        s = PlayStationLogPrivacy.redact(s)
        // The Mac user's home folder, names, the Mac's own names, email addresses, Steam IDs.
        s = ProblemReport.redact(s, home: id.home, user: id.user, fullName: id.fullName, host: id.macName)
        var names = id.fullName.split(whereSeparator: { $0 == " " || $0 == "-" || $0 == "." }).map(String.init)
        names.append(contentsOf: [id.hostName, id.hostName.replacingOccurrences(of: ".local", with: "")])
        for n in names where n.count >= 3 {
            s = s.replacingOccurrences(of: "(?i)(?<![A-Za-z])" + NSRegularExpression.escapedPattern(for: n) + "(?![A-Za-z])", with: "<name>", options: .regularExpression)
        }
        s = sub(mac, s, "<MAC>")
        s = sub(longNumber, s, "<number>")
        s = sub(midHex, s) { $0.contains(where: \.isLetter) && $0.contains(where: \.isNumber) ? "<id>" : $0 }
        s = sub(blob, s) { m in
            // A random-looking run (base64 keys, account IDs, tokens): mixed case and digits together.
            let core = m.trimmingCharacters(in: CharacterSet(charactersIn: "="))
            let upper = core.contains(where: \.isUppercase), lower = core.contains(where: \.isLowercase), digit = core.contains(where: \.isNumber)
            let symbol = core.contains("+") || core.contains("/")
            return (upper && lower && digit) || (m.hasSuffix("=") && (upper || digit)) || (symbol && digit && upper) ? "<hidden>" : m
        }
        return s
    }

    private static func re(_ p: String) -> NSRegularExpression { try! NSRegularExpression(pattern: p) }
    private static let urlQuery = re("((?:https?|wss?)://[^\\s?#\"'<>]+)[?#][^\\s\"'<>]*")
    private static let bearer = re("(?i)\\b(Bearer|Basic|npsso)\\s+[^\\s,;]+")
    private static let jwt = re("\\beyJ[A-Za-z0-9_-]{6,}\\.[A-Za-z0-9._-]+")
    private static let secretPair = re("(?i)\\b(code|token|access_token|refresh_token|id_token|password|passcode|pin|secret|client_secret|key|regist_key|rp_key|authorization|cookie|sessionid|duid|account[_ ]?id|user[_ ]?id|online[_ ]?id|npsso)\\b\\s*[=:]\\s*[^\\s,;&]+")
    private static let mac = re("(?<![0-9A-Fa-f:-])(?:[0-9A-Fa-f]{2}[:-]){5}[0-9A-Fa-f]{2}(?![0-9A-Fa-f:-])")
    private static let longNumber = re("(?<![0-9.])[0-9]{13,}(?![0-9.])")
    private static let midHex = re("\\b[0-9A-Fa-f]{12,23}\\b")
    private static let blob = re("(?<![A-Za-z0-9+/=_-])[A-Za-z0-9+/_-]{11,}={0,2}(?![A-Za-z0-9+/=_-])")

    private static func sub(_ r: NSRegularExpression, _ s: String, _ template: String) -> String {
        r.stringByReplacingMatches(in: s, range: NSRange(s.startIndex..., in: s), withTemplate: template)
    }
    private static func sub(_ r: NSRegularExpression, _ s: String, _ f: (String) -> String) -> String {
        let ns = s as NSString
        var out = "", last = 0
        for m in r.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            out += f(ns.substring(with: m.range))
            last = m.range.location + m.range.length
        }
        return out + ns.substring(from: last)
    }
}
