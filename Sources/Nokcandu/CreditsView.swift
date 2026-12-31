import SwiftUI
import NokcanduAddonKit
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
        Group(title: "Controllers", projects: [
            Project(name: "SDL_GameControllerDB", by: "Sam Lantinga and its contributors",
                    what: "The community list of controller button layouts Nokcandu reads gamepads with.", license: "zlib",
                    site: "https://github.com/mdqinc/SDL_GameControllerDB"),
            Project(name: "PadSight", by: "Talaria Software LLC; based on VSCView by John Klein (Nielk1)",
                    what: "The Steam Controller (2015) outline the controller overlay draws.", license: "MIT",
                    site: "https://github.com/80sFauxstalgia/padsight",
                    notice: "Copyright (c) 2018-2021 John Klein\nCopyright (c) 2026 Talaria Software LLC\n\n" + mitPermission),
            Project(name: "VSCView", by: "John Klein (Nielk1)",
                    what: "Controller layouts PadSight's outline is based on.", license: "MIT",
                    site: "https://github.com/Nielk1/VSCView"),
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
            Project(name: "Sunshine", by: "LizardByte", what: "The host software Streams connects to (runs on the other computer).", license: "GPL 3",
                    site: "https://github.com/SunshineStream/Sunshine"),
            Project(name: "chiaki-ng", by: "Street Pea and contributors, continuing Chiaki by Florian Märkl",
                    what: "The PlayStation Remote Play library PS5 and PS4 streams are built on: registration, waking, the stream, controller, haptics, adaptive triggers and voice chat.",
                    license: "AGPL 3 (with an OpenSSL exception)", site: "https://github.com/chiaki-ng/chiaki-ng"),
            Project(name: "nanopb", by: "Petteri Aimonen", what: "Reads and writes Remote Play's protocol messages.", license: "zlib", site: "https://jpa.kapsi.fi/nanopb/"),
            Project(name: "Jerasure and GF-Complete", by: "James S. Plank and contributors", what: "Error correction for PlayStation streams.", license: "BSD 3-Clause",
                    site: "https://github.com/ceph/jerasure"),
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
