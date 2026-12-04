// SPDX-License-Identifier: GPL-3.0-only
// Adding a PlayStation to Streams, its page, and the parts of a stream profile that differ for a console.
import AppKit
import NokcanduCore
import SwiftUI
import WebKit

// MARK: Adding a console

struct AddPlayStationSheet: View {
    @ObservedObject var c = PlayStationConsoles.shared
    @ObservedObject var m = StreamsModel.shared
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var pin = ""
    @State private var passcode = ""
    @State private var signingIn = false
    @State private var typedAccount = ""
    @State private var showTyped = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if let r = c.registration { registrationView(r) } else { chooser }
        }
        .padding(24)
        .frame(width: 500)
        .onAppear { c.start() }
        .sheet(isPresented: $signingIn) { PSNSignInSheet() }
    }

    private var chooser: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add a PlayStation").font(.title2.bold())
            Text("Stream your PS5 or PS4 to this Mac with Remote Play, using your controller profiles. First, on the console: Settings › System › Remote Play › Enable Remote Play.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Text("Found on this network").font(.headline)
            if c.found.isEmpty {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Looking… (the console must be on, or resting with Remote Play allowed)").foregroundStyle(.secondary) }
            } else {
                VStack(spacing: 6) {
                    ForEach(c.found) { f in
                        let added = !c.newConsoles.contains(f)
                        Button { c.beginRegistration(f) } label: {
                            HStack {
                                Image(systemName: "playstation.logo").font(.title2).frame(width: 30)
                                VStack(alignment: .leading) {
                                    Text(f.name)
                                    Text("\(f.model) · \(f.address) · \(f.stateText)").font(.caption).foregroundStyle(.secondary)
                                }
                                Spacer()
                                if added { Text("Added").font(.caption).foregroundStyle(.secondary) }
                                Image(systemName: "chevron.right").foregroundStyle(.tertiary)
                            }
                            .contentShape(Rectangle())
                        }
                        .buttonStyle(.plain).padding(8)
                        .background(Color.secondary.opacity(0.08), in: RoundedRectangle(cornerRadius: 8))
                        .help(added ? "Already in Streams. Choose it to register this Mac again." : "Set up Remote Play with \(f.name).")
                    }
                }
            }
            Divider()
            Text("Not listed? Type its address").font(.headline)
            HStack {
                TextField("The console's IP address, e.g. 192.168.1.30", text: $address).textFieldStyle(.roundedBorder).onSubmit(look)
                Button("Look", action: look).disabled(address.trimmingCharacters(in: .whitespaces).isEmpty)
            }
            Text("The console shows its address under Settings › Network › Connection Status.").font(.caption).foregroundStyle(.secondary)
            HStack { Spacer(); Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction) }
        }
    }

    private func look() { c.look(at: address) }

    @ViewBuilder private func registrationView(_ r: PlayStationConsoles.Registration) -> some View {
        switch r.stage {
        case .done(let id):
            VStack(alignment: .leading, spacing: 12) {
                Label("\(r.console.name) is ready", systemImage: "checkmark.circle.fill").font(.title2.bold()).foregroundStyle(.green)
                Text("A stream profile named Home is set up for it: 1080p at 60 fps with the lowest-latency picture. Choose a controller profile for it there, then press Stream.")
                    .fixedSize(horizontal: false, vertical: true)
                HStack {
                    Spacer()
                    Button("Done") { c.registration = nil; m.selectedHost = id; dismiss() }.keyboardShortcut(.defaultAction)
                }
            }
        default:
            VStack(alignment: .leading, spacing: 14) {
                HStack(spacing: 10) {
                    Image(systemName: "playstation.logo").font(.largeTitle)
                    VStack(alignment: .leading) {
                        Text("Set Up \(r.console.name)").font(.title2.bold())
                        Text("\(r.console.model) · \(r.console.address) · \(r.console.stateText)").foregroundStyle(.secondary)
                    }
                }
                if r.console.state == 2 {
                    SettingNote("The console is resting. Turn it on with its power button to register (after that, Nokcandu can wake it).", warning: true)
                }
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("1. Your PlayStation Network account").font(.headline)
                        if let id = c.accountID {
                            HStack {
                                Label("Signed in", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                                Text("account ID \(id.base64EncodedString())").font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                                Spacer()
                                Button("Use Another Account") { c.accountID = nil }
                            }
                        } else {
                            Text("Sign in with the account you use on this console. Nokcandu only reads the account's ID (what Remote Play links to); your password goes to Sony, not Nokcandu.")
                                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            Button("Sign In with PlayStation Network…") { signingIn = true }.buttonStyle(.borderedProminent)
                            DisclosureGroup("Or enter the account ID", isExpanded: $showTyped) {
                                HStack {
                                    TextField("Account ID (base64, from another Remote Play app)", text: $typedAccount).textFieldStyle(.roundedBorder)
                                    Button("Use") { c.accountID = PlayStationAccount.bytes(typedAccount) }
                                        .disabled(PlayStationAccount.bytes(typedAccount) == nil)
                                }
                            }
                            .font(.caption)
                        }
                    }
                    .padding(6).frame(maxWidth: .infinity, alignment: .leading)
                }
                GroupBox {
                    VStack(alignment: .leading, spacing: 8) {
                        Text("2. The console's PIN").font(.headline)
                        Text("On the console: Settings › System › Remote Play › Link Device. Type the 8-digit number it shows.")
                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                        TextField("12345678", text: $pin).textFieldStyle(.roundedBorder).font(.title3.monospacedDigit()).frame(maxWidth: 200)
                        SecureField("Console login passcode (only if you set one)", text: $passcode).textFieldStyle(.roundedBorder).frame(maxWidth: 320)
                    }
                    .padding(6).frame(maxWidth: .infinity, alignment: .leading)
                }
                if case .failed(let why) = r.stage { SettingNote(why, warning: true) }
                HStack {
                    Button("Back") { c.cancelRegistration() }
                    Spacer()
                    if r.stage == .working { ProgressView().controlSize(.small); Text("Registering…").foregroundStyle(.secondary) }
                    Button("Register") { c.register(pin: pin, passcode: passcode) }
                        .keyboardShortcut(.defaultAction)
                        .disabled(c.accountID == nil || pin.filter(\.isNumber).count != 8 || r.stage == .working)
                }
            }
        }
    }
}

/// Sony's own sign-in page; Nokcandu reads only the code Sony gives back, then the account's ID with it.
struct PSNSignInSheet: View {
    @Environment(\.dismiss) private var dismiss
    @State private var error: String?
    @State private var working = false

    var body: some View {
        VStack(spacing: 0) {
            HStack {
                Text("Sign in to PlayStation Network").font(.headline)
                Spacer()
                if working { ProgressView().controlSize(.small) }
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(12)
            if let error { SettingNote(error, warning: true).padding(.horizontal, 12) }
            PSNWebView { code in
                working = true
                Task { @MainActor in
                    do {
                        PlayStationConsoles.shared.accountID = try await PlayStationAccount.accountID(code: code)
                        dismiss()
                    } catch {
                        self.error = error.localizedDescription
                        working = false
                    }
                }
            }
        }
        .frame(width: 520, height: 680)
    }
}

private struct PSNWebView: NSViewRepresentable {
    let gotCode: (String) -> Void
    func makeCoordinator() -> Coordinator { Coordinator(gotCode: gotCode) }
    func makeNSView(context: Context) -> WKWebView {
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()        // nothing of the sign-in is kept
        let w = WKWebView(frame: .zero, configuration: cfg)
        w.navigationDelegate = context.coordinator
        w.load(URLRequest(url: PlayStationAccount.signInURL))
        return w
    }
    func updateNSView(_ nsView: WKWebView, context: Context) {}
    final class Coordinator: NSObject, WKNavigationDelegate {
        let gotCode: (String) -> Void
        private var done = false
        init(gotCode: @escaping (String) -> Void) { self.gotCode = gotCode }
        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            if let url = action.request.url, let code = PlayStationAccount.code(fromRedirect: url) {
                decisionHandler(.cancel)
                if !done { done = true; gotCode(code) }
                return
            }
            decisionHandler(.allow)
        }
    }
}

// MARK: A console's page

struct PlayStationHostSummary: View {
    let host: StreamHost
    @ObservedObject var m = StreamsModel.shared
    @ObservedObject var c = PlayStationConsoles.shared
    @State private var confirmRemove = false

    var body: some View {
        let found = c.console(for: host)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 16) {
                    Image(systemName: "playstation.logo").font(.system(size: 44)).foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(host.name).font(.largeTitle.bold())
                        Text("\(host.playstation?.modelName ?? "PlayStation") · \(found?.stateText ?? "Not found on this network")").foregroundStyle(.secondary)
                    }
                }
                HStack {
                    if host.isPaired { Button("Add Stream Profile") { m.addProfile(to: host.id) }.buttonStyle(.borderedProminent) }
                    if found?.state != 1 { Button("Wake Up") { c.wake(host) }.disabled(!host.isPaired) }
                    Button("Register Again…") {
                        let f = found ?? .init(address: host.candidates().first ?? "", name: host.name, ps5: host.playstation?.ps5 ?? true, state: 0,
                                               consoleID: host.playstation?.consoleID ?? "", systemVersion: host.playstation?.systemVersion ?? "", runningApp: nil)
                        c.beginRegistration(f); c.showAdd = true
                    }
                    Spacer()
                    Button("Remove Console…", role: .destructive) { confirmRemove = true }.disabled(m.running?.hostID == host.id)
                }
                .confirmationDialog("Remove \(host.name)?", isPresented: $confirmRemove) {
                    Button("Remove Console and Its Stream Profiles", role: .destructive) { m.removeHost(host.id) }
                } message: { Text("Its stream profiles and Remote Play keys are removed. To use it again, add it and register again.") }
                if !host.isPaired { SettingNote("Register this Mac with \(host.name) to stream.", warning: true) }
                StreamQuietNotice()
                SettingsSection(title: "Console") {
                    LabeledContent("Model", value: host.playstation?.modelName ?? "—")
                    LabeledContent("System software", value: found?.systemVersion ?? host.playstation?.systemVersion ?? "—")
                    LabeledContent("Address", value: found?.address ?? host.localAddress ?? host.manualAddress ?? "—")
                    LabeledContent("Registered", value: host.playstation?.registered?.formatted(date: .abbreviated, time: .shortened) ?? "—")
                }
                SettingsSection(title: "On the console", info: "Remote Play's own settings, which decide whether Nokcandu can wake the console and connect.") {
                    SettingNote("Settings › System › Remote Play: Enable Remote Play on.")
                    SettingNote("Settings › System › Power Saving › Features Available in Rest Mode: Stay Connected to the Internet and Enable Turning On PS5 from Network on, so Nokcandu can wake it from rest.")
                    SettingNote("Remote Play takes one controller. Friends playing with you on the same console connect their controllers to the console itself; online play and voice chat work as usual.")
                }
            }
            .padding(28).frame(maxWidth: 720, alignment: .leading)
            .frame(maxWidth: .infinity)
        }
    }
}

// MARK: A console's stream profile

extension StreamProfileEditor {
    var playStationPictureSection: some View {
        let ps5 = host.playstation?.ps5 ?? true
        let size = PlayStationVideo.size(for: profile.video, ps5: ps5)
        return SettingsSection(title: "Picture", info: "Remote Play sends at most 1080p at 60 fps; these are the sizes and rates the console offers. The rest is Nokcandu's picture, the same as for any stream: Metal with V-sync off and each frame shown the moment it's decoded is the lowest latency.") {
            SettingRow(title: "Resolution") {
                Picker("Resolution", selection: Binding(get: { size.height }, set: { h in
                    let s = PlayStationVideo.sizes.first { $0.height == h }!
                    profile.video.width = s.width; profile.video.height = s.height
                })) { ForEach(PlayStationVideo.sizes, id: \.height) { Text($0.name).tag($0.height) } }
                .labelsHidden().pickerStyle(.segmented).frame(maxWidth: 320)
            }
            SettingRow(title: "Frame rate") {
                Picker("Frame rate", selection: Binding(get: { PlayStationVideo.fps(for: profile.video) }, set: { profile.video.fps = $0 })) {
                    ForEach(PlayStationVideo.frameRates, id: \.self) { Text("\($0) fps").tag($0) }
                }
                .labelsHidden().pickerStyle(.segmented).frame(maxWidth: 160)
            }
            if ps5 {
                SettingRow(title: "Codec", info: "HEVC looks better for the same bitrate and this Mac decodes it in hardware. H.264 is there for comparison.") {
                    Picker("Codec", selection: Binding(get: { profile.video.codec == .h264 ? StreamProfile.Video.Codec.h264 : .hevc }, set: { profile.video.codec = $0 })) {
                        Text("HEVC (H.265)").tag(StreamProfile.Video.Codec.hevc); Text("H.264").tag(StreamProfile.Video.Codec.h264)
                    }
                    .labelsHidden().pickerStyle(.segmented).frame(maxWidth: 240)
                }
                if profile.video.codec != .h264 {
                    SettingToggle(title: "HDR", isOn: $profile.video.hdr)
                }
            }
            SettingRow(title: "Bitrate", info: "Unset uses Sony's own for the resolution (15 Mbit/s at 1080p). Higher is sharper if your network keeps up; the console lowers it itself when it can't.") {
                HStack {
                    Slider(value: Binding(get: { Double(PlayStationVideo.bitrate(for: profile.video, ps5: ps5)) / 1000 },
                                          set: { profile.video.bitrateKbps = Int(($0 * 1000).rounded()) }),
                           in: Double(PlayStationVideo.bitrateRange.lowerBound) / 1000...Double(PlayStationVideo.bitrateRange.upperBound) / 1000, step: 1)
                    Text("\(PlayStationVideo.bitrate(for: profile.video, ps5: ps5) / 1000) Mbit/s").monospacedDigit().frame(width: 80, alignment: .trailing)
                    if profile.video.bitrateKbps != nil { Button("Automatic") { profile.video.bitrateKbps = nil }.controlSize(.small) }
                }
                .frame(maxWidth: 420)
            }
            SettingRow(title: "Renderer") {
                Picker("Renderer", selection: $profile.video.renderer) { ForEach(StreamProfile.Video.Renderer.allCases, id: \.self) { Text($0.title).tag($0) } }
                    .labelsHidden().frame(maxWidth: 260)
            }
            if profile.video.renderer == .metal { SettingToggle(title: "V-sync", isOn: $profile.video.vsync) }
            SettingRow(title: "Pacing") {
                Picker("Pacing", selection: $profile.video.pacing) { ForEach(StreamProfile.Video.Pacing.allCases, id: \.self) { Text($0.title).tag($0) } }
                    .labelsHidden().pickerStyle(.segmented).frame(maxWidth: 360)
            }
            SettingToggle(title: "Full screen", isOn: $profile.window.fullScreen)
            let lowest = profile.video.renderer == .metal && !profile.video.vsync && profile.video.pacing == .lowestLatency
            if !lowest {
                Button("Use Lowest Latency") {
                    profile.video.renderer = .metal; profile.video.vsync = false; profile.video.pacing = .lowestLatency; profile.video.frameBuffer = nil
                }
            }
        }
    }

    var playStationMicrophoneSection: some View {
        SettingsSection(title: "Microphone", info: "Your voice to the console, for party and game chat, as a headset on a controller would. Mute and unmute during a stream from the Streams menu (Mute or Unmute the Microphone).") {
            SettingToggle(title: "Send my microphone to the console", isOn: $profile.audio.microphone)
            SettingRow(title: "Microphone") {
                Picker("Microphone", selection: $profile.audio.microphoneDevice) {
                    Text("The Mac's default input").tag(String?.none)
                    ForEach(StreamVBANSender.microphones(), id: \.id) { m in Text(m.name).tag(Optional(m.id)) }
                }
                .labelsHidden().frame(maxWidth: 260)
            }
            SettingNote("Off at the start of a stream unless the switch above is on; either way you can turn it on or off while streaming.")
        }
    }
}
