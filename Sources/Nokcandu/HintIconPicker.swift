import AppKit
import SwiftUI
import UniformTypeIdentifiers
import NokcanduCore

/// The profile's own hint images, and a way to add one (the editor provides it).
struct HintIconLibrary {
    var icons: [String: HintIcon] = [:]
    var add: (HintIcon) -> Void = { _ in }
}
private struct HintIconLibraryKey: EnvironmentKey { static let defaultValue = HintIconLibrary() }
extension EnvironmentValues {
    var hintIcons: HintIconLibrary { get { self[HintIconLibraryKey.self] } set { self[HintIconLibraryKey.self] = newValue } }
}

/// Icons for a hint: Apple's SF Symbols (search any name, or pick from those that suit games), emoji, and images of
/// your own imported into the profile. Choosing one adds it to the end of the hint.
struct HintIconPicker: View {
    let insert: (String) -> Void
    @Environment(\.hintIcons) private var library
    @State private var search = ""
    @State private var problem: String?

    /// Symbols that suit game actions (Apple has none for weapons: use emoji, or an image of your own).
    static let suggested = [
        "arrow.clockwise", "arrow.triangle.2.circlepath", "scope", "target", "burst.fill", "flame.fill", "bolt.fill", "sparkles",
        "shield.fill", "shield.lefthalf.filled", "heart.fill", "cross.fill", "cross.case.fill", "bandage.fill", "pills.fill", "drop.fill",
        "figure.run", "figure.walk", "figure.roll", "figure.climbing", "figure.fall", "figure.fencing", "figure.archery", "figure.martial.arts",
        "figure.boxing", "hand.raised.fill", "hand.point.up.left.fill", "eye.fill", "eye.slash.fill", "binoculars.fill", "magnifyingglass",
        "map.fill", "location.fill", "mappin", "flag.fill", "house.fill", "door.left.hand.open", "key.fill", "lock.fill", "lock.open.fill",
        "bag.fill", "backpack.fill", "cart.fill", "gift.fill", "star.fill", "crown.fill", "trophy.fill", "medal.fill",
        "gamecontroller.fill", "keyboard", "computermouse.fill", "speaker.wave.2.fill", "mic.fill", "mic.slash.fill", "message.fill",
        "person.fill", "person.2.fill", "car.fill", "steeringwheel", "fuelpump.fill", "bicycle", "airplane", "sailboat.fill",
        "wrench.and.screwdriver.fill", "hammer.fill", "scissors", "paintbrush.fill", "wand.and.stars", "snowflake", "wind", "tornado",
        "moon.fill", "sun.max.fill", "leaf.fill", "hare.fill", "tortoise.fill", "dumbbell.fill", "timer", "stopwatch.fill", "hourglass",
        "pause.fill", "play.fill", "forward.fill", "backward.fill", "arrow.uturn.backward", "arrow.up", "arrow.down", "arrow.left", "arrow.right",
        "gearshape.fill", "list.bullet", "square.grid.2x2.fill", "camera.fill", "bell.fill", "exclamationmark.triangle.fill",
        "plus.circle.fill", "minus.circle.fill", "xmark.circle.fill", "checkmark.circle.fill", "dice.fill", "puzzlepiece.fill", "lightbulb.fill",
    ].filter { NSImage(systemSymbolName: $0, accessibilityDescription: nil) != nil }

    var shown: [String] {
        let q = search.trimmingCharacters(in: .whitespaces).lowercased()
        guard !q.isEmpty else { return Self.suggested }
        var list = Self.suggested.filter { $0.contains(q.replacingOccurrences(of: " ", with: ".")) }
        // Any SF Symbol by its name (as the SF Symbols app shows it).
        let exact = q.replacingOccurrences(of: " ", with: ".")
        if !list.contains(exact), NSImage(systemSymbolName: exact, accessibilityDescription: nil) != nil { list.insert(exact, at: 0) }
        return list
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            TextField("Search symbols (or type a symbol's name)", text: $search).textFieldStyle(.roundedBorder)
            ScrollView {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 6), count: 9), spacing: 6) {
                    ForEach(shown, id: \.self) { name in
                        Button { insert(HintText.symbol(name)) } label: {
                            Image(systemName: name).font(.system(size: 16)).frame(width: 32, height: 28)
                        }
                        .buttonStyle(.borderless).help(name)
                    }
                }
            }
            .frame(height: 170)
            Divider()
            HStack {
                Text("Your images").font(.subheadline.weight(.semibold))
                Spacer()
                Button("Import Image…", action: importImage)
            }
            if library.icons.isEmpty {
                Text("PNG, JPEG, SVG or PDF. One-colour images take the hint's colour, like text; coloured ones keep their colours. They're kept in this profile, so they go with it when it's shared.")
                    .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            } else {
                LazyVGrid(columns: Array(repeating: GridItem(.fixed(34), spacing: 6), count: 9), spacing: 6) {
                    ForEach(library.icons.keys.sorted(), id: \.self) { id in
                        Button { insert(HintText.image(id)) } label: { Text(hint: HintText.image(id), size: 18).frame(width: 32, height: 28) }
                            .buttonStyle(.borderless)
                    }
                }
            }
            if let problem { Text(problem).font(.caption).foregroundStyle(.orange) }
            Divider()
            HStack {
                Button("Emoji & Symbols…") { NSApp.orderFrontCharacterPalette(nil) }
                Text("Puts emoji (🔫 🔪 🛡️) where the hint's cursor is.").font(.caption).foregroundStyle(.secondary)
            }
        }
        .padding(12)
        .frame(width: 360)
    }

    private func importImage() {
        let panel = NSOpenPanel()
        panel.allowedContentTypes = [.png, .jpeg, .svg, .pdf, .heic, .tiff, .gif, .bmp].compactMap { $0 }
        panel.message = "Choose an icon for hints."
        guard panel.runModal() == .OK, let url = panel.url else { return }
        switch HintIconImport.make(from: url) {
        case .success(let icon):
            problem = nil
            library.add(icon)
            insert(HintText.image(icon.id))
        case .failure(let e): problem = e.message
        }
    }
}

/// Turns an image file into a hint icon: drawn at most `HintIcon.maxSide` pixels on its longer side (sharp at
/// any size a hint is shown), as a PNG, and marked to take the hint's colour when it's one colour.
enum HintIconImport {
    struct Problem: Error { let message: String }
    static let maxFileBytes = 8 * 1024 * 1024

    static func make(from url: URL) -> Result<HintIcon, Problem> {
        let size = (try? url.resourceValues(forKeys: [.fileSizeKey]))?.fileSize ?? 0
        guard size <= maxFileBytes else { return .failure(Problem(message: "That image is too large (over 8 MB).")) }
        guard let image = NSImage(contentsOf: url), image.size.width > 0, image.size.height > 0 else {
            return .failure(Problem(message: "That file couldn't be read as an image."))
        }
        return make(from: image)
    }

    static func make(from image: NSImage) -> Result<HintIcon, Problem> {
        let side = CGFloat(HintIcon.maxSide)
        let scale = side / max(image.size.width, image.size.height)
        let w = max(1, Int((image.size.width * scale).rounded())), h = max(1, Int((image.size.height * scale).rounded()))
        guard let rep = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: w, pixelsHigh: h, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0) else {
            return .failure(Problem(message: "That image couldn't be converted."))
        }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = NSGraphicsContext(bitmapImageRep: rep)
        NSGraphicsContext.current?.imageInterpolation = .high
        image.draw(in: NSRect(x: 0, y: 0, width: w, height: h), from: .zero, operation: .copy, fraction: 1)
        NSGraphicsContext.restoreGraphicsState()
        guard let png = rep.representation(using: .png, properties: [:]), png.count <= HintIcon.maxBytes else {
            return .failure(Problem(message: "That image couldn't be made small enough."))
        }
        let icon = HintIcon(png: png, tinted: isOneColour(rep))
        return icon.isValid ? .success(icon) : .failure(Problem(message: "That image couldn't be converted."))
    }

    /// Whether every visible pixel is (nearly) one colour: an icon drawn in a single ink, which then takes the
    /// hint's colour like text. Anything with colours of its own keeps them.
    static func isOneColour(_ rep: NSBitmapImageRep) -> Bool {
        var first: (CGFloat, CGFloat, CGFloat)?
        var seen = 0
        for y in stride(from: 0, to: rep.pixelsHigh, by: 2) {
            for x in stride(from: 0, to: rep.pixelsWide, by: 2) {
                guard let c = rep.colorAt(x: x, y: y)?.usingColorSpace(.deviceRGB), c.alphaComponent > 0.5 else { continue }
                seen += 1
                let rgb = (c.redComponent, c.greenComponent, c.blueComponent)
                guard let f = first else { first = rgb; continue }
                if abs(rgb.0 - f.0) + abs(rgb.1 - f.1) + abs(rgb.2 - f.2) > 0.25 { return false }
            }
        }
        return seen > 0
    }
}

/// A hint's field: words, emoji or any character typed in, and icons added with the button beside it. When it has
/// icons, a preview below shows it as the controller picture and overlay will.
struct HintField: View {
    let title: String
    let example: String
    @Binding var text: String
    @State private var picking = false

    var body: some View {
        VStack(alignment: .trailing, spacing: 4) {
            HStack(spacing: 6) {
                TextField(title, text: $text, prompt: Text("Optional, e.g. \(example)"))
                    .help("Your own words for what this does, shown on the controller picture and the 3D overlay instead of or beside its keys. Choose which with Show, at the top of the profile. Any character works, including emoji. Leave it blank for none.")
                Button { picking = true } label: { Image(systemName: "face.smiling") }
                    .buttonStyle(.borderless)
                    .help("Add an icon: a symbol, an emoji or an image of your own.")
                    .accessibilityLabel("Add an icon to the hint")
                    .popover(isPresented: $picking, arrowEdge: .trailing) {
                        HintIconPicker { code in
                            let joined = text.isEmpty || text.hasSuffix(" ") ? text + code : text + " " + code
                            if joined.count <= PadProfiles.Binding.maxHintLength { text = joined }
                            picking = false
                        }
                    }
            }
            if text.contains("{sf:") || text.contains("{img:") {
                HStack(spacing: 6) {
                    Text("Shows as").font(.caption).foregroundStyle(.secondary)
                    Text(hint: text, size: 13).font(.system(size: 13, weight: .medium))
                        .padding(.horizontal, 6).padding(.vertical, 2)
                        .background(RoundedRectangle(cornerRadius: 5).fill(.quaternary))
                    Spacer()
                    Button("Clear Icons") {
                        text = HintText.segments(text).compactMap { if case .text(let t) = $0 { return t }; return nil }
                            .joined().trimmingCharacters(in: .whitespaces)
                    }
                    .buttonStyle(.borderless).font(.caption)
                }
            }
        }
    }
}
