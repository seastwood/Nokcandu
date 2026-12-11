import AppKit
import SwiftUI
import NokcanduCore

/// Drawing hints with icons in them (`HintText`): SF Symbols and images of your own, each sized to the text it sits
/// in, whatever size that is (a label on the picture, a cap on the 3D overlay).
enum HintGlyphs {
    private static let lock = NSLock()
    nonisolated(unsafe) private static var decoded: [String: NSImage] = [:]

    /// An image of your own, decoded once.
    static func image(_ id: String) -> (NSImage, tinted: Bool)? {
        guard let icon = HintIconStore.shared.icon(id) else { return nil }
        lock.lock(); defer { lock.unlock() }
        if let i = decoded[id] { return (i, icon.tinted) }
        guard let i = NSImage(data: icon.png), i.size.width > 0, i.size.height > 0 else { return nil }
        i.isTemplate = icon.tinted
        if decoded.count > 200 { decoded.removeAll() }
        decoded[id] = i
        return (i, icon.tinted)
    }

    /// An icon as an image for AppKit text at this font, in this colour (a tinted image or a symbol takes it).
    static func glyph(_ seg: HintText.Segment, font: NSFont, color: NSColor) -> NSImage? {
        let h = max(4, font.capHeight * 1.45)
        switch seg {
        case .text: return nil
        case .symbol(let name):
            let config = NSImage.SymbolConfiguration(pointSize: font.pointSize, weight: .semibold).applying(.init(paletteColors: [color]))
            return NSImage(systemSymbolName: name, accessibilityDescription: name)?.withSymbolConfiguration(config)
        case .image(let id):
            guard let (img, tinted) = image(id) else { return nil }
            let w = h * img.size.width / img.size.height
            return NSImage(size: NSSize(width: w, height: h), flipped: false) { r in
                img.draw(in: r)
                if tinted { color.set(); r.fill(using: .sourceAtop) }
                return true
            }
        }
    }

    /// A hint as attributed text for AppKit drawing (the 3D overlay): text with these attributes, icons beside it.
    static func attributed(_ s: String, attributes: [NSAttributedString.Key: Any]) -> NSAttributedString {
        let font = attributes[.font] as? NSFont ?? .systemFont(ofSize: 12)
        let color = attributes[.foregroundColor] as? NSColor ?? .white
        let out = NSMutableAttributedString()
        for seg in HintText.segments(s) {
            if case .text(let t) = seg { out.append(NSAttributedString(string: t, attributes: attributes)); continue }
            guard let img = glyph(seg, font: font, color: color) else { continue }
            let a = NSTextAttachment(); a.image = img
            // Centred on the text's capitals.
            a.bounds = CGRect(x: 0, y: (font.capHeight - img.size.height) / 2, width: img.size.width, height: img.size.height)
            let piece = NSMutableAttributedString(attachment: a)
            piece.addAttributes(attributes.filter { $0.key != .font }, range: NSRange(location: 0, length: piece.length))
            out.append(piece)
        }
        return out
    }
}

extension Text {
    /// A hint (or any label) with its icons, at this point size: symbols scale with the text and take its colour;
    /// your own images are sized to it (one-colour ones take the colour too).
    init(hint s: String, size: CGFloat) {
        var t = Text("")
        for seg in HintText.segments(s) {
            switch seg {
            case .text(let x): t = t + Text(x)
            case .symbol(let name): t = t + Text(Image(systemName: name))
            case .image(let id):
                guard let (img, tinted) = HintGlyphs.image(id) else { continue }
                let h = size * 0.95, w = h * img.size.width / img.size.height
                let sized = NSImage(size: NSSize(width: w, height: h), flipped: false) { r in img.draw(in: r); return true }
                sized.isTemplate = tinted
                t = t + Text(Image(nsImage: sized).renderingMode(tinted ? .template : .original)).baselineOffset(-size * 0.12)
            }
        }
        self = t
    }
}
