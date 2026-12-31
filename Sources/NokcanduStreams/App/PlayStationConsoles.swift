// SPDX-License-Identifier: GPL-3.0-only
// PlayStations on the network, their state, and registering this Mac with one (Remote Play's "Link Device").
import AppKit
import NokcanduCore
import NokcanduRemotePlay

@MainActor final class PlayStationConsoles: ObservableObject {
    static let shared = PlayStationConsoles()

    struct Found: Identifiable, Equatable {
        var id: String { consoleID.isEmpty ? address : consoleID }
        var address: String
        var name: String
        var ps5: Bool
        /// 1 awake, 2 resting, 0 unknown.
        var state: Int32
        var consoleID: String
        var systemVersion: String
        var runningApp: String?
        var model: String { ps5 ? "PS5" : "PS4" }
        var stateText: String { state == 1 ? (runningApp.map { "Playing \($0)" } ?? "On") : state == 2 ? "Resting" : "Not answering" }
    }

    struct Registration: Equatable {
        var console: Found
        var stage: Stage = .entering
        enum Stage: Equatable { case entering, working, failed(String), done(String) }
    }

    @Published private(set) var found: [Found] = []
    @Published var registration: Registration?
    @Published var showAdd = false
    /// macOS is stopping Nokcandu from reaching devices on the network (Local Network privacy turned off for it).
    @Published private(set) var localNetworkBlocked = false
    /// The PSN account ID used last (8 bytes), so a second console doesn't need another sign-in. An identifier,
    /// not a secret: Sony's Remote Play apps show it.
    @Published var accountID: Data? = UserDefaults.standard.data(forKey: "playStationAccountID") {
        didSet { UserDefaults.standard.set(accountID, forKey: "playStationAccountID") }
    }

    private var discovery: OpaquePointer?
    private var manual: [String: OpaquePointer] = [:]
    /// Each looker's context (its key), kept until the looker has stopped.
    private var contexts: [String: Unmanaged<DiscoveryContext>] = [:]
    /// What each looker last reported (the library reports a looker's whole list when it changes).
    private var bySource: [String: [Found]] = [:]
    private var regist: OpaquePointer?
    private var registContext: Unmanaged<RegistContext>?

    private init() {}

    // MARK: Finding consoles

    /// Looks every half second (broadcast, and each saved console's own address) while Streams is shown, never during a
    /// stream (nothing extra on the network while playing).
    func start() {
        guard AppFeatures.current.contains(.streams), StreamsModel.shared.running == nil, discovery == nil else { return }
        Self.discoveryLogState.reset()
        let ctx = Unmanaged.passRetained(DiscoveryContext(key: ""))
        contexts[""] = ctx
        discovery = nk_ps_discovery_start(nil, Self.discovered, Self.discoveryLog, ctx.toOpaque())
        if discovery == nil { StreamLog.shared.add("Remote Play: couldn't start looking for consoles on this network") }
        for h in StreamsModel.shared.library.hosts where h.isPlayStation { for a in h.candidates() { look(at: a) } }
    }

    /// Also looks at one address (a console on another network, or one that doesn't answer broadcasts).
    func look(at address: String) {
        let a = address.trimmingCharacters(in: .whitespaces)
        guard !a.isEmpty, discovery != nil, manual[a] == nil else { return }
        let ctx = Unmanaged.passRetained(DiscoveryContext(key: a))
        guard let d = nk_ps_discovery_start(a, Self.discovered, Self.discoveryLog, ctx.toOpaque()) else {
            ctx.release(); StreamLog.shared.add("Remote Play: couldn't look for a console at \(a)"); return
        }
        contexts[a] = ctx
        manual[a] = d
        StreamLog.shared.add("Remote Play: looking for a console at \(a)")
    }

    func stop() {
        // Stopping waits for each looker's thread, so no callback runs on a freed context.
        if let d = discovery { nk_ps_discovery_stop(d) }
        discovery = nil
        for d in manual.values { nk_ps_discovery_stop(d) }
        manual = [:]
        for c in contexts.values { c.release() }
        contexts = [:]
        bySource = [:]
    }

    private final class DiscoveryContext: @unchecked Sendable {
        let key: String
        init(key: String) { self.key = key }
    }

    /// A fixed-size C string field (a tuple of chars) as a String.
    nonisolated static func cString<T>(_ t: T) -> String {
        withUnsafeBytes(of: t) { raw in
            let bytes = raw.bindMemory(to: UInt8.self)
            let end = bytes.firstIndex(of: 0) ?? bytes.count
            return String(decoding: bytes[0..<end], as: UTF8.self)
        }
    }

    /// What the console search logs. It searches every half second, and on a Mac some network interfaces (AirDrop's,
    /// VPNs, an unplugged Ethernet port) refuse broadcasts every time, so each distinct line is written once per visit
    /// to Streams instead of filling the log. macOS's Local Network privacy shows as the main broadcast itself failing
    /// with "No route to host" / "Operation not permitted" (a refused extra interface is normal and says nothing).
    private final class DiscoveryLogState: @unchecked Sendable {
        private let lock = NSLock()
        private var seen = Set<String>()
        private var lastError = ""
        func reset() { lock.lock(); seen = []; lastError = ""; lock.unlock() }
        /// Whether to write the line, and whether it shows the Mac blocking local network access.
        func take(_ line: String, broadcast: Bool) -> (write: Bool, blocked: Bool) {
            lock.lock(); defer { lock.unlock() }
            let lower = line.lowercased()
            var blocked = false
            if lower.hasPrefix("discovery failed to send") { lastError = lower }
            else if broadcast, lower.contains("failed to send ping for ps"), !lower.contains("extra") {
                blocked = lastError.contains("no route to host") || lastError.contains("operation not permitted")
            }
            let write = seen.count < 100 && seen.insert(line).inserted
            return (write, blocked)
        }
    }
    private nonisolated static let discoveryLogState = DiscoveryLogState()

    private nonisolated static let discoveryLog: nk_ps_log_fn = { ctx, _, line in
        guard let line else { return }
        let text = PlayStationLogPrivacy.redact(String(cString: line))
        let broadcast = ctx.map { Unmanaged<DiscoveryContext>.fromOpaque($0).takeUnretainedValue().key.isEmpty } ?? false
        let r = discoveryLogState.take(text, broadcast: broadcast)
        if r.write { StreamLog.shared.add("Remote Play discovery: " + text + " (further repeats not logged)") }
        if r.blocked {
            DispatchQueue.main.async { MainActor.assumeIsolated {
                if !PlayStationConsoles.shared.localNetworkBlocked {
                    StreamLog.shared.add("Remote Play: macOS seems to block Nokcandu from the local network (the console search can't be sent)")
                }
                PlayStationConsoles.shared.localNetworkBlocked = true
            } }
        }
    }

    private nonisolated static let discovered: nk_ps_discovery_fn = { ctx, consoles, count in
        guard let ctx else { return }
        let key = Unmanaged<DiscoveryContext>.fromOpaque(ctx).takeUnretainedValue().key
        var list: [Found] = []
        for i in 0..<Int(count) {
            guard let c = consoles?[i] else { continue }
            let app = PlayStationConsoles.cString(c.running_app)
            list.append(Found(address: PlayStationConsoles.cString(c.address), name: PlayStationConsoles.cString(c.name), ps5: c.ps5, state: c.state, consoleID: PlayStationConsoles.cString(c.id),
                              systemVersion: PlayStationConsoles.cString(c.system_version), runningApp: app.isEmpty ? nil : app))
        }
        DispatchQueue.main.async { MainActor.assumeIsolated { PlayStationConsoles.shared.merge(list, from: key) } }
    }

    private func merge(_ list: [Found], from key: String) {
        guard contexts[key] != nil else { return }          // a looker that has since stopped
        bySource[key] = list
        if !list.isEmpty { localNetworkBlocked = false }
        var all: [Found] = []
        // A console's own address answers best (it's asked directly), then broadcast.
        for source in bySource.keys.sorted(by: { a, b in a.isEmpty ? false : b.isEmpty ? true : a < b }) {
            for f in bySource[source] ?? [] where !all.contains(where: { $0.id == f.id || $0.address == f.address }) { all.append(f) }
        }
        let sorted = all.sorted { $0.name.localizedStandardCompare($1.name) == .orderedAscending }
        for f in sorted where !found.contains(where: { $0.id == f.id && $0.state == f.state && $0.address == f.address }) {
            StreamLog.shared.add("Remote Play: found \(f.name) (\(f.model) at \(f.address), \(f.state == 1 ? "on" : f.state == 2 ? "resting" : "not answering"), system \(f.systemVersion.isEmpty ? "?" : f.systemVersion))")
        }
        found = sorted
        // Saved consoles: status where every Streams view looks, and a new address followed.
        for h in StreamsModel.shared.library.hosts {
            guard let pc = h.playstation else { continue }
            let f = all.first { f in (pc.consoleID.map { $0 == f.consoleID } ?? false) || h.candidates().contains(f.address) }
            StreamsModel.shared.setPlayStationStatus(h.id, found: f)
        }
    }

    func console(for h: StreamHost) -> Found? {
        guard let pc = h.playstation else { return nil }
        return found.first { f in (pc.consoleID.map { $0 == f.consoleID } ?? false) || h.candidates().contains(f.address) }
    }

    /// Consoles found that aren't set up here yet.
    var newConsoles: [Found] {
        found.filter { f in !StreamsModel.shared.library.hosts.contains { h in
            guard let pc = h.playstation else { return false }
            return (pc.consoleID.map { $0 == f.consoleID } ?? false) || h.candidates().contains(f.address)
        } }
    }

    // MARK: Waking

    func wake(_ h: StreamHost) {
        guard let pc = h.playstation, let key = PlayStationKeys.load()[h.id]?.registKeyBytes else { return }
        let targets = [console(for: h)?.address].compactMap { $0 } + h.candidates()
        let name = h.name
        DispatchQueue.global().async {
            var sent = 0
            for a in Array(Set(targets)) {
                if key.withUnsafeBytes({ nk_ps_wake(a, $0.bindMemory(to: UInt8.self).baseAddress, pc.ps5, nil, nil) }) == 0 { sent += 1 }
            }
            StreamLog.shared.add(sent > 0 ? "Wake Up: asked \(name) to wake (\(sent) address\(sent == 1 ? "" : "es"))" : "Wake Up: couldn't reach \(name)")
        }
    }

    // MARK: Registering

    func beginRegistration(_ f: Found) {
        registration = Registration(console: f)
    }

    /// Registers with the console. `pin`: the 8 digits it shows under Remote Play › Link Device. `passcode`: its
    /// login passcode for the user, if one is set (else empty).
    func register(pin: String, passcode: String) {
        guard var r = registration, let account = accountID, account.count == 8 else { return }
        let digits = pin.filter(\.isNumber)
        guard digits.count == 8, let p = UInt32(digits) else { r.stage = .failed("The PIN is the 8 digits the console shows under Link Device."); registration = r; return }
        let console = UInt32(passcode.filter(\.isNumber)) ?? 0
        cancelRegistrationRequest()
        r.stage = .working
        registration = r
        let target = Int32(nk_ps_target(r.console.ps5, r.console.systemVersion))
        let ctx = Unmanaged.passRetained(RegistContext(account: account))
        registContext = ctx
        let fromSignIn = PlayStationPSN.load().accountIDBytes == account
        StreamLog.shared.add("Remote Play: registering with \(r.console.name) (\(r.console.model) at \(r.console.address), \(r.console.stateText), system \(r.console.systemVersion.isEmpty ? "?" : r.console.systemVersion)); account ID \(fromSignIn ? "from the PSN sign-in" : "entered by hand"); console passcode \(console == 0 ? "not given" : "given")")
        regist = account.withUnsafeBytes { a in
            nk_ps_regist_start(r.console.address, false, target, a.bindMemory(to: UInt8.self).baseAddress, p, console, { ctx, result, reg in
                guard let ctx else { return }
                let rc = Unmanaged<RegistContext>.fromOpaque(ctx).takeUnretainedValue()
                var keys: PlayStationKeys?
                var mac = "", nickname = ""
                if result == 0, let reg {
                    let g = reg.pointee
                    keys = PlayStationKeys(registKey: withUnsafeBytes(of: g.regist_key) { Data($0) }, rpKey: withUnsafeBytes(of: g.rp_key) { Data($0) },
                                           rpKeyType: g.rp_key_type, accountID: rc.account)
                    mac = withUnsafeBytes(of: g.mac) { $0.map { String(format: "%02X", $0) }.joined(separator: ":") }
                    nickname = withUnsafeBytes(of: g.nickname) { String(cString: $0.bindMemory(to: CChar.self).baseAddress!) }
                }
                let target = reg?.pointee.target ?? 0
                DispatchQueue.main.async {
                    MainActor.assumeIsolated { PlayStationConsoles.shared.registered(result: result, keys: keys, mac: mac, nickname: nickname, target: Int(target)) }
                }
            }, { ctx, _, line in
                guard let line else { return }
                let text = PlayStationLogPrivacy.redact(String(cString: line))
                if let ctx { Unmanaged<RegistContext>.fromOpaque(ctx).takeUnretainedValue().append(text) }
                StreamLog.shared.add("Remote Play registration: " + text)
            }, ctx.toOpaque())
        }
        if regist == nil { registered(result: 1, keys: nil, mac: "", nickname: "", target: 0) }
    }

    private final class RegistContext: @unchecked Sendable {
        let account: Data
        private let lock = NSLock()
        private var lines: [String] = []
        init(account: Data) { self.account = account }
        func append(_ s: String) { lock.lock(); if lines.count < 200 { lines.append(s) }; lock.unlock() }
        var logged: [String] { lock.lock(); defer { lock.unlock() }; return lines }
    }

    private func registered(result: Int32, keys: PlayStationKeys?, mac: String, nickname: String, target: Int) {
        // The registration's thread has finished (this ran after its callback): free it off the main thread.
        nonisolated(unsafe) let old = regist   // freed once, off the main thread, after nothing else holds it
        let oldCtx = registContext
        let logged = oldCtx?.takeUnretainedValue().logged ?? []
        regist = nil; registContext = nil
        DispatchQueue.global().async { if let old { nk_ps_regist_free(old) }; oldCtx?.release() }
        guard var r = registration else { return }
        guard result == 0, let keys else {
            if result != 2 {
                let why = PlayStationRegistrationHelp.reason(fromLog: logged)
                StreamLog.shared.add("Remote Play: registration failed" + (why.map { ": \($0)" } ?? " (no reason given by the console)"))
                r.stage = .failed(why ?? "The console didn't accept the registration. Check the PIN (it changes each time Link Device opens, and expires after a few minutes), that the PSN account used here is a user on that console, and its passcode if it has one.")
            } else { r.stage = .entering }
            registration = r
            return
        }
        var console = PlayStationConsole(ps5: r.console.ps5, target: target, consoleID: r.console.consoleID.isEmpty ? nil : r.console.consoleID)
        console.systemVersion = r.console.systemVersion
        console.mac = mac.isEmpty || mac == "00:00:00:00:00:00" ? nil : mac
        console.registered = Date()
        let name = nickname.isEmpty ? r.console.name : nickname
        var hostID = ""
        StreamsModel.shared.update { lib in hostID = lib.addPlayStation(name: name, address: r.console.address, console: console) }
        do { try PlayStationKeys.set(keys, for: hostID) }
        catch { r.stage = .failed("Registered, but the keys couldn't be saved: \(error.localizedDescription)"); registration = r; return }
        StreamLog.shared.add("Remote Play: registered with \(name) (\(r.console.model) \(r.console.systemVersion))")
        r.stage = .done(hostID)
        registration = r
        StreamsModel.shared.selectedHost = hostID
        StreamsModel.shared.selectedProfile = StreamsModel.shared.library.profiles(for: hostID).first?.id
    }

    private func cancelRegistrationRequest() {
        nonisolated(unsafe) let old = regist   // freed once, off the main thread, after nothing else holds it
        let oldCtx = registContext
        regist = nil; registContext = nil
        if old != nil || oldCtx != nil { DispatchQueue.global().async { if let old { nk_ps_regist_free(old) }; oldCtx?.release() } }
    }

    func cancelRegistration() {
        cancelRegistrationRequest()
        registration = nil
    }
}
