// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import IOKit.hid
import AppKit
import NokcanduCore

/// Takes DualShock 4, DualSense, Xbox Wireless (Bluetooth) and Switch Pro controllers from macOS while a profile
/// maps them for a Mac app, so the app sees only what the profile sends (its keys and mouse, or Nokcandu's virtual
/// controller) and not the real controller as well. macOS has nothing like Windows' HidHide; the controller is
/// opened exclusively (kIOHIDOptionsTypeSeizeDevice), which stops other apps' reads, and Nokcandu reads its reports
/// itself (TakeoverPadDecoder). Released the moment the profile stops applying, so the controller is macOS's again.
@MainActor
final class ControllerTakeover {
    static let shared = ControllerTakeover()
    static let preferenceKey = "controllerTakeover"
    /// On unless turned off in Controller Settings.
    static var preference: Bool {
        get { UserDefaults.standard.object(forKey: preferenceKey) as? Bool ?? true }
        set { UserDefaults.standard.set(newValue, forKey: preferenceKey); shared.apply() }
    }

    private var manager: IOHIDManager?
    private struct Pad {
        let device: IOHIDDevice; var decoder: TakeoverPadDecoder; let buffer: UnsafeMutablePointer<UInt8>; var reports = 0
        /// The Bluetooth connection of a Switch Pro also plugged in by USB: left alone, its reports ignored.
        var twin = false
        /// When Nokcandu took it (system uptime).
        var started = ProcessInfo.processInfo.systemUptime
        /// Its Bluetooth address, when known: a Bluetooth connection's serial, or what a USB controller reports.
        var address: String?
    }
    /// A serial number that is a Bluetooth address (not a placeholder such as 000000000001).
    private static func address(serial: String?) -> String? {
        guard let a = TakeoverPadDecoder.normalizedAddress(serial), a.contains(where: { $0 != "0" && $0 != "1" }) else { return nil }
        return a
    }
    /// The cable pulled: a Bluetooth connection left alone for its USB twin is read again (set up afresh).
    private func untwin() {
        for (id, p) in pads where p.twin {
            guard !pads.values.contains(where: { !$0.decoder.bluetooth && $0.decoder.kind == p.decoder.kind && $0.address == p.address }) else { continue }
            pads[id]?.twin = false
            var decoder = p.decoder
            let device = p.device
            for (n, out) in decoder.start().enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06 * Double(n)) { HIDOutput.send(out, to: device) }
            }
            pads[id]?.decoder = decoder
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.sendPlayerLights(id, force: true); self?.homeSent[id] = nil; self?.updateHomeLights() }
            ControllerLog.add("Controller takeover: \(p.decoder.kind.name) unplugged from USB; reading it by Bluetooth again")
        }
    }
    /// Bluetooth connections whose controller is also connected by USB: left alone, their reports ignored.
    private func markTwins() {
        for (id, p) in pads where p.decoder.bluetooth && !p.twin {
            guard let a = p.address, pads.values.contains(where: { !$0.decoder.bluetooth && $0.decoder.kind == p.decoder.kind && $0.address == a }) else { continue }
            pads[id]?.twin = true
            MappedGamepads.shared.publish("owned:\(id)", name: "", buttons: nil, axes: [:])
            ControllerLog.add("Controller takeover: \(p.decoder.kind.name) is connected by USB too; its Bluetooth connection is left alone")
        }
    }
    /// USB Switch Pros set up since they were plugged in (taking one again skips the link handshake).
    private var handshaken: Set<UInt64> = []
    private var pads: [UInt64: Pad] = [:]
    /// Devices taken over, by macOS's id: the rest of Nokcandu leaves them (and their GameController copies) alone.
    private(set) var owned: Set<UInt64> = []
    /// The kinds taken over right now, for ignoring their GameController copies.
    private(set) var ownedKinds: Set<String> = []
    private(set) var wanted = false
    private(set) var status = "Off"

    /// Whether the profile in front wants its controllers taken from macOS. `soon`: a hand-back from switching
    /// apps waits a moment, and switching back (or on through to another app that wants them) within it keeps
    /// them; each hand-back and retake is a pause in input and a restart for the controller. A layer that passes
    /// the controller on hands it back at once.
    func want(_ on: Bool, soon: Bool = false) {
        if on || !soon { releaseToken = nil }
        guard on != wanted else { return }
        if !on, soon, manager != nil {
            let token = UUID(); releaseToken = token
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.switchGrace) { [weak self] in
                guard let self, self.releaseToken == token else { return }
                self.releaseToken = nil
                self.wanted = false
                self.apply()
            }
            return
        }
        wanted = on
        apply()
    }
    /// How long a hand-back from switching apps waits.
    static let switchGrace = 1.5
    private var releaseToken: UUID?

    /// Opening or closing happens on the next turn of the run loop, never right away: a layer change that asks for
    /// it arrives from inside one of these controllers' own report callbacks, and closing a device while macOS is
    /// delivering its report aborts the app (IOHIDDeviceClass unlocks a lock the close already released).
    private func apply() {
        guard !applyQueued else { return }
        applyQueued = true
        DispatchQueue.main.async { [self] in
            applyQueued = false
            let on = wanted && Self.preference
            let plan = on ? matching() : []
            // Kept when not wanted: only USB Switch Pros (and their Bluetooth twins). macOS's controller support
            // can't read a Switch Pro by USB, so handing one back gives no app anything, and macOS's controller
            // service setting it up again let it time out to Bluetooth, a dropout of several seconds
            // (November 28, 2026). It stays Nokcandu's, read but unmapped, until wanted again.
            let keep = !on && Self.preference && manager != nil && onlyUSBSwitchPros
            if keep, !heldIdle {
                heldIdle = true
                ControllerLog.add("Controller takeover: kept the Switch Pro Controller connected by USB (macOS can't read it by USB, and handing it back drops its connection)")
            }
            if on { heldIdle = false }
            if manager != nil, (!on && !keep) || (on && plan != opened) { close() }
            if on, manager == nil, !plan.isEmpty { open(plan) }
        }
    }
    private var applyQueued = false
    /// Held while not wanted (see apply): USB Switch Pros only.
    private(set) var heldIdle = false
    private var onlyUSBSwitchPros: Bool {
        !pads.isEmpty && pads.values.allSatisfy { $0.decoder.kind == .switchPro && (!$0.decoder.bluetooth || $0.twin) }
    }

    /// Controllers set to a player other than 1 (by connection location): never taken, so Mac games get them as
    /// they are. Set by the Controllers panel's choices.
    private(set) var excluded: Set<Int> = []
    func exclude(_ locations: Set<Int>) {
        guard locations != excluded || (!locations.isEmpty && manager != nil) else { return }
        excluded = locations
        apply()
    }
    private var opened: [[String: Int]] = []
    /// What to take: every controller of the kinds taken, or with some left out, each of the others by location.
    private func matching() -> [[String: Int]] {
        let all = TakeoverPad.matching.map { [kIOHIDVendorIDKey: $0.vendor, kIOHIDProductIDKey: $0.product] }
        guard !excluded.isEmpty else { return all }
        let m = IOHIDManagerCreate(kCFAllocatorDefault, 0)
        IOHIDManagerSetDeviceMatchingMultiple(m, all as CFArray)
        let devices = (IOHIDManagerCopyDevices(m) as? Set<IOHIDDevice>) ?? []
        return devices.compactMap { d -> [String: Int]? in
            let location = Self.int(d, kIOHIDLocationIDKey)
            guard !excluded.contains(location) else { return nil }
            return [kIOHIDVendorIDKey: Self.int(d, kIOHIDVendorIDKey), kIOHIDProductIDKey: Self.int(d, kIOHIDProductIDKey), kIOHIDLocationIDKey: location]
        }.sorted { ($0[kIOHIDLocationIDKey] ?? 0) < ($1[kIOHIDLocationIDKey] ?? 0) }
    }

    private func open(_ plan: [[String: Int]]) {
        let m = IOHIDManagerCreate(kCFAllocatorDefault, 0)
        opened = plan
        IOHIDManagerSetDeviceMatchingMultiple(m, plan as CFArray)
        IOHIDManagerRegisterDeviceMatchingCallback(m, { _, _, _, d in MainActor.assumeIsolated { ControllerTakeover.shared.added(d) } }, nil)
        IOHIDManagerRegisterDeviceRemovalCallback(m, { _, _, _, d in MainActor.assumeIsolated { ControllerTakeover.shared.removed(d) } }, nil)
        IOHIDManagerScheduleWithRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
        let r = IOHIDManagerOpen(m, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
        manager = m
        status = r == kIOReturnSuccess ? "Taking controllers from macOS while a profile maps them"
            : String(format: "macOS refused exclusive access (0x%08x); controllers stay shared", r)
        ControllerLog.add("Controller takeover: \(status)")
    }

    private func close() {
        heldIdle = false
        for id in Array(pads.keys) { drop(id) }
        if let m = manager {
            IOHIDManagerUnscheduleFromRunLoop(m, CFRunLoopGetMain(), CFRunLoopMode.commonModes.rawValue)
            IOHIDManagerClose(m, IOOptionBits(kIOHIDOptionsTypeSeizeDevice))
        }
        manager = nil
        opened = []
        status = "Off"
        ControllerLog.add("Controller takeover: controllers given back to macOS")
        MappedGamepads.shared.refresh()
        DesktopPad.shared.attach()
    }

    private static func int(_ d: IOHIDDevice, _ key: String) -> Int { (IOHIDDeviceGetProperty(d, key as CFString) as? Int) ?? 0 }

    private func added(_ d: IOHIDDevice) {
        let id = HIDRegistryID.of(d)
        guard pads[id] == nil, let kind = TakeoverPad.find(vendor: Self.int(d, kIOHIDVendorIDKey), product: Self.int(d, kIOHIDProductIDKey)) else { return }
        let transport = (IOHIDDeviceGetProperty(d, kIOHIDTransportKey as CFString) as? String) ?? ""
        let bluetooth = transport.localizedCaseInsensitiveContains("bluetooth")
        let size = max(64, Self.int(d, kIOHIDMaxInputReportSizeKey))
        let buffer = UnsafeMutablePointer<UInt8>.allocate(capacity: size)
        var decoder = TakeoverPadDecoder(kind, bluetooth: bluetooth)
        pads[id] = Pad(device: d, decoder: decoder, buffer: buffer)
        IOHIDDeviceRegisterInputReportCallback(d, buffer, size, { ctx, result, _, _, _, bytes, count in
            guard result == kIOReturnSuccess, count >= 2 else { return }
            let report = Array(UnsafeBufferPointer(start: bytes, count: count))
            let id = UInt64(UInt(bitPattern: ctx))
            ControllerReportDiagnostics.shared.record("owned:\(id)", label: "Taken-over controller · HID reports")
            MainActor.assumeIsolated { ControllerTakeover.shared.report(report, id: id) }
        }, UnsafeMutableRawPointer(bitPattern: UInt(id)))
        if let feature = kind.enableFeature {
            nonisolated(unsafe) let device = d
            DispatchQueue.global(qos: .userInitiated).async {
                var bytes = [UInt8](repeating: 0, count: 64); bytes[0] = feature
                var length = CFIndex(bytes.count)
                _ = IOHIDDeviceGetReport(device, kIOHIDReportTypeFeature, CFIndex(feature), &bytes, &length)
            }
        }
        // A controller connected by USB and Bluetooth at once (same address) is read over USB only; its Bluetooth
        // connection is left alone: commands on both links make some controllers hop between them, with a dropout
        // each time, and reading both would double its input.
        pads[id]?.address = Self.address(serial: IOHIDDeviceGetProperty(d, kIOHIDSerialNumberKey as CFString) as? String)
        markTwins()
        let handshake = !(kind == .switchPro && !bluetooth && handshaken.contains(id))
        if kind == .switchPro, !bluetooth { handshaken.insert(id) }
        // The Switch Pro takes its set-up one command at a time.
        for (n, out) in (pads[id]?.twin == true ? [] : decoder.start(handshake: handshake)).enumerated() {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.06 * Double(n)) { [weak self] in
                guard let p = self?.pads[id] else { return }
                HIDOutput.send(out, to: p.device)
            }
        }
        pads[id]?.decoder = decoder
        // Once its set-up is through: its player on its player lights (Nokcandu is its host now; left unset they
        // sweep as if it were still looking for a console), and the Home ring as the layer that's on says.
        if kind == .switchPro {
            let after = 0.06 * Double(decoder.start(handshake: handshake).count) + 0.1
            DispatchQueue.main.asyncAfter(deadline: .now() + after) { [weak self] in self?.sendPlayerLights(id, force: true) }
            DispatchQueue.main.asyncAfter(deadline: .now() + after + 0.06) { [weak self] in
                guard let self, let b = self.homeBrightness, var p = self.pads[id], !p.twin, let r = p.decoder.homeLight(b) else { return }
                self.pads[id] = p
                HIDOutput.send(r, to: p.device)
                self.homeSent[id] = b
            }
        }
        // A controller that sends nothing after its start-up gets it once more, and the log says so either way.
        DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
            guard let self, var p = self.pads[id], p.reports == 0, !p.twin else { return }
            ControllerLog.add("Controller takeover: \(kind.name) sent nothing for 2 s after being taken; starting it again")
            nonisolated(unsafe) let device = p.device
            for (n, out) in p.decoder.start().enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06 * Double(n)) { HIDOutput.send(out, to: device) }
            }
            self.pads[id] = p
            DispatchQueue.main.asyncAfter(deadline: .now() + 2) { [weak self] in
                guard let p = self?.pads[id] else { return }
                ControllerLog.add("Controller takeover: \(kind.name) " + (p.reports == 0 ? "still sends nothing; unplug and reconnect it, or turn off taking controllers in Controller Settings" : "is sending again"))
            }
        }
        // A DualSense gets the adaptive-trigger effects in use once its start-up is through.
        if kind == .ps5 {
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.3) { DualSenseEffects.shared.resync() }
        }
        owned.insert(id); ControllerDevices.shared.refreshSoon()
        ownedKinds.formUnion(kind.gameControllerCategories)
        ControllerLog.add("Controller takeover: \(kind.name) (\(bluetooth ? "Bluetooth" : "USB")) taken from macOS")
        if let note = Self.steamInputNote(for: [kind]), !steamNoteLogged { steamNoteLogged = true; ControllerLog.add("Controller takeover: \(note)") }
        MappedGamepads.shared.refresh()
        DesktopPad.shared.attach()
        // Held only for a USB Switch Pro: anything else that connects meanwhile is let go (all at once; the
        // USB Switch Pro with it). On the next turn of the run loop, never inside macOS's callback.
        if heldIdle, !onlyUSBSwitchPros {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.heldIdle, !self.onlyUSBSwitchPros else { return }
                self.close()
            }
        }
    }

    private func removed(_ d: IOHIDDevice) {
        let id = HIDRegistryID.of(d)
        guard pads[id] != nil else { return }
        ControllerLog.add("Controller takeover: \(pads[id]?.decoder.kind.name ?? "controller") disconnected")
        handshaken.remove(id)
        drop(id)
        untwin()
        if heldIdle, !onlyUSBSwitchPros {
            DispatchQueue.main.async { [weak self] in
                guard let self, self.heldIdle, !self.onlyUSBSwitchPros else { return }
                self.close()
            }
        }
        MappedGamepads.shared.refresh()
        DesktopPad.shared.attach()
    }

    private func drop(_ id: UInt64) {
        // A rumble still going stops now: its timed stop would find the controller gone from Nokcandu.
        if rumbleEnds[id] != nil, pads[id]?.twin == false, var q = pads[id] {
            HIDOutput.send(q.decoder.rumble(low: 0, high: 0), to: q.device); pads[id] = q
        }
        // Triggers back to normal before macOS has it again: its own driver doesn't reset them.
        if let sent = triggersSent[id], sent != [Self.offEffect, Self.offEffect], var q = pads[id], !q.twin,
           let r = q.decoder.triggers(left: Self.offEffect, right: Self.offEffect) {
            HIDOutput.send(r, to: q.device); pads[id] = q
        }
        triggersSent[id] = nil
        guard let p = pads.removeValue(forKey: id) else { return }
        // Handed back: macOS's copy gets the effects in use through GameController once it has it again.
        if p.decoder.kind == .ps5, !p.twin {
            DispatchQueue.main.asyncAfter(deadline: .now() + 1) { DualSenseEffects.shared.resync() }
        }
        // Handed back. If macOS's controller support hasn't picked it up again shortly after, it goes back to the
        // simple reports it started in, so whatever reads it by its HID description gets real presses, not the full
        // reports Nokcandu set up read as random ones. One macOS has is left as macOS set it.
        if !p.twin {
            var decoder = p.decoder
            let device = p.device, name = p.decoder.kind.name
            DispatchQueue.main.asyncAfter(deadline: .now() + 1.5) { [weak self] in
                guard let self, self.pads[id] == nil,
                      let info = HIDDevices.shared.connected.first(where: { $0.id == id }), !info.gamepad else { return }
                let out = decoder.handBack()
                guard !out.isEmpty else { return }
                for (n, r) in out.enumerated() {
                    DispatchQueue.main.asyncAfter(deadline: .now() + 0.06 * Double(n)) { HIDOutput.send(r, to: device) }
                }
                ControllerLog.add("Controller takeover: \(name) not picked up by macOS after being handed back; set back as it started")
            }
        }
        if p.decoder.kind == .switchPro, !p.twin {
            homeSent[id] = nil; playerSent[id] = nil
            DispatchQueue.main.asyncAfter(deadline: .now() + 0.5) { [weak self] in self?.updateHomeLights() }
        }
        IOHIDDeviceRegisterInputReportCallback(p.device, p.buffer, 0, nil, nil)
        p.buffer.deallocate()
        owned.remove(id); ControllerDevices.shared.refreshSoon()
        ownedKinds = Set(pads.values.flatMap(\.decoder.kind.gameControllerCategories))
        rumbleEnds[id] = nil
        MappedGamepads.shared.publish("owned:\(id)", name: "", buttons: nil, axes: [:])
    }

    private func report(_ bytes: [UInt8], id: UInt64) {
        guard var pad = pads[id], !pad.twin else { return }
        pad.reports += 1
        let hadAddress = pad.decoder.address
        let s = pad.decoder.decode(bytes)
        if let mac = pad.decoder.address, mac != hadAddress { pad.address = mac; pads[id] = pad; markTwins() }
        let now = ProcessInfo.processInfo.systemUptime
        let repairs = pad.decoder.repairs(after: bytes, at: now)
        if let hold = pad.decoder.keepUSB(at: now) { HIDOutput.send(hold, to: pad.device) }
        pads[id] = pad
        if !repairs.isEmpty {
            for (n, out) in repairs.enumerated() {
                DispatchQueue.main.asyncAfter(deadline: .now() + 0.06 * Double(n)) { HIDOutput.send(out, to: pad.device) }
            }
            repairCount += 1
            if repairCount <= 3 || repairCount % 20 == 0 {
                ControllerLog.add("Controller takeover: \(pad.decoder.kind.name) had its \(bytes.first == 0x3F ? "full reports" : "motion") switched off by another program; turned back on (\(repairCount) time\(repairCount == 1 ? "" : "s"))")
            }
        }
        guard let s else { return }
        if let g = s.gyro, let a = s.acceleration, pad.decoder.motionReady(now: now, since: pad.started) {
            MappedGamepads.shared.publishMotion("owned:\(id)", gyro: g, acceleration: a)
        }
        if let t = s.touches { MappedGamepads.shared.publishTouch("owned:\(id)", t) }
        MappedGamepads.shared.publish("owned:\(id)", name: pad.decoder.kind.name, buttons: s.buttons, axes: s.axes)
    }

    /// Buzzes one controller; a newer rumble replaces the stop of an older one.
    func rumble(_ id: UInt64, strength: Double, seconds: Double) {
        guard pads[id] != nil, strength.isFinite, strength > 0 else { return }
        send(id, strength)
        let length = max(0.05, min(1, seconds))
        rumbleEnds[id] = Date().addingTimeInterval(length)
        DispatchQueue.main.asyncAfter(deadline: .now() + length + 0.01) { [self] in
            guard let end = rumbleEnds[id], end <= Date() else { return }
            rumbleEnds[id] = nil
            send(id, 0)
        }
    }
    private var rumbleEnds: [UInt64: Date] = [:]

    /// Home rings (Switch Pro) Nokcandu reads now, at this brightness (0…1). Others have no such light; a send that
    /// fails changes nothing.
    private(set) var homeBrightness: Double?
    /// What each Switch Pro's Home ring was last sent, by macOS's id.
    private var homeSent: [UInt64: Double] = [:]
    /// Decoders for Switch Pros macOS reads (only their packet counter is used).
    private var lightDecoders: [UInt64: TakeoverPadDecoder] = [:]
    private var terminationObserver: NSObjectProtocol?
    func setHomeLight(_ brightness: Double?) {
        homeBrightness = brightness
        if brightness != nil, terminationObserver == nil {
            terminationObserver = NotificationCenter.default.addObserver(forName: NSApplication.willTerminateNotification, object: nil, queue: .main) { _ in
                MainActor.assumeIsolated { ControllerTakeover.shared.homeLightsOffNow() }
            }
        }
        updateHomeLights()
    }
    /// Sends the Home ring to every Switch Pro connected, Nokcandu's or macOS's, that doesn't show it yet. A
    /// controller that ignores it changes nothing else. Turned off (nil): back to off where Nokcandu lit it.
    func updateHomeLights() {
        let want = homeBrightness ?? 0
        for (id, var p) in pads where p.decoder.kind == .switchPro && !p.twin && homeSent[id] != want {
            guard homeBrightness != nil || (homeSent[id] ?? 0) > 0, let r = p.decoder.homeLight(want) else { continue }
            pads[id] = p
            HIDOutput.send(r, to: p.device)
            homeSent[id] = want
        }
        let pros = HIDDevices.shared.connected.filter { TakeoverPad.find(vendor: $0.vendorID, product: $0.productID) == .switchPro && pads[$0.id] == nil }
        let live = Set(pros.map(\.id)).union(pads.keys)
        homeSent = homeSent.filter { live.contains($0.key) }
        lightDecoders = lightDecoders.filter { live.contains($0.key) }
        for info in pros where homeSent[info.id] != want {
            guard homeBrightness != nil || (homeSent[info.id] ?? 0) > 0, let device = HIDDevices.shared.device(info.id) else { continue }
            var d = lightDecoders[info.id] ?? TakeoverPadDecoder(.switchPro, bluetooth: info.bluetooth)
            guard let r = d.homeLight(want) else { continue }
            lightDecoders[info.id] = d
            HIDOutput.send(r, to: device)
            homeSent[info.id] = want
        }
    }
    /// Quitting: Home rings Nokcandu lit go off, sent straight away.
    private func homeLightsOffNow() {
        for (id, b) in homeSent where b > 0 {
            if var p = pads[id], var r = p.decoder.homeLight(0) {
                _ = IOHIDDeviceSetReport(p.device, kIOHIDReportTypeOutput, CFIndex(r[0]), &r, r.count)
            } else if let device = HIDDevices.shared.device(id), var d = lightDecoders[id], var r = d.homeLight(0) {
                _ = IOHIDDeviceSetReport(device, kIOHIDReportTypeOutput, CFIndex(r[0]), &r, r.count)
            }
        }
    }
    /// Each Switch Pro Nokcandu holds shows its player (Controllers panel) on its player lights.
    func updatePlayerLights() { for id in pads.keys { sendPlayerLights(id) } }
    private var playerSent: [UInt64: Int] = [:]
    private func sendPlayerLights(_ id: UInt64, force: Bool = false) {
        guard var p = pads[id], p.decoder.kind == .switchPro, !p.twin else { return }
        let devices = ControllerDevices.shared
        let player = devices.connected.first { $0.registryID == id }.map { devices.windowsPlayer($0.key).player } ?? 1
        guard force || playerSent[id] != player, let r = p.decoder.playerLights(player) else { return }
        pads[id] = p
        HIDOutput.send(r, to: p.device)
        playerSent[id] = player
    }
    private var repairCount = 0
    private func send(_ id: UInt64, _ strength: Double) {
        guard var p = pads[id], !p.twin else { return }
        let r = p.decoder.rumble(low: strength, high: strength)
        pads[id] = p
        HIDOutput.send(r, to: p.device)
    }

    // MARK: DualSense adaptive triggers

    /// GameController can't set the triggers of a DualSense taken from macOS, so Nokcandu writes them in its
    /// output reports. What every taken-over DualSense should have, as raw effects (left, right).
    private var triggerEffects: [[UInt8]] = [offEffect, offEffect]
    private var triggersSent: [UInt64: [[UInt8]]] = [:]
    static let offEffect = StreamAdaptiveTrigger.off.rawEffect
    /// Whether a DualSense is taken over now (its triggers are set here, not through GameController).
    var hasDualSense: Bool { pads.values.contains { $0.decoder.kind == .ps5 && !$0.twin } }

    /// Sets the adaptive triggers of every DualSense taken over (raw effects, type then ten bytes; nil: normal).
    func setDualSenseTriggers(left: [UInt8]?, right: [UInt8]?) {
        triggerEffects = [left ?? Self.offEffect, right ?? Self.offEffect]
        for (id, p) in pads where p.decoder.kind == .ps5 { sendTriggers(id) }
    }

    private func sendTriggers(_ id: UInt64) {
        guard var p = pads[id], !p.twin, p.decoder.kind == .ps5 else { return }
        let want = triggerEffects
        // Never set (normal since it connected) and still normal: nothing to send.
        guard triggersSent[id] != want, triggersSent[id] != nil || want != [Self.offEffect, Self.offEffect],
              let r = p.decoder.triggers(left: want[0], right: want[1]) else { return }
        pads[id] = p
        HIDOutput.send(r, to: p.device)
        triggersSent[id] = want
    }

    private var steamNoteLogged = false
    /// When Steam is running and its Steam Input reads one of these controllers: what to change, else nil.
    static func steamInputNote(for kinds: Set<TakeoverPad>) -> String? {
        guard NSWorkspace.shared.runningApplications.contains(where: { $0.bundleIdentifier == "com.valvesoftware.steam" }) else { return nil }
        let url = FileManager.default.homeDirectoryForCurrentUser.appendingPathComponent("Library/Application Support/Steam/config/config.vdf")
        guard let text = try? String(contentsOf: url, encoding: .utf8) else { return nil }
        let both = SteamInputSupport.readsItself(configVDF: text).intersection(kinds)
        guard !both.isEmpty else { return nil }
        let names = both.map(\.name).sorted().joined(separator: ", ")
        return "Steam Input is set to read the \(names). If a Steam game doesn't see the controller in a layer that hands it over, that's why: Steam loses the controller when Nokcandu takes it and doesn't pick it back up. Turn Steam Input off for that game (Properties → Controller → Disable Steam Input) or for these controllers (Steam → Settings → Controller)."
    }
    /// Bluetooth connections of Switch Pros also plugged in by USB (left alone).
    var twinIDs: Set<UInt64> { Set(pads.filter { $0.value.twin }.keys) }
    var ownedKindsSet: Set<TakeoverPad> { Set(pads.values.map(\.decoder.kind)) }

    /// Whether a GameController controller is a copy of one taken over (ignored while it is).
    /// The device Nokcandu opened for a controller it holds (nil: not taken over).
    func device(_ registryID: UInt64) -> IOHIDDevice? { pads[registryID]?.device }
    func isTakenOver(category: String?) -> Bool { category.map { ownedKinds.contains($0) } ?? false }
    var summary: [String] { pads.values.map { "\($0.decoder.kind.name) (\($0.decoder.bluetooth ? "Bluetooth" : "USB")): taken from macOS" }.sorted() }
}
