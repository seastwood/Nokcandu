// SPDX-License-Identifier: GPL-3.0-only
// Adding a PlayStation to Streams, its page, and the parts of a stream profile that differ for a console.
import AppKit
import NokcanduCore
import NokcanduRemotePlay
import SwiftUI
import WebKit

// MARK: Risk notice

/// Nokcandu's Remote Play isn't Sony's, and Sony's terms let it act against an account or console. Shown once, before
/// the first console is added (and on a console's page for anyone who added one before the notice existed).
enum PlayStationRisk {
    static let key = "playstationRiskAcknowledged"
    static let title = "Before you use PlayStation Remote Play"
    static let summary = "Nokcandu's Remote Play isn't made, endorsed or approved by Sony. It's an independent, open-source reimplementation (from chiaki-ng). Sony's PS5 System Software License Agreement doesn't allow unauthorized software to be used with the console, and Sony can restrict, suspend or ban a PlayStation Network account, and the console itself, for breaking its terms, with or without notice."
    static let psn = "Signing in to PlayStation Network and streaming over the internet carry the most risk: they use Sony's servers, and Nokcandu identifies itself to them as Sony's own PS Remote Play app. Streaming only on your home network, with your account ID typed in instead of signing in, never contacts Sony's servers."
    static let closing = "Use it only if you accept that risk."
    /// Short note beside each part that talks to Sony's servers.
    static let serverNote = "Uses Sony's servers as Sony's own PS Remote Play app, which Sony hasn't approved for other apps. This carries more risk to your PSN account and console than streaming on your home network."
}

struct PlayStationRiskNotice: View {
    var onCancel: (() -> Void)?
    @AppStorage(PlayStationRisk.key) private var acknowledged = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(PlayStationRisk.title, systemImage: "exclamationmark.triangle.fill").font(.headline).foregroundStyle(.orange)
            ForEach([PlayStationRisk.summary, PlayStationRisk.psn, PlayStationRisk.closing], id: \.self) {
                Text($0).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                if let onCancel { Button("Cancel", action: onCancel).keyboardShortcut(.cancelAction) }
                Button("I Understand") { acknowledged = true }.buttonStyle(.borderedProminent)
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.1)))
    }
}

// MARK: Adding a console

struct AddPlayStationSheet: View {
    @ObservedObject var c = PlayStationConsoles.shared
    @ObservedObject var m = StreamsModel.shared
    @Environment(\.dismiss) private var dismiss
    @State private var address = ""
    @State private var pin = ""
    @State private var passcode = ""
    @State private var signingIn = false
    @State private var signInMode = PSNSignInSheet.Mode.here
    @State private var typedAccount = ""
    @State private var showTyped = false
    @State private var fromPSN = false
    @AppStorage(PlayStationRisk.key) private var riskAcknowledged = false

    var body: some View {
        VStack(alignment: .leading, spacing: 16) {
            if !riskAcknowledged {
                Text("Add a PlayStation").font(.title2.bold())
                PlayStationRiskNotice(onCancel: { if c.registration != nil { c.cancelRegistration() }; dismiss() })
            } else if let r = c.registration { registrationView(r) } else { chooser }
        }
        .padding(24)
        .frame(width: 500)
        .onAppear { c.start() }
        .sheet(isPresented: $signingIn) { PSNSignInSheet(mode: signInMode) }
        .sheet(isPresented: $fromPSN, onDismiss: { if m.selectedHost.map({ m.host($0)?.isPlayStation == true }) == true, c.registration == nil { dismiss() } }) {
            PSNConsolesSheet(hostID: nil)
        }
    }

    private var chooser: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Add a PlayStation").font(.title2.bold())
            Text("Stream your PS5 or PS4 to this Mac with Remote Play, using your controller profiles. First, on the console: Settings › System › Remote Play › Enable Remote Play.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            Text("Found on this network").font(.headline)
            if c.localNetworkBlocked {
                VStack(alignment: .leading, spacing: 6) {
                    SettingNote("macOS is blocking Nokcandu from devices on your network, so it can't see consoles. Turn on Nokcandu in System Settings › Privacy & Security › Local Network.", warning: true)
                    Button("Open Local Network Settings") {
                        NSWorkspace.shared.open(URL(string: "x-apple.systempreferences:com.apple.preference.security?Privacy_LocalNetwork")!)
                    }
                }
            }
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
            Divider()
            Text("Away from the console?").font(.headline)
            Text("Add it from your PlayStation Network account and stream over the internet. No port forwarding: PSN introduces this Mac and the console, and the stream goes directly between them.")
                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            SettingNote(PlayStationRisk.serverNote, warning: true)
            Button("Add from PlayStation Network…") { fromPSN = true }
            HStack { StreamLogButton(); Spacer(); Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction) }
        }
    }

    private func look() { c.look(at: address) }

    private func useTyped() {
        guard let id = PlayStationAccount.bytes(typedAccount) else { return }
        StreamLog.shared.add("Remote Play: account ID entered by hand")
        c.accountID = id
    }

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
                                let fromSignIn = PlayStationPSN.load().accountIDBytes == id
                                Label(fromSignIn ? "Signed in" : "Account ID entered", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                                Text(id.base64EncodedString()).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                                Spacer()
                                Button("Change…") { c.accountID = nil; typedAccount = "" }
                            }
                        } else {
                            Text("Sign in with the account you use on this console. Your password goes to Sony, not Nokcandu. Nokcandu keeps the account's ID (what Remote Play links to) and the sign-in Sony gives back, readable only by you, for Remote Play over the internet.")
                                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            SettingNote("Signing in uses Sony's servers as Sony's own PS Remote Play app, which Sony hasn't approved for other apps, so it carries more risk to your PSN account and console. Streaming only on your home network doesn't need it: enter the account ID instead.", warning: true)
                            HStack {
                                Button("Sign In with PlayStation Network…") { signInMode = .here; signingIn = true }.buttonStyle(.borderedProminent)
                                Button("Use Your Browser…") { signInMode = .browser; signingIn = true }
                                    .help("Sign in on Sony's page in your own browser (passkeys, two-step verification and password managers work there), then paste the address it ends on.")
                            }
                            DisclosureGroup("Or enter the account ID", isExpanded: $showTyped) {
                                VStack(alignment: .leading, spacing: 4) {
                                    HStack {
                                        TextField("Account ID, e.g. x5/Ab0xnI3w=", text: $typedAccount).textFieldStyle(.roundedBorder)
                                            .onSubmit(useTyped)
                                        Button("Use", action: useTyped).disabled(PlayStationAccount.bytes(typedAccount) == nil)
                                    }
                                    switch PlayStationAccount.entry(typedAccount) {
                                    case .empty:
                                        Text("The 12-character code other Remote Play apps show (ending in =), or Sony's long numeric user ID. Not the online ID (your PSN name).")
                                            .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                                    case .valid:
                                        Label("Looks right. Press Use.", systemImage: "checkmark.circle").font(.caption).foregroundStyle(.green)
                                    case .problem(let why):
                                        SettingNote(why, warning: true)
                                    }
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
                if case .failed(let why) = r.stage {
                    HStack(alignment: .top) { SettingNote(why, warning: true); Spacer(); StreamLogButton() }
                }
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

/// Signing in to PlayStation Network, two ways: Sony's page here, or Sony's page in the user's own browser (for
/// passkeys, two-step verification, password managers, or whenever the page here stops with an error) with the
/// address it ends on pasted back. Either way Nokcandu reads only the code Sony gives back, then the account's ID with
/// it, and keeps the sign-in (tokens, owner-only) for Remote Play over the internet. The log gets what happened (pages'
/// paths and HTTP statuses, never addresses' queries, codes or tokens).
struct PSNSignInSheet: View {
    enum Mode { case here, browser }
    @Environment(\.dismiss) private var dismiss
    @State var mode: Mode = .here
    @State private var error: String?
    @State private var working = false
    @State private var loading = true
    @State private var sonyError: String?
    @State private var reload = 0
    @State private var popups = 0
    @State private var closePopup = 0
    @State private var pasted = ""
    @State private var used = Set<String>()
    @State private var openedBrowser = false

    var body: some View {
        VStack(spacing: 0) {
            HStack(spacing: 8) {
                if mode == .here, popups > 0 { Button("Back") { closePopup += 1 }.help("Close the window Sony opened") }
                Text(mode == .here ? "Sign in to PlayStation Network" : "Sign in with your browser").font(.headline)
                Spacer()
                if working || (mode == .here && loading) { ProgressView().controlSize(.small) }
                if mode == .here { Button("Reload") { start() }.help("Start Sony's sign-in again") }
                Button("Cancel") { PSNSignInLog.add("cancelled"); dismiss() }.keyboardShortcut(.cancelAction)
            }
            .padding(12)
            if let note = error ?? sonyError {
                VStack(alignment: .leading, spacing: 6) {
                    SettingNote(note, warning: true)
                    HStack {
                        if mode == .here { Button("Sign In with Your Browser Instead") { switchToBrowser() }.buttonStyle(.borderedProminent) }
                        Spacer()
                        StreamLogButton()
                    }
                }
                .padding(.horizontal, 12).padding(.bottom, 8)
            }
            switch mode {
            case .here:
                PSNWebView(reload: reload, closePopup: closePopup) { event in handle(event) }
                HStack(spacing: 6) {
                    Text("Passkey, security key or two-step sign-in not working here?").font(.caption).foregroundStyle(.secondary)
                    Button("Use Your Browser") { switchToBrowser() }.buttonStyle(.link).font(.caption)
                    Spacer()
                }
                .padding(.horizontal, 12).padding(.vertical, 8)
            case .browser:
                browserSteps
            }
        }
        .frame(width: 540, height: mode == .here ? 700 : 560)
        .onAppear { PSNSignInLog.add(mode == .here ? "started (page in Nokcandu)" : "started (in the browser)") }
    }

    // MARK: In the browser

    private var browserApp: String {
        NSWorkspace.shared.urlForApplication(toOpen: URL(string: "https://www.playstation.com")!)
            .flatMap { FileManager.default.displayName(atPath: $0.path).replacingOccurrences(of: ".app", with: "") } ?? "your browser"
    }

    private var browserSteps: some View {
        let state = PlayStationAccount.pasted(pasted)
        return ScrollView {
            VStack(alignment: .leading, spacing: 16) {
                step(1, "Sign in on Sony's page") {
                    Text("Opens Sony's own sign-in in \(browserApp). Passkeys, security keys, two-step verification and password managers all work there.")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                    Button(openedBrowser ? "Open Sony's Sign-In Again" : "Open Sony's Sign-In in \(browserApp)") {
                        openedBrowser = true
                        PSNSignInLog.add("opened Sony's sign-in in the browser")
                        NSWorkspace.shared.open(PlayStationAccount.signInURL)
                    }
                    .buttonStyle(.borderedProminent)
                }
                step(2, "Copy the address you land on") {
                    Text("After signing in, the browser shows a blank or “page not found” page at remoteplay.dl.playstation.net. That's expected: its address holds the sign-in code. Click the address bar (or press ⌘L), then copy it (⌘C).")
                        .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                }
                step(3, "Paste it here") {
                    HStack {
                        TextField("https://remoteplay.dl.playstation.net/remoteplay/redirect?code=…", text: $pasted)
                            .textFieldStyle(.roundedBorder).disabled(working)
                            .onSubmit { useIfReady() }
                        Button("Paste") {
                            if let s = NSPasteboard.general.string(forType: .string) { pasted = s }
                        }
                        .disabled(working)
                    }
                    switch state {
                    case .empty:
                        Text("Nokcandu continues as soon as the address is pasted. The code works once, for a few minutes.").font(.caption).foregroundStyle(.secondary)
                    case .code:
                        if working { Label("Signing in…", systemImage: "hourglass").font(.caption).foregroundStyle(.secondary) }
                    case .refused(let why), .problem(let why):
                        SettingNote(why, warning: true)
                    }
                }
                HStack {
                    Button("Sign In Here Instead") { mode = .here; error = nil; sonyError = nil; start() }.buttonStyle(.link)
                    Spacer()
                }
            }
            .padding(16)
        }
        .onChange(of: pasted) { useIfReady() }
    }

    private func step<C: View>(_ n: Int, _ title: String, @ViewBuilder _ content: () -> C) -> some View {
        HStack(alignment: .top, spacing: 10) {
            Text("\(n)").font(.headline.monospacedDigit()).frame(width: 24, height: 24)
                .background(Color.accentColor.opacity(0.2), in: Circle())
            VStack(alignment: .leading, spacing: 6) { Text(title).font(.headline); content() }
            Spacer(minLength: 0)
        }
    }

    private func useIfReady() {
        switch PlayStationAccount.pasted(pasted) {
        case .code(let code):
            guard !working, !used.contains(code) else { return }
            used.insert(code)
            PSNSignInLog.add("got a sign-in code from the pasted address")
            exchange(code)
        case .refused(let why):
            PSNSignInLog.add("the pasted address says Sony stopped: \(why)")
        case .problem, .empty: break
        }
    }

    private func switchToBrowser() {
        PSNSignInLog.add("switched to signing in with the browser")
        error = nil; sonyError = nil; mode = .browser
    }

    // MARK: Here

    private func start() {
        error = nil; sonyError = nil; popups = 0; loading = true; reload += 1
    }

    private func handle(_ e: PSNWebView.Event) {
        switch e {
        case .loading(let l): loading = l
        case .popups(let n): popups = n
        case .code(let code):
            PSNSignInLog.add("got a sign-in code from Sony's redirect")
            exchange(code)
        case .refused(let why):
            PSNSignInLog.add("Sony's redirect says it stopped: \(why)")
            error = why
        case .failedToLoad(let why):
            error = "Sony's sign-in page didn't load (\(why)). Check the internet connection, then Reload, or sign in with your browser."
        case .sonyError(let detail):
            sonyError = "Sony's page stopped with an error\(detail.map { " (\($0))" } ?? ""). This happens to some accounts inside apps, often with passkeys or two-step verification. Signing in with your browser works around it and takes a minute."
        }
    }

    private func exchange(_ code: String) {
        working = true
        error = nil
        Task { @MainActor in
            do {
                PlayStationConsoles.shared.accountID = try await PlayStationAccount.accountID(code: code)
                PSNSignInLog.add("signed in; the account ID was read and kept")
                dismiss()
            } catch {
                PSNSignInLog.add("couldn't finish: \(error.localizedDescription)")
                self.error = error.localizedDescription
                working = false
            }
        }
    }
}

/// Sign-in steps in Streams.log: what Sony's pages did (host, path, HTTP status), never queries, codes or tokens.
enum PSNSignInLog {
    static func add(_ s: String) { StreamLog.shared.add("PSN sign-in: " + s) }
    static func page(_ url: URL?) -> String { url.map { ($0.host ?? "?") + $0.path } ?? "?" }
}

private struct PSNWebView: NSViewRepresentable {
    enum Event { case loading(Bool), popups(Int), code(String), refused(String), failedToLoad(String), sonyError(String?) }
    let reload: Int
    let closePopup: Int
    let events: (Event) -> Void

    func makeCoordinator() -> Coordinator { Coordinator(events: events) }

    func makeNSView(context: Context) -> NSView {
        let container = NSView()
        let c = context.coordinator
        c.container = container
        let cfg = WKWebViewConfiguration()
        cfg.websiteDataStore = .nonPersistent()        // nothing of the sign-in is kept
        cfg.userContentController.addUserScript(WKUserScript(source: Coordinator.watchScript, injectionTime: .atDocumentEnd, forMainFrameOnly: true))
        cfg.userContentController.add(WeakScriptHandler(c), name: "nokPSN")
        c.main = c.add(configuration: cfg)
        c.reload = reload; c.closePopup = closePopup
        c.start()
        return container
    }

    func updateNSView(_ v: NSView, context: Context) {
        let c = context.coordinator
        if c.reload != reload { c.reload = reload; c.start() }
        if c.closePopup != closePopup { c.closePopup = closePopup; c.closeTopPopup() }
    }

    static func dismantleNSView(_ v: NSView, coordinator: Coordinator) { coordinator.tearDown() }

    /// Safari's own description of itself: Sony's sign-in treats an unknown embedded browser differently.
    static var userAgent: String {
        let v = ["/Applications/Safari.app", "/System/Cryptexes/App/System/Applications/Safari.app"].lazy
            .compactMap { Bundle(path: $0)?.infoDictionary?["CFBundleShortVersionString"] as? String }.first ?? "26.0"
        return "Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/605.1.15 (KHTML, like Gecko) Version/\(v) Safari/605.1.15"
    }

    final class WeakScriptHandler: NSObject, WKScriptMessageHandler {
        weak var target: Coordinator?
        init(_ t: Coordinator) { target = t }
        func userContentController(_ u: WKUserContentController, didReceive m: WKScriptMessage) { MainActor.assumeIsolated { target?.script(m.body) } }
    }

    @MainActor final class Coordinator: NSObject, WKNavigationDelegate, WKUIDelegate {
        let events: (Event) -> Void
        weak var container: NSView?
        var main: WKWebView?
        private var popups: [WKWebView] = []
        var reload = 0, closePopup = 0
        private var done = false
        private var reportedSonyError = false
        init(events: @escaping (Event) -> Void) { self.events = events }

        /// Watches Sony's page for its error message (it can appear without a new page loading) and reports the
        /// message's error code if it shows one. Only the code leaves the page, never the page's text.
        static let watchScript = """
        (function(){ if (window.__nokWatch) return; window.__nokWatch = 1; var sent = false, t = 0;
          function check(){ if (sent || !document.body) return; var s = document.body.innerText || '';
            if (/something went wrong|an error (has )?occurred|unable to sign in/i.test(s)) { sent = true;
              var m = s.match(/(?:error code|code)[:：\\s]*([A-Z0-9][A-Z0-9-]{2,15})/i);
              window.webkit.messageHandlers.nokPSN.postMessage(m ? m[1] : ''); } }
          new MutationObserver(function(){ clearTimeout(t); t = setTimeout(check, 400); })
            .observe(document.documentElement, {childList: true, subtree: true, characterData: true});
          check(); })();
        """

        func add(configuration: WKWebViewConfiguration) -> WKWebView {
            let w = WKWebView(frame: container?.bounds ?? .zero, configuration: configuration)
            w.autoresizingMask = [.width, .height]
            w.customUserAgent = PSNWebView.userAgent
            w.navigationDelegate = self
            w.uiDelegate = self
            container?.addSubview(w)
            return w
        }

        func start() {
            for p in popups { p.removeFromSuperview() }
            popups = []
            events(.popups(0))
            done = false; reportedSonyError = false
            PSNSignInLog.add("opening Sony's sign-in (en_US)")
            main?.load(URLRequest(url: PlayStationAccount.signInURL))
        }

        func closeTopPopup() {
            guard let p = popups.popLast() else { return }
            p.removeFromSuperview()
            events(.popups(popups.count))
        }

        func tearDown() {
            main?.configuration.userContentController.removeScriptMessageHandler(forName: "nokPSN")
            for w in popups + [main].compactMap({ $0 }) { w.stopLoading(); w.navigationDelegate = nil; w.uiDelegate = nil }
        }

        func script(_ body: Any) {
            guard !reportedSonyError else { return }
            reportedSonyError = true
            let raw = (body as? String) ?? ""
            let code = raw.allSatisfy({ $0.isASCII && ($0.isLetter || $0.isNumber || $0 == "-") }) && !raw.isEmpty ? raw : nil
            PSNSignInLog.add("Sony's page shows an error" + (code.map { " (code \($0))" } ?? "") + " on \(PSNSignInLog.page(main?.url))")
            events(.sonyError(code.map { "code \($0)" }))
        }

        func webView(_ webView: WKWebView, decidePolicyFor action: WKNavigationAction, decisionHandler: @escaping @MainActor (WKNavigationActionPolicy) -> Void) {
            if let url = action.request.url, let r = PlayStationAccount.redirect(url) {
                decisionHandler(.cancel)
                guard !done else { return }
                switch r {
                case .code(let c): done = true; events(.code(c))
                case .refused(let why), .problem(let why): events(.refused(why))
                case .empty: break
                }
                return
            }
            // Encrypted pages only (Sony's sign-in is all HTTPS): nothing typed here can go out unencrypted.
            if let scheme = action.request.url?.scheme?.lowercased(), scheme != "https", scheme != "about", scheme != "blob", scheme != "data" {
                PSNSignInLog.add("blocked a non-HTTPS page (\(scheme))")
                decisionHandler(.cancel)
                return
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, decidePolicyFor response: WKNavigationResponse, decisionHandler: @escaping @MainActor (WKNavigationResponsePolicy) -> Void) {
            if response.isForMainFrame, let http = response.response as? HTTPURLResponse, http.statusCode >= 400 {
                PSNSignInLog.add("\(PSNSignInLog.page(http.url)) answered HTTP \(http.statusCode)")
            }
            decisionHandler(.allow)
        }

        func webView(_ webView: WKWebView, didStartProvisionalNavigation navigation: WKNavigation!) { if webView === main { events(.loading(true)) } }

        func webView(_ webView: WKWebView, didFinish navigation: WKNavigation!) {
            if webView === main { events(.loading(false)) }
            PSNSignInLog.add("showed \(PSNSignInLog.page(webView.url))")
        }

        func webView(_ webView: WKWebView, didFailProvisionalNavigation navigation: WKNavigation!, withError error: Error) { failed(webView, error) }
        func webView(_ webView: WKWebView, didFail navigation: WKNavigation!, withError error: Error) { failed(webView, error) }

        private func failed(_ webView: WKWebView, _ error: Error) {
            if webView === main { events(.loading(false)) }
            let e = error as NSError
            // Cancelled here (the redirect is caught before it loads) or replaced by the next page: not failures.
            if e.code == NSURLErrorCancelled || (e.domain == "WebKitErrorDomain" && e.code == 102) { return }
            PSNSignInLog.add("a page didn't load (\(e.domain) \(e.code))")
            if webView === main, !done { events(.failedToLoad(e.localizedDescription)) }
        }

        func webViewWebContentProcessDidTerminate(_ webView: WKWebView) {
            PSNSignInLog.add("the page's web process stopped; reloading")
            if webView === main { start() }
        }

        // Windows Sony opens (some sign-in steps do): shown over the page, closed when Sony closes them or with Back.
        func webView(_ webView: WKWebView, createWebViewWith configuration: WKWebViewConfiguration, for action: WKNavigationAction, windowFeatures: WKWindowFeatures) -> WKWebView? {
            let w = add(configuration: configuration)
            popups.append(w)
            PSNSignInLog.add("Sony opened a window (\(PSNSignInLog.page(action.request.url)))")
            events(.popups(popups.count))
            return w
        }

        func webViewDidClose(_ webView: WKWebView) {
            if webView === main {
                // Sony's own close button (its page is made for a pop-up window): start over rather than leave it blank.
                PSNSignInLog.add("Sony's page closed itself; starting again")
                start()
                return
            }
            guard let i = popups.firstIndex(where: { $0 === webView }) else { return }
            popups.remove(at: i).removeFromSuperview()
            events(.popups(popups.count))
        }

        func webView(_ webView: WKWebView, runJavaScriptAlertPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor () -> Void) {
            let a = NSAlert(); a.messageText = "PlayStation Network"; a.informativeText = message
            if let w = webView.window { a.beginSheetModal(for: w) { _ in completionHandler() } } else { a.runModal(); completionHandler() }
        }

        func webView(_ webView: WKWebView, runJavaScriptConfirmPanelWithMessage message: String, initiatedByFrame frame: WKFrameInfo, completionHandler: @escaping @MainActor (Bool) -> Void) {
            let a = NSAlert(); a.messageText = "PlayStation Network"; a.informativeText = message
            a.addButton(withTitle: "OK"); a.addButton(withTitle: "Cancel")
            if let w = webView.window { a.beginSheetModal(for: w) { completionHandler($0 == .alertFirstButtonReturn) } } else { completionHandler(a.runModal() == .alertFirstButtonReturn) }
        }
    }
}

/// Copies the end of Streams.log, cleaned so it's safe to post anywhere (Discord, GitHub, forums).
struct StreamLogButton: View {
    var title = "Copy Log"
    @State private var copied = false
    var body: some View {
        Button {
            NSPasteboard.general.clearContents()
            NSPasteboard.general.setString(StreamLog.shareableText(), forType: .string)
            copied = true
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { copied = false }
        } label: {
            Label(copied ? "Copied" : title, systemImage: copied ? "checkmark" : "doc.on.doc")
        }
        .help("Copies what Nokcandu logged about signing in, finding consoles, registering and streams. Names, account IDs, codes, keys and internet addresses are taken out, so it's safe to post publicly, e.g. on Discord or GitHub.")
    }
}

// MARK: A console's page

struct PlayStationHostSummary: View {
    let host: StreamHost
    @ObservedObject var m = StreamsModel.shared
    @ObservedObject var c = PlayStationConsoles.shared
    @State private var confirmRemove = false
    @AppStorage(PlayStationRisk.key) private var riskAcknowledged = false

    var body: some View {
        let found = c.console(for: host)
        ScrollView {
            VStack(alignment: .leading, spacing: 18) {
                HStack(spacing: 16) {
                    Image(systemName: "playstation.logo").font(.system(size: 44)).foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(host.name).font(.largeTitle.bold())
                        Text("\(host.playstation?.modelName ?? "PlayStation") · \(found?.stateText ?? (host.playstation?.internetReady == true ? "Not on this network · streams over the internet through PSN" : "Not found on this network"))").foregroundStyle(.secondary)
                    }
                }
                HStack {
                    if host.isPaired { Button("Add Stream Profile") { m.addProfile(to: host.id) }.buttonStyle(.borderedProminent) }
                    if found?.state != 1 { Button("Wake Up") { c.wake(host) }.disabled(!host.isPlayStationRegistered) }
                    Button(host.playstation?.registered == nil ? "Register at Home…" : "Register Again…") {
                        let f = found ?? .init(address: host.candidates().first ?? "", name: host.name, ps5: host.playstation?.ps5 ?? true, state: 0,
                                               consoleID: host.playstation?.consoleID ?? "", systemVersion: host.playstation?.systemVersion ?? "", runningApp: nil)
                        c.beginRegistration(f); c.showAdd = true
                    }
                    Spacer()
                    StreamLogButton()
                    Button("Remove Console…", role: .destructive) { confirmRemove = true }.disabled(m.running?.hostID == host.id)
                }
                .confirmationDialog("Remove \(host.name)?", isPresented: $confirmRemove) {
                    Button("Remove Console and Its Stream Profiles", role: .destructive) { m.removeHost(host.id) }
                } message: { Text("Its stream profiles and Remote Play keys are removed. To use it again, add it and register again.") }
                if !host.isPaired { SettingNote("Register this Mac with \(host.name) to stream.", warning: true) }
                if !riskAcknowledged { PlayStationRiskNotice() }
                StreamQuietNotice()
                StreamWiFiNotice()
                SettingsSection(title: "Console") {
                    LabeledContent("Model", value: host.playstation?.modelName ?? "—")
                    LabeledContent("System software", value: found?.systemVersion ?? host.playstation?.systemVersion ?? "—")
                    LabeledContent("Address", value: found?.address ?? host.localAddress ?? host.manualAddress ?? "—")
                    LabeledContent("Registered", value: host.playstation?.registered?.formatted(date: .abbreviated, time: .shortened) ?? "—")
                }
                PlayStationInternetSection(host: host)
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

    /// Where a console's stream connects: on this network, or over the internet through PSN.
    var playStationConnectionSection: some View {
        let ready = host.isPlayStationInternetReady
        let tag: String = profile.route.isRemote ? "remote" : profile.route == .local ? "local" : "auto"
        return SettingsSection(title: "Connection", info: "On this network, Nokcandu talks to the console directly. Over the internet, PlayStation Network introduces this Mac and the console, then both open a path through their routers (UDP hole punching, or UPnP where the router allows it) and the stream goes directly between them: no port forwarding. Make one profile for home and one for away, each with its own picture settings.") {
            SettingRow(title: "Connect through") {
                Picker("Connect through", selection: Binding(get: { tag }, set: { t in
                    switch t {
                    case "local": profile.route = .local
                    case "remote": profile.route = .remote
                    default: profile.route = .automatic
                    }
                })) {
                    Text("Automatic").tag("auto")
                    Text("This network").tag("local")
                    Text("Over the internet (PSN)").tag("remote")
                }
                .labelsHidden().frame(maxWidth: 300)
            }
            switch tag {
            case "auto":
                SettingNote(ready ? "This network when the console answers here; over the internet through PSN when it doesn't." : "This network. Set up Remote Play over the internet on the console's page and Automatic also connects over the internet when the console isn't here.")
            case "remote":
                if ready {
                    SettingNote("Through PlayStation Network every time, also at home. Latency depends on both connections; the console lowers the picture itself when they can't keep up.")
                } else {
                    SettingNote("Set up Remote Play over the internet on \(host.name)'s page first (sign in to PlayStation Network and link the console).", warning: true)
                }
            default:
                SettingNote("Only on this network: the stream won't try the internet.")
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

// MARK: Over the internet

/// A console page's part for Remote Play over the internet: the PSN sign-in, and which console on the account this is.
struct PlayStationInternetSection: View {
    let host: StreamHost
    @ObservedObject var m = StreamsModel.shared
    @State private var linking = false
    @State private var checking = false
    @State private var psn = PlayStationPSN.load()

    var body: some View {
        let console = host.playstation
        SettingsSection(title: "Over the internet", info: "Stream from this console anywhere: PlayStation Network introduces this Mac and the console, then both open a path through their routers and the stream goes directly between them. No port forwarding. Use a stream profile whose Connection is Over the internet (or Automatic, which goes over the internet when the console isn't on this network).") {
            SettingNote(PlayStationRisk.serverNote, warning: true)
            if psn.signedIn {
                LabeledContent("PlayStation Network") {
                    HStack {
                        Text("Signed in\(psn.signedInAt.map { " \($0.formatted(date: .abbreviated, time: .omitted))" } ?? "")")
                        Button("Sign Out") {
                            try? PlayStationPSN.signOut()
                            psn = PlayStationPSN.load()
                        }
                        .controlSize(.small)
                    }
                }
            }
            if let id = console?.psnDeviceID, PlayStationPSN.isDeviceID(id) {
                LabeledContent("Linked console", value: id == PlayStationConsole.ps4PSNDeviceID ? "PS4 on your PSN account" : "Device \(id.prefix(8))…")
                HStack {
                    Button("Check Connection…") { checking = true }
                        .help("Checks each step of streaming over the internet without starting a stream: the sign-in, PSN, the console on your account and this network's router.")
                    Button("Link Again…") { linking = true }
                    Button("Unlink") { m.update { lib in if let i = lib.hosts.firstIndex(where: { $0.id == host.id }) { lib.hosts[i].playstation?.psnDeviceID = nil } } }
                        .disabled(!host.isPlayStationRegistered)
                        .help(host.isPlayStationRegistered ? "Stop streaming from it over the internet (its home registration stays)." : "Added from PSN only: remove the console instead.")
                }
                if !psn.signedIn { SettingNote("Sign in to PlayStation Network again to stream over the internet (Link Again…).", warning: true) }
            } else {
                SettingNote("Not set up. Sign in to PlayStation Network with the account used on this console, then choose this console from the account's list.")
                Button("Set Up Over the Internet…") { linking = true }.buttonStyle(.borderedProminent)
            }
            SettingNote("On the console: Remote Play enabled, and Settings › System › Power Saving › Features Available in Rest Mode › Stay Connected to the Internet on, so PSN can reach it while it rests. Some networks (strict NAT, many mobile hotspots, some workplaces) don't let the path through; a VPN to home (such as Tailscale) with This network works there instead.")
        }
        .sheet(isPresented: $linking, onDismiss: { psn = PlayStationPSN.load() }) { PSNConsolesSheet(hostID: host.id) }
        .sheet(isPresented: $checking, onDismiss: { psn = PlayStationPSN.load() }) { PSNCheckSheet(host: host) }
    }
}

/// Checks Remote Play over the internet step by step, without a stream, so a problem shows where it is (and can be
/// copied into a report). Nothing personal is in the results: no addresses, IDs or account details.
struct PSNCheckSheet: View {
    let host: StreamHost
    @Environment(\.dismiss) private var dismiss
    @State private var steps: [Step] = []
    @State private var running = false

    struct Step: Identifiable {
        let id = UUID()
        var title: String
        var state: State
        var detail: String
        enum State { case working, ok, warning, failed, skipped }
    }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text("Check \(host.name) Over the Internet").font(.title2.bold())
            Text("Each step a stream over the internet takes, short of starting the stream. It takes up to half a minute.")
                .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            VStack(alignment: .leading, spacing: 10) {
                ForEach(steps) { step in
                    HStack(alignment: .top, spacing: 10) {
                        icon(step.state).frame(width: 18)
                        VStack(alignment: .leading, spacing: 2) {
                            Text(step.title).font(.headline)
                            if !step.detail.isEmpty { Text(step.detail).font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true) }
                        }
                    }
                }
            }
            .frame(maxWidth: .infinity, alignment: .leading)
            HStack {
                Button("Copy Results") {
                    NSPasteboard.general.clearContents()
                    NSPasteboard.general.setString(report, forType: .string)
                }
                .disabled(running || steps.isEmpty)
                Button("Check Again") { run() }.disabled(running)
                Spacer()
                Button("Done") { dismiss() }.keyboardShortcut(.defaultAction)
            }
        }
        .padding(24)
        .frame(width: 520)
        .onAppear { run() }
    }

    @ViewBuilder private func icon(_ s: Step.State) -> some View {
        switch s {
        case .working: ProgressView().controlSize(.small)
        case .ok: Image(systemName: "checkmark.circle.fill").foregroundStyle(.green)
        case .warning: Image(systemName: "exclamationmark.triangle.fill").foregroundStyle(.yellow)
        case .failed: Image(systemName: "xmark.octagon.fill").foregroundStyle(.red)
        case .skipped: Image(systemName: "minus.circle").foregroundStyle(.secondary)
        }
    }

    private var report: String {
        let mark: (Step.State) -> String = { s in switch s { case .ok: "OK"; case .warning: "WARNING"; case .failed: "FAILED"; case .skipped: "SKIPPED"; case .working: "…" } }
        let version = Bundle.main.infoDictionary?["CFBundleShortVersionString"] as? String ?? "?"
        return (["Nokcandu \(version), PlayStation over the internet check (\(host.playstation?.modelName ?? "PlayStation"))"]
            + steps.map { "\(mark($0.state)): \($0.title)\($0.detail.isEmpty ? "" : " — \($0.detail)")" }).joined(separator: "\n")
    }

    private func set(_ i: Int, _ state: Step.State, _ detail: String) {
        guard steps.indices.contains(i) else { return }
        steps[i].state = state; steps[i].detail = detail
    }

    private func run() {
        running = true
        steps = ["PlayStation Network sign-in", "Secure connection to PSN", "The console on your account", "This network's router"]
            .map { Step(title: $0, state: .working, detail: "") }
        let console = host.playstation
        Task {
            defer { running = false; StreamLog.shared.add("Remote Play: connection check — \(report.replacingOccurrences(of: "\n", with: " | "))") }
            // 1. A token (renewed if it's about to run out).
            let token: String
            do { token = try await PlayStationAccount.freshAccessToken(); set(0, .ok, "Signed in; the sign-in is current.") }
            catch {
                set(0, .failed, (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
                for i in 1..<4 { set(i, .skipped, "Needs the sign-in.") }
                return
            }
            // 2. TLS to Sony with the Mac's trusted roots.
            let tls = await Task.detached { () -> (Int32, String) in
                var e = [CChar](repeating: 0, count: 512)
                let rc = nk_ps_selftest_https("https://auth.api.sonyentertainmentnetwork.com/", &e, e.count)
                return (rc, String(cString: e))
            }.value
            switch tls.0 {
            case 0: set(1, .ok, "Reached PSN over a verified secure connection.")
            case 1: set(1, .failed, "PSN couldn't be reached. Check this Mac's internet connection. (\(tls.1))")
            case 2: set(1, .failed, "PSN's certificate wasn't trusted. A network that inspects secure traffic (some workplaces and schools) can cause this. (\(tls.1))")
            default: set(1, .failed, tls.1)
            }
            // 3. The linked console in the account's list (PSN lists PS5s only).
            let linked = console?.psnDeviceID
            if console?.ps5 == false || linked == PlayStationConsole.ps4PSNDeviceID {
                set(2, .skipped, "PSN doesn't list PS4s; it finds the PS4 by your account when connecting.")
            } else {
                do {
                    let devices = try await Task.detached { try PlayStationPSNLink.devices(token: token) }.value
                    if let d = devices.first(where: { $0.deviceID == linked }) {
                        if d.remotePlay { set(2, .ok, "\(d.name.isEmpty ? "The console" : d.name) is on your account with Remote Play on.") }
                        else { set(2, .warning, "\(d.name.isEmpty ? "The console" : d.name) is on your account, but PSN says Remote Play is off on it: Settings › System › Remote Play › Enable Remote Play.") }
                    } else if devices.isEmpty {
                        set(2, .failed, "PSN lists no PS5 with Remote Play on this account. Sign in with the account used on the console, and turn on Remote Play there.")
                    } else {
                        set(2, .failed, "The linked console isn't on this account's list any more (\(devices.count) other\(devices.count == 1 ? "" : "s") are). Use Link Again… to choose it.")
                    }
                } catch {
                    set(2, .failed, (error as? LocalizedError)?.errorDescription ?? error.localizedDescription)
                }
            }
            // 4. This Mac's side: UPnP and how the router picks outside ports.
            let net = await Task.detached { () -> nk_ps_psn_network in
                var n = nk_ps_psn_network()
                _ = nk_ps_psn_check_network(token, &n, PlayStationPSNLink.log, nil)
                return n
            }.value
            let upnp = net.upnp ? "The router opens ports itself (UPnP), which helps." : "The router doesn't offer UPnP (fine; it only helps)."
            switch net.failed_step {
            case 0:
                if net.random_ports {
                    set(3, .warning, "The router gives each connection a different outside port. Nokcandu offers the console many ports when the first try fails (port guessing), which often gets through; if not, a VPN to home (such as Tailscale) with This network works. \(upnp)")
                } else if net.port_increment == 0 {
                    set(3, .ok, "The router keeps ports as they are: direct connections should work. \(upnp)")
                } else if net.port_increment > 0 {
                    set(3, .ok, "The router changes ports predictably (+\(net.port_increment)), which Nokcandu allows for. \(upnp)")
                } else {
                    set(3, .ok, "This Mac's outside address was found. \(upnp)")
                }
            default:
                set(3, .failed, PlayStationConsoles.cString(net.error) + " " + upnp)
            }
        }
    }
}

/// Signs in to PSN if needed, lists the account's consoles, and links one to a console in Streams (`hostID`) or
/// adds it (nil).
struct PSNConsolesSheet: View {
    let hostID: String?
    @ObservedObject var m = StreamsModel.shared
    @Environment(\.dismiss) private var dismiss
    @State private var psn = PlayStationPSN.load()
    @State private var signingIn = false
    @State private var loading = false
    @State private var devices: [PlayStationPSNLink.Device]?
    @State private var error: String?
    @State private var signInMode = PSNSignInSheet.Mode.here
    @State private var chosen: String?

    private var host: StreamHost? { hostID.flatMap { m.host($0) } }

    var body: some View {
        VStack(alignment: .leading, spacing: 14) {
            Text(host.map { "Set Up \($0.name) Over the Internet" } ?? "Add a PlayStation from PSN").font(.title2.bold())
            if !psn.signedIn {
                Text("Sign in with the PlayStation Network account used on the console. Your password goes to Sony, not Nokcandu; Nokcandu keeps the sign-in Sony gives back (readable only by you) so each stream can ask PSN for the console.")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                HStack {
                    Button("Sign In with PlayStation Network…") { signInMode = .here; signingIn = true }.buttonStyle(.borderedProminent)
                    Button("Use Your Browser…") { signInMode = .browser; signingIn = true }
                        .help("Sign in on Sony's page in your own browser (passkeys, two-step verification and password managers work there), then paste the address it ends on.")
                }
            } else if loading {
                HStack(spacing: 8) { ProgressView().controlSize(.small); Text("Asking PlayStation Network for your consoles…").foregroundStyle(.secondary) }
            } else if let devices {
                Text(devices.isEmpty ? "No PS5 on this account has Remote Play set up with PSN. Turn on Remote Play on the console (Settings › System › Remote Play) and check that it's signed in to this account." : "Your consoles on PlayStation Network:")
                    .foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                VStack(spacing: 6) {
                    ForEach(devices) { d in row(d) }
                    row(PlayStationPSNLink.Device(name: "A PS4 on this account", ps5: false, remotePlay: true, deviceID: PlayStationConsole.ps4PSNDeviceID))
                }
                Text("PSN doesn't list PS4s: choose the PS4 entry for one, and PSN finds it by the account.").font(.caption).foregroundStyle(.secondary)
            }
            if let error { HStack(alignment: .top) { SettingNote(error, warning: true); Spacer(); StreamLogButton() } }
            HStack {
                if psn.signedIn, !loading { Button("Refresh") { load() } }
                Spacer()
                Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction)
                Button(hostID == nil ? "Add" : "Link") { finish() }
                    .keyboardShortcut(.defaultAction)
                    .disabled(chosen == nil || devices == nil)
            }
        }
        .padding(24)
        .frame(width: 500)
        .onAppear { if psn.signedIn { load() } }
        .sheet(isPresented: $signingIn, onDismiss: {
            psn = PlayStationPSN.load()
            if psn.signedIn { load() }
        }) { PSNSignInSheet(mode: signInMode) }
    }

    private func row(_ d: PlayStationPSNLink.Device) -> some View {
        Button { chosen = d.deviceID } label: {
            HStack {
                Image(systemName: chosen == d.deviceID ? "largecircle.fill.circle" : "circle").foregroundStyle(Color.accentColor)
                Image(systemName: "playstation.logo").font(.title3).frame(width: 26)
                VStack(alignment: .leading) {
                    Text(d.name.isEmpty ? (d.ps5 ? "PS5" : "PS4") : d.name)
                    Text(d.deviceID == PlayStationConsole.ps4PSNDeviceID ? "PS4" : "\(d.ps5 ? "PS5" : "PS4")\(d.remotePlay ? "" : " · Remote Play is off on it")")
                        .font(.caption).foregroundStyle(.secondary)
                }
                Spacer()
            }
            .contentShape(Rectangle())
        }
        .buttonStyle(.plain).padding(8)
        .background(Color.secondary.opacity(chosen == d.deviceID ? 0.16 : 0.08), in: RoundedRectangle(cornerRadius: 8))
    }

    private func load() {
        loading = true; error = nil
        Task {
            do {
                let token = try await PlayStationAccount.freshAccessToken()
                let list = try await Task.detached { try PlayStationPSNLink.devices(token: token) }.value
                devices = list
                // The console being set up, by its name (PSN shows the console's own name).
                if chosen == nil, let host {
                    let ps5 = host.playstation?.ps5 ?? true
                    chosen = list.first(where: { $0.ps5 == ps5 && $0.name.caseInsensitiveCompare(host.name) == .orderedSame })?.deviceID
                        ?? (list.filter { $0.ps5 == ps5 }.count == 1 ? list.first { $0.ps5 == ps5 }?.deviceID : nil)
                        ?? (ps5 ? nil : PlayStationConsole.ps4PSNDeviceID)
                }
            } catch {
                self.error = (error as? LocalizedError)?.errorDescription ?? error.localizedDescription
                psn = PlayStationPSN.load()
            }
            loading = false
        }
    }

    private func finish() {
        guard let id = chosen else { return }
        let d = devices?.first { $0.deviceID == id }
        let ps5 = id == PlayStationConsole.ps4PSNDeviceID ? false : (d?.ps5 ?? true)
        if let hostID {
            var profile: String?
            m.update { lib in profile = lib.linkPlayStation(hostID: hostID, psnDeviceID: id) }
            if let profile { m.selectedProfile = profile }
            StreamLog.shared.add("Remote Play: linked \(host?.name ?? hostID) to its PSN console for streaming over the internet")
        } else {
            var newID = ""
            m.update { lib in newID = lib.addPlayStationFromPSN(name: d?.name ?? (ps5 ? "PS5" : "PS4"), ps5: ps5, psnDeviceID: id) }
            m.selectedHost = newID
            m.selectedProfile = m.library.profiles(for: newID).first?.id
            StreamLog.shared.add("Remote Play: added \(d?.name ?? "a console") from PSN for streaming over the internet")
        }
        dismiss()
    }
}
