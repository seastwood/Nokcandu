// SPDX-License-Identifier: GPL-3.0-only
import Foundation
#if canImport(CryptoKit)
import CryptoKit
#endif

/// A hint's text with icons in it. Any character works as it is (emoji, symbols); icons are short codes:
/// `{sf:arrow.clockwise}` for one of Apple's SF Symbols, `{img:<id>}` for an image of your own kept in the profile
/// (`PadProfiles.Profile.hintIcons`). Whatever draws a hint (the controller picture, the 3D overlay) sizes each icon
/// to the text around it.
public enum HintText {
    public enum Segment: Equatable, Sendable { case text(String), symbol(String), image(String) }

    public static func symbol(_ name: String) -> String { "{sf:\(name)}" }
    public static func image(_ id: String) -> String { "{img:\(id)}" }

    /// The hint in pieces: text, symbols and images in order. A brace that isn't a valid code stays as text.
    public static func segments(_ s: String) -> [Segment] {
        var out: [Segment] = [], text = ""
        var rest = s[...]
        while let open = rest.firstIndex(of: "{"), let close = rest[open...].firstIndex(of: "}") {
            text += rest[..<open]
            let inner = rest[rest.index(after: open)..<close]
            if let seg = code(String(inner)) {
                if !text.isEmpty { out.append(.text(text)); text = "" }
                out.append(seg)
            } else { text += rest[open...close] }
            rest = rest[rest.index(after: close)...]
        }
        text += rest
        if !text.isEmpty { out.append(.text(text)) }
        return out
    }
    static func code(_ inner: String) -> Segment? {
        func ok(_ v: Substring, _ allowed: (Character) -> Bool) -> Bool { (1...64).contains(v.count) && v.allSatisfy(allowed) }
        if inner.hasPrefix("sf:") {
            let v = inner.dropFirst(3)
            return ok(v) { $0.isASCII && ($0.isLowercase || $0.isNumber || $0 == ".") } ? .symbol(String(v)) : nil
        }
        if inner.hasPrefix("img:") {
            let v = inner.dropFirst(4)
            return ok(v) { $0.isASCII && ($0.isHexDigit) } ? .image(String(v)) : nil
        }
        return nil
    }
    /// The hint with its icons left out (for the places that can only show text, and accessibility).
    public static func plain(_ s: String) -> String {
        segments(s).compactMap { if case .text(let t) = $0 { return t }; return nil }.joined().trimmingCharacters(in: .whitespaces)
    }
    /// The image ids a hint uses.
    public static func imageIDs(_ s: String) -> [String] { segments(s).compactMap { if case .image(let id) = $0 { return id }; return nil } }
}

/// An image of your own for hints, kept in the profile: a PNG made on import, at most `maxSide` pixels on its longer
/// side. A one-colour image (most icons) is drawn in the hint's own colour, like text (`tinted`); a coloured one
/// as it is.
public struct HintIcon: Codable, Hashable, Sendable {
    public var png: Data
    public var tinted: Bool
    public init(png: Data, tinted: Bool) { self.png = png; self.tinted = tinted }

    public static let maxSide = 128
    /// Larger stored images aren't used (an import never makes one; a hand-edited or shared profile might).
    public static let maxBytes = 96 * 1024
    /// Whether it can be used: small enough, and a PNG.
    public var isValid: Bool { png.count <= Self.maxBytes && png.starts(with: [0x89, 0x50, 0x4E, 0x47]) }
    /// Its id: the first 16 hex digits of its content's SHA-256, so the same image is one icon wherever it's used.
    public var id: String {
        #if canImport(CryptoKit)
        return SHA256.hash(data: png).prefix(8).map { String(format: "%02x", $0) }.joined()
        #else
        return String(png.hashValue, radix: 16)
        #endif
    }
}

/// Every hint image the loaded profiles carry, by id, for whatever draws hints. Ids are content hashes, so
/// profiles can't clash. Thread-safe.
public final class HintIconStore: @unchecked Sendable {
    public static let shared = HintIconStore()
    private let lock = NSLock()
    private var icons: [String: HintIcon] = [:]
    public private(set) var revision = 0
    public func icon(_ id: String) -> HintIcon? { lock.lock(); defer { lock.unlock() }; return icons[id] }
    /// Adds the valid images these profiles carry.
    public func register(_ profiles: [PadProfiles.Profile]) { register(icons: profiles.compactMap(\.hintIcons)) }
    public func register(icons sets: [[String: HintIcon]]) {
        lock.lock(); defer { lock.unlock() }
        var changed = false
        for set in sets { for (id, icon) in set where icon.isValid && icon.id == id && icons[id] == nil { icons[id] = icon; changed = true } }
        if changed { revision += 1 }
    }
}

extension PadProfiles.Profile {
    /// The hint images this profile's hints use (an image no hint uses any more isn't kept).
    public func usedHintIcons() -> [String: HintIcon]? {
        guard let icons = hintIcons, !icons.isEmpty else { return nil }
        var copy = self; copy.hintIcons = nil
        guard let data = try? JSONEncoder().encode(copy), let json = String(data: data, encoding: .utf8) else { return icons }
        let used = icons.filter { json.contains(HintText.image($0.key)) }
        return used.isEmpty ? nil : used
    }
}
