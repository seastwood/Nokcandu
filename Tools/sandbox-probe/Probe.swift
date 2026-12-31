// Sandboxed feasibility probe for an App Store edition of the remapper.
// It never ships in Nokcandu. See README.md in this folder for how to build and run it.
//
// What it checks, each printed as one JSON line:
//   sandbox        the process really runs in the App Sandbox
//   hid            IOHIDManager opens and sees controllers (GamePad, Joystick, MultiAxis), and input arrives
//   hid-any        how many HID devices the sandbox lets the manager see and open (to compare variants without a pad)
//   post-access    CGPreflightPostEventAccess before/after CGRequestPostEventAccess
//   post-*         keys, a held key (with and without auto-repeat) and relative mouse moves posted to the target app
//   socket-*       unix-domain sockets to and from an unsandboxed peer, in the places a link protocol could use
//   xpc            a Mach-service XPC call to an unsandboxed launchd agent
import AppKit
import CoreGraphics
import Darwin
import Foundation
import GameController
import IOKit.hid
import Security

let probeDefaults = ProcessInfo.processInfo.arguments

func argument(_ name: String) -> String? {
    guard let i = probeDefaults.firstIndex(of: name), i + 1 < probeDefaults.count else { return nil }
    return probeDefaults[i + 1]
}

func flag(_ name: String) -> Bool { probeDefaults.contains(name) }

func emit(_ test: String, _ fields: [String: Any]) {
    var all = fields
    all["test"] = test
    if let data = try? JSONSerialization.data(withJSONObject: all, options: [.sortedKeys]),
       let line = String(data: data, encoding: .utf8) {
        print(line)
        fflush(stdout)
    }
}

func pause(_ seconds: Double) { Thread.sleep(forTimeInterval: seconds) }

// MARK: - Sandbox

func checkSandbox() {
    let env = ProcessInfo.processInfo.environment
    emit("sandbox", [
        "containerID": env["APP_SANDBOX_CONTAINER_ID"] ?? "",
        "home": NSHomeDirectory().replacingOccurrences(of: NSUserName(), with: "~user"),
        "sandboxed": env["APP_SANDBOX_CONTAINER_ID"] != nil,
    ])
}

// MARK: - HID

final class HIDCounter {
    var values = 0
    var devices = Set<String>()
}

func deviceProperty(_ device: IOHIDDevice, _ key: String) -> Any? {
    IOHIDDeviceGetProperty(device, key as CFString)
}

func describe(_ device: IOHIDDevice) -> [String: Any] {
    [
        "vendor": (deviceProperty(device, kIOHIDVendorIDKey) as? Int) ?? 0,
        "product": (deviceProperty(device, kIOHIDProductIDKey) as? Int) ?? 0,
        "transport": (deviceProperty(device, kIOHIDTransportKey) as? String) ?? "",
        "usagePage": (deviceProperty(device, kIOHIDPrimaryUsagePageKey) as? Int) ?? 0,
        "usage": (deviceProperty(device, kIOHIDPrimaryUsageKey) as? Int) ?? 0,
        "name": (deviceProperty(device, kIOHIDProductKey) as? String) ?? "",
    ]
}

func checkHID(seconds: Double) {
    let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    let matches: [[String: Int]] = [
        [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_GamePad],
        [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_Joystick],
        [kIOHIDDeviceUsagePageKey: kHIDPage_GenericDesktop, kIOHIDDeviceUsageKey: kHIDUsage_GD_MultiAxisController],
    ]
    IOHIDManagerSetDeviceMatchingMultiple(manager, matches as CFArray)
    let counter = HIDCounter()
    let context = Unmanaged.passRetained(counter).toOpaque()
    IOHIDManagerRegisterInputValueCallback(manager, { context, _, sender, _ in
        guard let context else { return }
        let counter = Unmanaged<HIDCounter>.fromOpaque(context).takeUnretainedValue()
        counter.values += 1
        if let sender { counter.devices.insert(String(describing: sender)) }
    }, context)
    IOHIDManagerScheduleWithRunLoop(manager, CFRunLoopGetMain(), CFRunLoopMode.defaultMode.rawValue)
    let open = IOHIDManagerOpen(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    let devices = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>) ?? []
    var listed: [[String: Any]] = []
    for device in devices {
        var d = describe(device)
        d["open"] = String(format: "0x%08x", IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone)))
        listed.append(d)
    }
    if !devices.isEmpty && seconds > 0 {
        emit("hid-waiting", ["seconds": seconds, "hint": "move a stick or press buttons now"])
    }
    let deadline = Date().addingTimeInterval(devices.isEmpty ? 0.5 : seconds)
    while Date() < deadline { CFRunLoopRunInMode(.defaultMode, 0.05, false) }
    emit("hid", [
        "managerOpen": String(format: "0x%08x", open),
        "controllers": listed,
        "inputValues": counter.values,
        "gameControllerFramework": GCController.controllers().map { $0.vendorName ?? "?" },
    ])
    for device in devices { IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone)) }
    IOHIDManagerClose(manager, IOOptionBits(kIOHIDOptionsTypeNone))
    Unmanaged<HIDCounter>.fromOpaque(context).release()
}

/// Without a controller attached, compares what the sandbox lets the manager see and open across variants.
/// Keyboards and mice are never opened: that needs Input Monitoring, which is a separate question. The manager itself
/// isn't opened either (that would open every matching device, keyboards included); devices are opened one by one.
func checkAnyHID() {
    let manager = IOHIDManagerCreate(kCFAllocatorDefault, IOOptionBits(kIOHIDOptionsTypeNone))
    IOHIDManagerSetDeviceMatching(manager, nil)
    let devices = (IOHIDManagerCopyDevices(manager) as? Set<IOHIDDevice>) ?? []
    var opened = 0, refused: [String: Int] = [:], skipped = 0
    for device in devices {
        let d = describe(device)
        if (d["usagePage"] as? Int) == kHIDPage_GenericDesktop,
           [kHIDUsage_GD_Keyboard, kHIDUsage_GD_Keypad, kHIDUsage_GD_Mouse].contains(d["usage"] as? Int ?? 0) {
            skipped += 1
            continue
        }
        let r = IOHIDDeviceOpen(device, IOOptionBits(kIOHIDOptionsTypeNone))
        if r == kIOReturnSuccess {
            opened += 1
            IOHIDDeviceClose(device, IOOptionBits(kIOHIDOptionsTypeNone))
        } else {
            refused[String(format: "0x%08x", r), default: 0] += 1
        }
    }
    emit("hid-any", [
        "seen": devices.count, "opened": opened, "refused": refused, "skippedKeyboardsAndMice": skipped,
    ])
}

// MARK: - Posting events

func checkPostAccess(request: Bool) -> Bool {
    let before = CGPreflightPostEventAccess()
    var requested: Any = NSNull()
    if request && !before { requested = CGRequestPostEventAccess() }
    let after = CGPreflightPostEventAccess()
    emit("post-access", ["before": before, "requested": requested, "after": after,
                         "listenPreflight": CGPreflightListenEventAccess()])
    return after
}

let keyA: CGKeyCode = 0, keyS: CGKeyCode = 1, keyD: CGKeyCode = 2, keyF: CGKeyCode = 3, keyB: CGKeyCode = 11
let keyF5: CGKeyCode = 96, keyF6: CGKeyCode = 97

func key(_ code: CGKeyCode, down: Bool, repeatFlag: Bool = false, source: CGEventSource?, pid: pid_t? = nil) -> Bool {
    guard let e = CGEvent(keyboardEventSource: source, virtualKey: code, keyDown: down) else { return false }
    if repeatFlag { e.setIntegerValueField(.keyboardEventAutorepeat, value: 1) }
    if let pid { e.postToPid(pid) } else { e.post(tap: .cghidEventTap) }
    return true
}

func tap(_ code: CGKeyCode, source: CGEventSource?, pid: pid_t? = nil) {
    _ = key(code, down: true, source: source, pid: pid)
    pause(0.03)
    _ = key(code, down: false, source: source, pid: pid)
    pause(0.05)
}

/// Moves the pointer by (dx, dy) per step. With `relativeOnly`, the location stays where it is and only the delta
/// fields carry the motion (what a game with a captured cursor reads).
func moveMouse(steps: Int, dx: Int, dy: Int, relativeOnly: Bool, source: CGEventSource?) -> Int {
    var posted = 0
    for _ in 0..<steps {
        let here = CGEvent(source: nil)?.location ?? .zero
        let to = relativeOnly ? here : CGPoint(x: here.x + CGFloat(dx), y: here.y + CGFloat(dy))
        guard let e = CGEvent(mouseEventSource: source, mouseType: .mouseMoved, mouseCursorPosition: to,
                              mouseButton: .left) else { continue }
        e.setIntegerValueField(.mouseEventDeltaX, value: Int64(dx))
        e.setIntegerValueField(.mouseEventDeltaY, value: Int64(dy))
        e.post(tap: .cghidEventTap)
        posted += 1
        pause(0.008)
    }
    return posted
}

func activate(pid: pid_t) -> Bool {
    guard let app = NSRunningApplication(processIdentifier: pid) else { return false }
    DispatchQueue.main.sync {
        NSApp.yieldActivation(to: app)
        _ = app.activate()
    }
    for _ in 0..<40 {
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == pid { return true }
        pause(0.05)
    }
    return false
}

func checkPosting(targetPID: pid_t) {
    let source = CGEventSource(stateID: .hidSystemState)
    // 1. Posted to the target's process directly; it needn't be in front.
    tap(keyB, source: source, pid: targetPID)
    emit("post-pid", ["key": "B", "note": "the target reports what it received"])

    // 2. Through the HID event tap, with the target in front.
    let front = activate(pid: targetPID)
    guard front else {
        // Through the HID tap, keys go to whatever is in front; never type into another app.
        emit("post-keys", ["skipped": "the target could not be brought to the front"])
        return
    }
    pause(0.3)
    var stoppedEarly = false
    func stillInFront() -> Bool {
        if NSWorkspace.shared.frontmostApplication?.processIdentifier == targetPID { return true }
        stoppedEarly = true
        return false
    }
    tap(keyA, source: source)
    // Held key with auto-repeat events, as a held remapped key would send.
    var stateWhileHeld = false
    var stateWhileHeldNoRepeat = false
    keys: do {
    guard stillInFront() else { break keys }
    _ = key(keyS, down: true, source: source)
    for i in 0..<30 {
        pause(0.033)
        guard stillInFront() else { break }
        _ = key(keyS, down: true, repeatFlag: true, source: source)
        if i == 15 { stateWhileHeld = CGEventSource.keyState(.combinedSessionState, key: keyS) }
    }
    _ = key(keyS, down: false, source: source)
    pause(0.1)
    // Held key without auto-repeat: one down, one second, one up.
    guard stillInFront() else { break keys }
    _ = key(keyD, down: true, source: source)
    pause(0.5)
    stateWhileHeldNoRepeat = CGEventSource.keyState(.combinedSessionState, key: keyD)
    pause(0.5)
    _ = key(keyD, down: false, source: source)
    pause(0.1)
    // A modifier held across another key (shift + F).
    guard stillInFront() else { break keys }
    if let down = CGEvent(keyboardEventSource: source, virtualKey: 56, keyDown: true) { down.flags = .maskShift; down.post(tap: .cghidEventTap) }
    pause(0.03)
    if let f = CGEvent(keyboardEventSource: source, virtualKey: keyF, keyDown: true) { f.flags = .maskShift; f.post(tap: .cghidEventTap) }
    pause(0.03)
    if let f = CGEvent(keyboardEventSource: source, virtualKey: keyF, keyDown: false) { f.flags = .maskShift; f.post(tap: .cghidEventTap) }
    pause(0.03)
    if let up = CGEvent(keyboardEventSource: source, virtualKey: 56, keyDown: false) { up.post(tap: .cghidEventTap) }
    pause(0.1)
    }
    emit("post-keys", ["targetInFront": front, "stoppedBecauseTargetLostFront": stoppedEarly,
                       "keyStateWhileHeldRepeat": stateWhileHeld,
                       "keyStateWhileHeldNoRepeat": stateWhileHeldNoRepeat])

    // 3. Relative mouse movement: free cursor, then with the target holding the cursor still like a game.
    guard stillInFront() else { emit("post-mouse", ["skipped": "the target lost the front"]); return }
    tap(keyF6, source: source, pid: targetPID)  // the target zeroes its mouse counters (anything the hand did before doesn't count)
    pause(0.2)
    let before = CGEvent(source: nil)?.location ?? .zero
    let freeMoves = moveMouse(steps: 50, dx: 4, dy: 2, relativeOnly: false, source: source)
    pause(0.2)
    let after = CGEvent(source: nil)?.location ?? .zero
    tap(keyF5, source: source, pid: targetPID)  // the target captures the cursor (CGAssociateMouseAndMouseCursorPosition(false))
    pause(0.3)
    let capturedMoves = moveMouse(steps: 50, dx: -3, dy: 5, relativeOnly: true, source: source)
    pause(0.2)
    tap(keyF5, source: source, pid: targetPID)  // and releases it
    emit("post-mouse", ["freeMovesPosted": freeMoves, "cursorMovedBy": [after.x - before.x, after.y - before.y],
                        "capturedMovesPosted": capturedMoves,
                        "expectedFree": [200, 100], "expectedCaptured": [-150, 250]])
}

// MARK: - Sockets

func sockaddrFor(_ path: String) -> sockaddr_un? {
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8)
    guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { return nil }
    withUnsafeMutableBytes(of: &addr.sun_path) { raw in
        for (i, b) in bytes.enumerated() { raw[i] = b }
    }
    addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    return addr
}

func errnoText(_ code: Int32) -> String { "\(code) \(String(cString: strerror(code)))" }

/// Connects to a socket the unsandboxed target is listening on.
func connectTo(_ path: String, test: String) {
    guard var addr = sockaddrFor(path) else { emit(test, ["error": "path too long"]); return }
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    defer { close(fd) }
    let r = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
    if r != 0 { let e = errno; emit(test, ["path": redact(path), "connected": false, "errno": errnoText(e)]); return }
    let msg = "hello from sandbox\n"
    _ = msg.withCString { write(fd, $0, strlen($0)) }
    var buf = [UInt8](repeating: 0, count: 128)
    let n = read(fd, &buf, buf.count)
    emit(test, ["path": redact(path), "connected": true,
                "reply": n > 0 ? String(decoding: buf[0..<n], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) : ""])
}

/// Listens on a socket inside a folder the sandbox can write, and waits for the unsandboxed target to connect.
/// Also reports what the link protocol needs from the peer: uid, pid and code signature.
func listenAt(_ path: String, test: String, wait: Double) {
    unlink(path)
    guard var addr = sockaddrFor(path) else { emit(test, ["path": redact(path), "error": "path too long (\(path.utf8.count) bytes)"]); return }
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    defer { close(fd); unlink(path) }
    let b = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
    if b != 0 { let e = errno; emit(test, ["path": redact(path), "bound": false, "errno": errnoText(e)]); return }
    chmod(path, 0o600)
    listen(fd, 1)
    var flags = fcntl(fd, F_GETFL); flags |= O_NONBLOCK; _ = fcntl(fd, F_SETFL, flags)
    let deadline = Date().addingTimeInterval(wait)
    var client: Int32 = -1
    while Date() < deadline {
        client = accept(fd, nil, nil)
        if client >= 0 { break }
        pause(0.05)
    }
    if client < 0 { emit(test, ["path": redact(path), "bound": true, "peerConnected": false]); return }
    defer { close(client) }
    var cflags = fcntl(client, F_GETFL); cflags &= ~O_NONBLOCK; _ = fcntl(client, F_SETFL, cflags)
    var uid: uid_t = 0, gid: gid_t = 0
    let gotIDs = getpeereid(client, &uid, &gid) == 0
    var pid: pid_t = 0
    var len = socklen_t(MemoryLayout<pid_t>.size)
    let gotPID = getsockopt(client, SOL_LOCAL, LOCAL_PEERPID, &pid, &len) == 0
    let signing = gotPID ? peerSignature([kSecGuestAttributePid: pid] as CFDictionary) : "no pid"
    var token = audit_token_t()
    var tokenLen = socklen_t(MemoryLayout<audit_token_t>.size)
    var signingByToken = "no audit token"
    if getsockopt(client, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &tokenLen) == 0 {
        let tokenData = withUnsafeBytes(of: &token) { Data($0) }
        signingByToken = peerSignature([kSecGuestAttributeAudit: tokenData] as CFDictionary)
    }
    var buf = [UInt8](repeating: 0, count: 128)
    let n = read(client, &buf, buf.count)
    _ = "hello from sandbox server\n".withCString { write(client, $0, strlen($0)) }
    emit(test, ["path": redact(path), "bound": true, "peerConnected": true,
                "peerUIDMatches": gotIDs && uid == getuid(), "peerPID": gotPID, "peerSignatureByPID": signing, "peerSignatureByAuditToken": signingByToken,
                "received": n > 0 ? String(decoding: buf[0..<n], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) : ""])
}

/// What the link protocol's trust check needs: the connecting process's signing identifier.
func peerSignature(_ attributes: CFDictionary) -> String {
    var code: SecCode?
    let s = SecCodeCopyGuestWithAttributes(nil, attributes, [], &code)
    guard s == errSecSuccess, let code else { return "SecCodeCopyGuestWithAttributes \(s)" }
    var staticCode: SecStaticCode?
    let c = SecCodeCopyStaticCode(code, [], &staticCode)
    guard c == errSecSuccess, let staticCode else { return "guest found; SecCodeCopyStaticCode \(c)" }
    var info: CFDictionary?
    let i = SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info)
    guard i == errSecSuccess, let dict = info as? [String: Any] else { return "static code; SecCodeCopySigningInformation \(i)" }
    let valid = SecCodeCheckValidity(code, [], nil)
    return "ok, identifier \(dict[kSecCodeInfoIdentifier as String] as? String ?? "?"), valid \(valid == errSecSuccess)"
}

func redact(_ path: String) -> String {
    var p = path.replacingOccurrences(of: "/Users/\(NSUserName())", with: "~")
    if let team = argument("--team"), !team.isEmpty { p = p.replacingOccurrences(of: team, with: "TEAMID") }
    return p
}

// MARK: - XPC

@objc(ProbePeer) protocol ProbePeer {
    func ping(_ text: String, reply: @escaping (String) -> Void)
}

func checkXPC(service: String) {
    let connection = NSXPCConnection(machServiceName: service, options: [])
    connection.remoteObjectInterface = NSXPCInterface(with: ProbePeer.self)
    let done = DispatchSemaphore(value: 0)
    var result: [String: Any] = ["service": service]
    let lock = NSLock()
    func set(_ key: String, _ value: Any) { lock.lock(); if result[key] == nil { result[key] = value }; lock.unlock() }
    connection.resume()
    let proxy = connection.remoteObjectProxyWithErrorHandler { error in
        set("error", (error as NSError).code)
        done.signal()
    } as? ProbePeer
    proxy?.ping("hello from sandbox") { reply in
        set("reply", reply)
        done.signal()
    }
    if done.wait(timeout: .now() + 3) == .timedOut { set("error", "timeout") }
    connection.invalidate()
    lock.lock(); let final = result; lock.unlock()
    emit("xpc", final)
}

// MARK: - Main

final class ProbeDelegate: NSObject, NSApplicationDelegate {
    func applicationDidFinishLaunching(_ notification: Notification) {
        Thread.detachNewThread { runProbe(); DispatchQueue.main.async { NSApp.terminate(nil) } }
    }
}

func runProbe() {
    emit("start", ["variant": argument("--variant") ?? "?", "macOS": ProcessInfo.processInfo.operatingSystemVersionString])
    checkSandbox()
    DispatchQueue.main.sync { checkHID(seconds: Double(argument("--hid-seconds") ?? "0") ?? 0) }
    DispatchQueue.main.sync { checkAnyHID() }
    let allowed = checkPostAccess(request: flag("--request-post"))
    if let pidText = argument("--target-pid"), let pid = pid_t(pidText) {
        if allowed { checkPosting(targetPID: pid) } else { emit("post-keys", ["skipped": "no post-event access"]) }
    }
    if let path = argument("--connect") { connectTo(path, test: "socket-connect-tmp") }
    let containerSocket = NSHomeDirectory() + "/l.sock"
    if flag("--listen-container") { listenAt(containerSocket, test: "socket-listen-container", wait: 4) }
    if let group = argument("--group") {
        let url = FileManager.default.containerURL(forSecurityApplicationGroupIdentifier: group)
        if let url {
            try? FileManager.default.createDirectory(at: url, withIntermediateDirectories: true)
            listenAt(url.path + "/l.sock", test: "socket-listen-group", wait: 4)
        } else {
            emit("socket-listen-group", ["error": "no container URL for the group (entitlement missing?)"])
        }
    }
    if let service = argument("--xpc") { checkXPC(service: service) }
    emit("done", [:])
}

let app = NSApplication.shared
let delegate = ProbeDelegate()
app.delegate = delegate
app.setActivationPolicy(.regular)
app.run()
