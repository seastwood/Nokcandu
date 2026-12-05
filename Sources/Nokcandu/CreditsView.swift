import SwiftUI
import AppKit

/// Settings ▸ Credits: the open-source projects Nokcandu is built on or uses, with a way to support each one.
struct CreditsSettings: View {
    struct Project: Identifiable {
        let name: String
        let by: String
        let what: String
        let license: String
        let site: String
        var donate: [(String, String)] = []
        /// Its license notice, shown in full (for material taken into Nokcandu itself, not just used).
        var notice: String? = nil
        var id: String { name }
    }

    struct Group: Identifiable {
        let title: String
        let projects: [Project]
        var id: String { title }
    }

    /// The MIT license's permission notice, as it appears under each project's copyright lines.
    static let mitPermission = "Permission is hereby granted, free of charge, to any person obtaining a copy of this software and associated documentation files (the \"Software\"), to deal in the Software without restriction, including without limitation the rights to use, copy, modify, merge, publish, distribute, sublicense, and/or sell copies of the Software, and to permit persons to whom the Software is furnished to do so, subject to the following conditions:\n\nThe above copyright notice and this permission notice shall be included in all copies or substantial portions of the Software.\n\nTHE SOFTWARE IS PROVIDED \"AS IS\", WITHOUT WARRANTY OF ANY KIND, EXPRESS OR IMPLIED, INCLUDING BUT NOT LIMITED TO THE WARRANTIES OF MERCHANTABILITY, FITNESS FOR A PARTICULAR PURPOSE AND NONINFRINGEMENT. IN NO EVENT SHALL THE AUTHORS OR COPYRIGHT HOLDERS BE LIABLE FOR ANY CLAIM, DAMAGES OR OTHER LIABILITY, WHETHER IN AN ACTION OF CONTRACT, TORT OR OTHERWISE, ARISING FROM, OUT OF OR IN CONNECTION WITH THE SOFTWARE OR THE USE OR OTHER DEALINGS IN THE SOFTWARE."

    static let groups: [Group] = [
        Group(title: "Running Windows games", projects: [
            Project(name: "Wine", by: "The Wine project and its contributors",
                    what: "Runs Windows programs on the Mac. Nokcandu's resizable window is built into its Mac driver.",
                    license: "LGPL 2.1", site: "https://www.winehq.org",
                    donate: [("Donate", "https://www.winehq.org/donate")]),
            Project(name: "Sikarugir", by: "Gcenx and contributors",
                    what: "The Wine engines and app wrapper every Nokcandu game runs in.",
                    license: "LGPL 2.1 and others", site: "https://github.com/Sikarugir-App/Sikarugir",
                    donate: [("Ko-fi", "https://ko-fi.com/gcenx"), ("PayPal", "https://paypal.me/gcenx")]),
            Project(name: "Wine Mac driver work by CodeWeavers", by: "CodeWeavers, Inc. and Wine contributors",
                    what: "Cross-process Metal surfaces and presentation notifications in Nokcandu's Wine 11 driver, from their LGPL Wine sources.",
                    license: "LGPL 2.1", site: "https://gitlab.winehq.org/wine/wine"),
            Project(name: "Cross-process child window layers", by: "The macgameport project",
                    what: "The patch that lets a launcher's helper process draw into its window (Wine bug 60263).",
                    license: "LGPL 2.1 or later", site: "https://github.com/macgameport/cities-skylines-2-macos"),
            Project(name: "DXVK", by: "Philip Rebohle and contributors",
                    what: "Direct3D 8–11 on Vulkan.", license: "zlib", site: "https://github.com/doitsujin/dxvk"),
            Project(name: "DXMT", by: "Feifan He (3Shain)",
                    what: "Direct3D 10 and 11 on Metal.", license: "LGPL 2.1", site: "https://github.com/3Shain/dxmt"),
            Project(name: "MoltenVK", by: "The Khronos Group and contributors",
                    what: "Vulkan on Metal, under DXVK.", license: "Apache 2.0", site: "https://github.com/KhronosGroup/MoltenVK"),
            Project(name: "d3d8to9", by: "Patrick Mours (crosire)",
                    what: "Runs Direct3D 8 games through Direct3D 9.", license: "BSD 2-Clause", site: "https://github.com/crosire/d3d8to9"),
            Project(name: "GStreamer", by: "The GStreamer project",
                    what: "Audio and video playback inside the Wine engine.", license: "LGPL 2.1",
                    site: "https://gstreamer.freedesktop.org"),
            Project(name: "SDL", by: "Sam Lantinga and contributors",
                    what: "Game controllers inside the Wine engine.", license: "zlib", site: "https://www.libsdl.org"),
            Project(name: "Libraries in the Wine engine", by: "Their many authors",
                    what: "FreeType (fonts), GnuTLS and Nettle (secure connections), ICU (text), Brotli, bzip2, libffi, GMP, libiconv and others.",
                    license: "Various open-source licenses", site: "https://github.com/Sikarugir-App/Engines"),
        ]),
        Group(title: "Fixes and game data", projects: [
            Project(name: "LAV Filters", by: "Hendrik Leppkes (Nevcairiel)",
                    what: "The video and music playback fix.", license: "GPL 2",
                    site: "https://github.com/Nevcairiel/LAVFilters",
                    donate: [("GitHub Sponsors", "https://github.com/sponsors/Nevcairiel")]),
            Project(name: "FFmpeg", by: "The FFmpeg developers",
                    what: "The decoders inside LAV Filters.", license: "LGPL 2.1",
                    site: "https://ffmpeg.org", donate: [("Donate", "https://ffmpeg.org/donations.html")]),
            Project(name: "Winetricks", by: "Austin English and contributors",
                    what: "Recipes for installing Windows components.", license: "LGPL 2.1",
                    site: "https://github.com/Winetricks/winetricks",
                    donate: [("GitHub Sponsors", "https://github.com/sponsors/austin987"), ("Patreon", "https://www.patreon.com/austin987")]),
            Project(name: "umu-protonfixes and umu-database", by: "Open Wine Components",
                    what: "Known per-game fixes and game identifiers.", license: "BSD 2-Clause / GPL 3",
                    site: "https://github.com/Open-Wine-Components"),
            Project(name: "AreWeAntiCheatYet", by: "Its contributors",
                    what: "Which games' anti-cheat works outside Windows.", license: "MIT",
                    site: "https://areweanticheatyet.com"),
            Project(name: "PadSight", by: "Talaria Software LLC; based on VSCView by John Klein (Nielk1)",
                    what: "The Steam Controller (2015) outline the controller overlay draws.", license: "MIT",
                    site: "https://github.com/80sFauxstalgia/padsight",
                    notice: "Copyright (c) 2018-2021 John Klein\nCopyright (c) 2026 Talaria Software LLC\n\n" + mitPermission),
            Project(name: "VSCView", by: "John Klein (Nielk1)",
                    what: "Controller layouts PadSight's outline is based on.", license: "MIT",
                    site: "https://github.com/Nielk1/VSCView"),
            Project(name: "rpc-bridge", by: "EnderIce2 and contributors",
                    what: "Discord Rich Presence for Windows games (optional).", license: "MIT",
                    site: "https://github.com/EnderIce2/rpc-bridge"),
            Project(name: "cabextract", by: "Stuart Caie",
                    what: "Unpacks Microsoft cabinet files.", license: "GPL", site: "https://www.cabextract.org.uk"),
        ]),
        Group(title: "Streams", projects: [
            Project(name: "Moonlight", by: "Cameron Gutman and the Moonlight contributors",
                    what: "moonlight-common-c, the streaming core Streams is built on: the GameStream protocol, pairing, video, sound and input.", license: "GPL 3",
                    site: "https://moonlight-stream.org", donate: [("Donate", "https://moonlight-stream.org/#donate")]),
            Project(name: "ENet", by: "Lee Salzman", what: "Reliable messages over UDP, inside the streaming core.", license: "MIT", site: "http://enet.bespin.org"),
            Project(name: "nanors", by: "Sunshine and Moonlight contributors", what: "Error correction for the video stream.", license: "MIT",
                    site: "https://github.com/sleepybishop/nanors"),
            Project(name: "Mbed TLS", by: "Trusted Firmware", what: "Encryption and pairing with hosts.", license: "Apache 2.0",
                    site: "https://www.trustedfirmware.org/projects/mbed-tls/"),
            Project(name: "Opus", by: "Xiph.Org and contributors", what: "Decodes the stream's sound.", license: "BSD 3-Clause", site: "https://opus-codec.org"),
            Project(name: "Sunshine", by: "LizardByte", what: "The host software Streams connects to (runs on the other computer). Its logo marks Connect to Host.", license: "GPL 3",
                    site: "https://github.com/SunshineStream/Sunshine"),
            Project(name: "chiaki-ng", by: "Street Pea and contributors, continuing Chiaki by Florian Märkl",
                    what: "The PlayStation Remote Play library PS5 and PS4 streams are built on: registration, waking, the stream, controller, haptics, adaptive triggers and voice chat.",
                    license: "AGPL 3 (with an OpenSSL exception)", site: "https://github.com/chiaki-ng/chiaki-ng"),
            Project(name: "nanopb", by: "Petteri Aimonen", what: "Reads and writes Remote Play's protocol messages.", license: "zlib", site: "https://jpa.kapsi.fi/nanopb/"),
            Project(name: "Jerasure and GF-Complete", by: "James S. Plank and contributors", what: "Error correction for PlayStation streams.", license: "BSD 3-Clause",
                    site: "https://github.com/ceph/jerasure"),
            Project(name: "curl", by: "Daniel Stenberg and contributors", what: "Talks to PlayStation Network (HTTPS and WebSockets) for PlayStation streams over the internet.",
                    license: "curl (MIT-style)", site: "https://curl.se"),
            Project(name: "json-c", by: "json-c contributors", what: "Reads PlayStation Network's answers.", license: "MIT", site: "https://github.com/json-c/json-c"),
            Project(name: "miniupnpc", by: "Thomas Bernard and contributors", what: "Asks the router for a temporary port for PlayStation streams over the internet, where it allows that.",
                    license: "BSD 3-Clause", site: "https://miniupnp.tuxfamily.org"),
        ]),
        Group(title: "Game stores", projects: [
            Project(name: "gogdl", by: "Heroic Games Launcher",
                    what: "Downloads GOG games.", license: "GPL 3",
                    site: "https://github.com/Heroic-Games-Launcher/heroic-gogdl",
                    donate: [("Ko-fi", "https://ko-fi.com/heroicgames"), ("Patreon", "https://www.patreon.com/heroicgameslauncher")]),
            Project(name: "Legendary", by: "derrod and contributors",
                    what: "Downloads Epic Games Store games.", license: "GPL 3",
                    site: "https://github.com/derrod/legendary", donate: [("Ko-fi", "https://ko-fi.com/derrod")]),
            Project(name: "Nile", by: "imLinguin and contributors",
                    what: "Downloads Amazon Games titles.", license: "GPL 3",
                    site: "https://github.com/imLinguin/nile", donate: [("Ko-fi", "https://ko-fi.com/imlinguin")]),
        ]),
        Group(title: "Used to build Nokcandu", projects: [
            Project(name: "llvm-mingw", by: "Martin Storsjö",
                    what: "Compiles the Windows half of Nokcandu's Wine driver.", license: "ISC; LLVM: Apache 2.0",
                    site: "https://github.com/mstorsjo/llvm-mingw"),
            Project(name: "Zig", by: "Zig Software Foundation",
                    what: "Builds the borderless-window helper.", license: "MIT",
                    site: "https://ziglang.org", donate: [("Donate", "https://ziglang.org/zsf/")]),
            Project(name: "GNU Bison", by: "The GNU Project",
                    what: "Needed to build Wine.", license: "GPL 3",
                    site: "https://www.gnu.org/software/bison/", donate: [("Donate to the FSF", "https://my.fsf.org/donate")]),
        ]),
    ]

    var body: some View {
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                Text("Nokcandu stands on the work of these open-source projects. If one of them helps you play, consider supporting it.")
                    .foregroundStyle(.secondary)
                ForEach(Self.groups) { g in
                    SettingsSection(title: g.title) {
                        ForEach(Array(g.projects.enumerated()), id: \.element.id) { i, p in
                            if i > 0 { Divider() }
                            row(p)
                        }
                    }
                }
                Text("Nokcandu also downloads some components that aren't open source, from their makers, when a game needs them: Apple's D3DMetal (part of the Sikarugir engine), NVIDIA PhysX, and Microsoft's DirectX and Visual C++ runtimes.")
                    .font(.caption).foregroundStyle(.secondary)
            }
            .padding(20)
        }
    }

    func row(_ p: Project) -> some View {
        HStack(alignment: .top, spacing: 12) {
            VStack(alignment: .leading, spacing: 3) {
                HStack(spacing: 6) {
                    Text(p.name).font(.body.weight(.semibold))
                    Text(p.license).font(.caption2).foregroundStyle(.secondary)
                        .padding(.horizontal, 5).padding(.vertical, 1)
                        .overlay(Capsule().stroke(.secondary.opacity(0.4)))
                }
                Text(p.by).font(.caption).foregroundStyle(.secondary)
                Text(p.what).font(.callout).fixedSize(horizontal: false, vertical: true)
                if let notice = p.notice {
                    DisclosureGroup("License notice") {
                        Text(notice).font(.caption2).foregroundStyle(.secondary).textSelection(.enabled)
                            .fixedSize(horizontal: false, vertical: true).padding(.top, 2)
                    }
                    .font(.caption)
                }
            }
            Spacer(minLength: 8)
            VStack(alignment: .trailing, spacing: 6) {
                if let u = URL(string: p.site) { Link("Website", destination: u) }
                ForEach(p.donate, id: \.1) { d in
                    if let u = URL(string: d.1) {
                        Link(destination: u) { Label(d.0, systemImage: "heart") }
                    }
                }
            }
            .font(.callout)
        }
    }
}
