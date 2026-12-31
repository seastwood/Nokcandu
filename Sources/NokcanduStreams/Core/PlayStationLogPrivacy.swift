// SPDX-License-Identifier: GPL-3.0-only
// Remote Play log lines without what identifies a player: public IP addresses (this Mac's and the console's home
// network), PSN's message bodies (account and online IDs), device and session IDs. Addresses on a home network
// (192.168.x.x and the like) stay: they're what troubleshooting needs and identify no one. Streams.log goes into
// bug reports (as chiaki-ng's own session log is sanitized before sharing).
import Foundation
import NokcanduCore

public enum PlayStationLogPrivacy {
    public static func redact(_ line: String) -> String {
        var s = line
        // PSN's JSON (session messages, members, accounts): the shape is enough.
        if let brace = s.firstIndex(where: { $0 == "{" || $0 == "[" }), s[brace...].contains("\"") {
            s = String(s[..<brace]) + "{…}"
        }
        s = replace(uuid, in: s) { _ in "<session id>" }
        s = replace(longHex, in: s) { _ in "<id>" }
        s = replace(ipv6, in: s) { m in
            let a = m.lowercased()
            return a == "::1" || a.hasPrefix("fe80") || !a.contains(where: { $0.isLetter }) && !a.contains("::") ? m : "<IPv6>"
        }
        s = replace(ipv4, in: s) { m in isPrivate(m) ? m : "<public IP>" }
        return s
    }

    /// Addresses that only mean something inside one network.
    public static func isPrivate(_ ipv4: String) -> Bool {
        let p = ipv4.split(separator: ".").compactMap { Int($0) }
        guard p.count == 4 else { return true }
        switch (p[0], p[1]) {
        case (10, _), (127, _), (0, _), (169, 254), (192, 168): return true
        case (172, 16...31): return true
        case (255, 255): return true
        default: return false
        }
    }

    private static let uuid = try! NSRegularExpression(pattern: "\\b[0-9a-fA-F]{8}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{4}-[0-9a-fA-F]{12}\\b")
    private static let longHex = try! NSRegularExpression(pattern: "\\b[0-9a-fA-F]{24,}\\b")
    private static let ipv4 = try! NSRegularExpression(pattern: "(?<![0-9.])(?:[0-9]{1,3}\\.){3}[0-9]{1,3}(?![0-9.])")
    private static let ipv6 = try! NSRegularExpression(pattern: "(?<![0-9A-Za-z:])(?:[0-9A-Fa-f]{0,4}:){2,7}[0-9A-Fa-f]{0,4}(?![0-9A-Za-z:])")

    private static func replace(_ re: NSRegularExpression, in s: String, with f: (String) -> String) -> String {
        let ns = s as NSString
        var out = "", last = 0
        for m in re.matches(in: s, range: NSRange(location: 0, length: ns.length)) {
            out += ns.substring(with: NSRange(location: last, length: m.range.location - last))
            out += f(ns.substring(with: m.range))
            last = m.range.location + m.range.length
        }
        return out + ns.substring(from: last)
    }
}
