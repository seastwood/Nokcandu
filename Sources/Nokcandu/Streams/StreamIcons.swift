// SPDX-License-Identifier: GPL-3.0-only
// Stream profile icons: the app's artwork from the host (kept on this Mac so it shows while the host is off), or a
// picture you chose. One small file per profile at most; files no profile uses are removed.
import AppKit
import NokcanduCore
import SwiftUI
import UniformTypeIdentifiers

@MainActor final class StreamIconStore: ObservableObject {
    static let shared = StreamIconStore()
    /// Changes when a picture arrives or is replaced, so views showing icons draw again.
    @Published private(set) var version = 0
    private var images: [String: NSImage] = [:]
    private var absent: Set<String> = []
    /// Asked the host this session (artwork is checked again once per launch, in case it changed on the host).
    private var asked: Set<String> = []
    private var lastKept: Set<String>?

    nonisolated static var folder: URL { NokPaths.support.appendingPathComponent("Stream Icons", isDirectory: true) }
    private static func safe(_ s: String) -> String { String(s.map { $0.isLetter || $0.isNumber || $0 == "-" ? $0 : "_" }) }
    static func hostFileName(_ host: String, _ app: Int) -> String { "host-\(safe(host))-\(app).png" }
    static func customFileName(_ profile: String) -> String { "custom-\(safe(profile)).png" }

    /// The profile's icon: your picture, else the app's artwork from the host; nil shows the standard symbol.
    func image(for p: StreamProfile, host: StreamHost?) -> NSImage? {
        if p.customIcon == true, let i = load("c:" + p.id, Self.customFileName(p.id)) { return i }
        guard let app = p.appID, let host else { return nil }
        let key = "h:\(host.id)/\(app)", name = Self.hostFileName(host.id, app)
        fetch(host, app, key: key, name: name)
        return load(key, name)
    }

    private func load(_ key: String, _ name: String) -> NSImage? {
        if let i = images[key] { return i }
        if absent.contains(key) { return nil }
        guard let i = NSImage(contentsOf: Self.folder.appendingPathComponent(name)), i.isValid, i.size.width > 0 else { absent.insert(key); return nil }
        images[key] = i
        return i
    }

    private func fetch(_ h: StreamHost, _ app: Int, key: String, name: String) {
        guard !asked.contains(key), let client = StreamsModel.shared.artClient(h) else { return }
        asked.insert(key)
        let url = Self.folder.appendingPathComponent(name)
        DispatchQueue.global(qos: .utility).async {
            guard let data = try? client.appArt(app), let png = Self.iconPNG(data) else { return }
            if (try? Data(contentsOf: url)) != png {
                try? FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
                try? png.write(to: url, options: .atomic)
            }
            DispatchQueue.main.async { MainActor.assumeIsolated {
                let s = StreamIconStore.shared
                s.images[key] = NSImage(data: png); s.absent.remove(key); s.version += 1
            } }
        }
    }

    /// Asks the host for the app's artwork again now (it changed in Sunshine's Applications page).
    func refresh(_ p: StreamProfile, host: StreamHost) {
        guard let app = p.appID else { return }
        let key = "h:\(host.id)/\(app)"
        asked.remove(key)
        fetch(host, app, key: key, name: Self.hostFileName(host.id, app))
    }
    func canRefresh(_ host: StreamHost) -> Bool { StreamsModel.shared.artClient(host) != nil }

    /// Your own picture for a profile (any image file macOS reads). Returns false if it isn't a picture.
    func setCustom(_ profileID: String, from file: URL) -> Bool {
        guard let data = try? Data(contentsOf: file), let png = Self.iconPNG(data) else { return false }
        do {
            try FileManager.default.createDirectory(at: Self.folder, withIntermediateDirectories: true)
            try png.write(to: Self.folder.appendingPathComponent(Self.customFileName(profileID)), options: .atomic)
        } catch { return false }
        let key = "c:" + profileID
        images[key] = NSImage(data: png); absent.remove(key); version += 1
        return true
    }

    func clearCustom(_ profileID: String) {
        try? FileManager.default.removeItem(at: Self.folder.appendingPathComponent(Self.customFileName(profileID)))
        images["c:" + profileID] = nil; absent.remove("c:" + profileID); version += 1
    }

    /// Removes icon files no profile uses any more (a profile removed, its app changed, back to the host's artwork).
    func prune(_ lib: StreamLibrary) {
        var keep = Set<String>()
        for p in lib.profiles {
            if let app = p.appID { keep.insert(Self.hostFileName(p.hostID, app)) }
            if p.customIcon == true { keep.insert(Self.customFileName(p.id)) }
        }
        guard keep != lastKept else { return }
        lastKept = keep
        let fm = FileManager.default
        for name in (try? fm.contentsOfDirectory(atPath: Self.folder.path)) ?? [] where name.hasSuffix(".png") && !keep.contains(name) {
            try? fm.removeItem(at: Self.folder.appendingPathComponent(name))
        }
    }

    /// A picture made small (at most 256 pixels on its longer side) and saved as PNG; nil if it isn't a picture.
    nonisolated static func iconPNG(_ data: Data) -> Data? {
        guard let src = NSBitmapImageRep(data: data), src.pixelsWide > 0, src.pixelsHigh > 0 else { return nil }
        let w = Double(src.pixelsWide), h = Double(src.pixelsHigh), scale = min(1, 256 / max(w, h))
        let tw = max(1, Int((w * scale).rounded())), th = max(1, Int((h * scale).rounded()))
        guard let out = NSBitmapImageRep(bitmapDataPlanes: nil, pixelsWide: tw, pixelsHigh: th, bitsPerSample: 8, samplesPerPixel: 4,
                                         hasAlpha: true, isPlanar: false, colorSpaceName: .deviceRGB, bytesPerRow: 0, bitsPerPixel: 0),
              let ctx = NSGraphicsContext(bitmapImageRep: out) else { return nil }
        NSGraphicsContext.saveGraphicsState()
        NSGraphicsContext.current = ctx
        ctx.imageInterpolation = .high
        src.draw(in: NSRect(x: 0, y: 0, width: tw, height: th), from: .zero, operation: .copy, fraction: 1, respectFlipped: false, hints: nil)
        NSGraphicsContext.restoreGraphicsState()
        return out.representation(using: .png, properties: [:])
    }
}

/// A stream profile's icon at any size: the picture fitted inside (box art stays upright), or the standard symbol.
struct StreamProfileIcon: View {
    let profile: StreamProfile
    let host: StreamHost?
    var size: CGSize
    var corner: CGFloat = 5
    @ObservedObject private var store = StreamIconStore.shared

    var body: some View {
        let _ = store.version
        Group {
            if let img = store.image(for: profile, host: host) {
                Image(nsImage: img).resizable().interpolation(.high).aspectRatio(contentMode: .fit)
                    .clipShape(RoundedRectangle(cornerRadius: corner))
            } else {
                ZStack {
                    RoundedRectangle(cornerRadius: corner).fill(Color.accentColor.opacity(size.width > 40 ? 0.15 : 0))
                    Image(systemName: symbol).font(size.width > 40 ? .system(size: 34) : .title3).foregroundStyle(Color.accentColor)
                }
            }
        }
        .frame(width: size.width, height: size.height)
    }

    private var symbol: String {
        if size.width <= 40 { return "play.tv" }
        return profile.appName?.localizedCaseInsensitiveContains("desktop") == true ? "menubar.dock.rectangle" : "gamecontroller"
    }
}

/// The profile page's icon, with Choose Image… and Use the Host's Artwork; an image file can also be dropped on it.
struct StreamProfileIconEditor: View {
    @Binding var profile: StreamProfile
    let host: StreamHost
    @State private var failed = false

    var body: some View {
        VStack(spacing: 5) {
            StreamProfileIcon(profile: profile, host: host, size: CGSize(width: 96, height: 128), corner: 10)
                .onDrop(of: [.fileURL], isTargeted: nil) { providers in
                    guard let item = providers.first else { return false }
                    _ = item.loadObject(ofClass: URL.self) { url, _ in
                        guard let url else { return }
                        DispatchQueue.main.async { MainActor.assumeIsolated { use(url) } }
                    }
                    return true
                }
                .help("Drop an image here to use it as this profile's icon.")
            Menu {
                Button("Choose Image…", action: choose)
                if profile.customIcon == true {
                    Button("Use the Host's Artwork") { StreamIconStore.shared.clearCustom(profile.id); profile.customIcon = nil }
                }
                Divider()
                Button("Refresh Artwork from \(host.name)") { StreamIconStore.shared.refresh(profile, host: host) }
                    .disabled(profile.appID == nil || !StreamIconStore.shared.canRefresh(host))
                    .help("Fetches the app's picture again, after you change it in Sunshine's Applications page.")
            } label: { Label("Edit Icon", systemImage: "pencil") }
            .menuStyle(.borderlessButton).fixedSize().font(.caption)
            .help("The icon shown for this profile in the list. Normally the app's artwork from \(host.name).")
        }
        .alert("That file isn't an image Nokcandu can read.", isPresented: $failed) { Button("OK", role: .cancel) {} }
    }

    private func choose() {
        let panel = NSOpenPanel()
        panel.title = "Choose an icon for \(profile.name)"
        panel.prompt = "Use Image"
        panel.allowedContentTypes = [.image]
        panel.begin { response in
            guard response == .OK, let url = panel.url else { return }
            use(url)
        }
    }

    private func use(_ url: URL) {
        if StreamIconStore.shared.setCustom(profile.id, from: url) { profile.customIcon = true } else { failed = true }
    }
}
