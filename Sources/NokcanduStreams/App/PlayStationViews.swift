// SPDX-License-Identifier: GPL-3.0-only
// Adding a PlayStation to Streams, its page, and the parts of a stream profile that differ for a console.
import AppKit
import NokcanduCore
import NokcanduAddonKit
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
    static let home = "To keep the risk as low as it can be, Nokcandu streams only on your home network, straight to your console, and never through Sony's servers. The one exception is signing in to PlayStation Network to read your account ID, which uses Sony's servers once, as Sony's own PS Remote Play app. Typing the account ID instead avoids that."
    static let closing = "Use it only if you accept that risk."
    /// Beside the PSN sign-in, the one part that talks to Sony's servers.
    static let signInNote = "Signing in uses Sony's servers once, as Sony's own PS Remote Play app, which Sony hasn't approved for other apps. Nokcandu keeps only the account ID, not the sign-in. Typing the account ID instead doesn't contact Sony at all."
}

struct PlayStationRiskNotice: View {
    var onCancel: (() -> Void)?
    /// Re-reading it later (from the Risks button): one Done button instead of the choice.
    var onDone: (() -> Void)?
    @AppStorage(PlayStationRisk.key) private var acknowledged = false

    var body: some View {
        VStack(alignment: .leading, spacing: 10) {
            Label(PlayStationRisk.title, systemImage: "exclamationmark.triangle.fill").font(.headline).foregroundStyle(.orange)
            ForEach([PlayStationRisk.summary, PlayStationRisk.home, PlayStationRisk.closing], id: \.self) {
                Text($0).font(.callout).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
            }
            HStack {
                Spacer()
                if let onDone {
                    Button("Done", action: onDone).keyboardShortcut(.defaultAction)
                } else {
                    if let onCancel { Button("Cancel", action: onCancel).keyboardShortcut(.cancelAction) }
                    Button("I Understand") { acknowledged = true }.buttonStyle(.borderedProminent)
                }
            }
        }
        .padding(14)
        .frame(maxWidth: .infinity, alignment: .leading)
        .background(RoundedRectangle(cornerRadius: 10).fill(Color.orange.opacity(0.1)))
    }
}

/// Opens the notice again, for anyone who wants to re-read it.
struct PlayStationRiskButton: View {
    @State private var showing = false
    var body: some View {
        Button { showing = true } label: { Label("Risks…", systemImage: "exclamationmark.triangle") }
            .help("What using PlayStation Remote Play in Nokcandu risks, under Sony's terms")
            .popover(isPresented: $showing, arrowEdge: .bottom) {
                PlayStationRiskNotice(onDone: { showing = false }).padding(8).frame(width: 440)
            }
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
    @State private var signInMode = PSNSignInSheet.Mode.browser
    @State private var typedAccount = ""
    @State private var showTyped = false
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
                                Image(systemName: "gamecontroller").font(.title2).frame(width: 30)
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
            HStack { StreamLogButton(); PlayStationRiskButton(); Spacer(); Button("Cancel") { dismiss() }.keyboardShortcut(.cancelAction) }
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
                    Image(systemName: "gamecontroller").font(.largeTitle)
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
                                Label(fromSignIn ? "From the sign-in" : "Account ID entered", systemImage: "checkmark.circle.fill").foregroundStyle(.green)
                                Text(id.base64EncodedString()).font(.caption.monospaced()).foregroundStyle(.secondary).textSelection(.enabled)
                                Spacer()
                                Button("Change…") { c.accountID = nil; typedAccount = "" }
                            }
                        } else {
                            Text("Sign in with the account you use on this console, to read its ID (what Remote Play links to). Your password goes to Sony, not Nokcandu, and Nokcandu keeps only the account ID.")
                                .font(.caption).foregroundStyle(.secondary).fixedSize(horizontal: false, vertical: true)
                            SettingNote(PlayStationRisk.signInNote, warning: true)
                            HStack {
                                Button("Sign In with Your Browser…") { signInMode = .browser; signingIn = true }.buttonStyle(.borderedProminent)
                                    .help("Sign in on Sony's own page in your browser (passkeys, two-step verification and password managers work there), then paste the address it ends on.")
                                Button("Sign In Here…") { signInMode = .here; signingIn = true }
                                    .help("Sign in on Sony's page inside Nokcandu.")
                            }
                            DisclosureGroup("Or enter the account ID (doesn't contact Sony)", isExpanded: $showTyped) {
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
/// it, and keeps only that ID (the sign-in's tokens are dropped at once). The log gets what happened (pages'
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
                    Image(systemName: "gamecontroller").font(.system(size: 44)).foregroundStyle(Color.accentColor)
                    VStack(alignment: .leading, spacing: 4) {
                        Text(host.name).font(.largeTitle.bold())
                        Text("\(host.playstation?.modelName ?? "PlayStation") · \(found?.stateText ?? "Not found on this network")").foregroundStyle(.secondary)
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
                    PlayStationRiskButton()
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
            StreamScalingRow(video: $profile.video)
            StreamUpscalingRow(video: $profile.video)
            StreamFrameGenerationRow(video: $profile.video)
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
