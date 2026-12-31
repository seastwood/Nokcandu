// Unsandboxed peer for the sandbox probe (Probe.swift). It never ships in Nokcandu.
//
// GUI mode (default): a window that records the key and mouse events it receives, serves a unix socket for the probe
// to connect to, and connects to sockets the probe serves. Its summary is rewritten to --out after every change.
// F5 captures and releases the cursor the way a game does (CGAssociateMouseAndMouseCursorPosition); F6 zeroes the
// mouse counters.
//
// Agent mode (--xpc-agent NAME): an NSXPCListener on a Mach service, run by launchd (see run.sh).
import AppKit
import CoreGraphics
import Darwin
import Foundation

let targetArgs = ProcessInfo.processInfo.arguments

func targetArgument(_ name: String) -> String? {
    guard let i = targetArgs.firstIndex(of: name), i + 1 < targetArgs.count else { return nil }
    return targetArgs[i + 1]
}

// MARK: - XPC agent

@objc(ProbePeer) protocol ProbePeer {
    func ping(_ text: String, reply: @escaping (String) -> Void)
}

final class Peer: NSObject, ProbePeer, NSXPCListenerDelegate {
    func ping(_ text: String, reply: @escaping (String) -> Void) { reply("pong from unsandboxed agent") }
    func listener(_ listener: NSXPCListener, shouldAcceptNewConnection c: NSXPCConnection) -> Bool {
        c.exportedInterface = NSXPCInterface(with: ProbePeer.self)
        c.exportedObject = self
        c.resume()
        return true
    }
}

if let service = targetArgument("--xpc-agent") {
    let peer = Peer()
    let listener = NSXPCListener(machServiceName: service)
    listener.delegate = peer
    listener.resume()
    RunLoop.main.run()
    exit(0)
}

// MARK: - Recording

struct KeyRecord {
    var downs = 0, repeats = 0, ups = 0
    var firstDown: Date?
    var heldSeconds = 0.0
    var shift = false
}

final class Recorder {
    let lock = NSLock()
    var keys: [Int: KeyRecord] = [:]
    var freeMove = (count: 0, dx: 0.0, dy: 0.0)
    var capturedMove = (count: 0, dx: 0.0, dy: 0.0)
    var captured = false
    var sockets: [String: Any] = [:]
    let out: String?
    var pending = false

    init(out: String?) { self.out = out }

    func change(_ body: (Recorder) -> Void) {
        lock.lock(); body(self); lock.unlock()
        scheduleWrite()
    }

    func scheduleWrite() {
        guard out != nil else { return }
        lock.lock(); defer { lock.unlock() }
        if pending { return }
        pending = true
        DispatchQueue.main.asyncAfter(deadline: .now() + 0.2) { self.write() }
    }

    func write() {
        lock.lock()
        pending = false
        var keyOut: [String: Any] = [:]
        for (code, r) in keys {
            keyOut[String(code)] = ["downs": r.downs, "repeats": r.repeats, "ups": r.ups,
                                    "heldSeconds": (r.heldSeconds * 100).rounded() / 100, "shift": r.shift]
        }
        let summary: [String: Any] = [
            "keys": keyOut,
            "mouseFree": ["count": freeMove.count, "dx": freeMove.dx, "dy": freeMove.dy],
            "mouseCaptured": ["count": capturedMove.count, "dx": capturedMove.dx, "dy": capturedMove.dy],
            "sockets": sockets,
            "pid": getpid(),
        ]
        lock.unlock()
        if let out, let data = try? JSONSerialization.data(withJSONObject: summary, options: [.sortedKeys, .prettyPrinted]) {
            try? data.write(to: URL(fileURLWithPath: out), options: .atomic)
        }
    }
}

let recorder = Recorder(out: targetArgument("--out"))

func record(_ event: NSEvent) {
    switch event.type {
    case .keyDown:
        recorder.change { r in
            var k = r.keys[Int(event.keyCode)] ?? KeyRecord()
            if event.isARepeat { k.repeats += 1 } else { k.downs += 1; k.firstDown = Date() }
            if event.modifierFlags.contains(.shift) { k.shift = true }
            r.keys[Int(event.keyCode)] = k
        }
        if event.keyCode == 97 && !event.isARepeat {
            recorder.change { r in r.freeMove = (0, 0, 0); r.capturedMove = (0, 0, 0) }
        }
        if event.keyCode == 96 && !event.isARepeat {
            recorder.change { r in r.captured.toggle() }
            CGAssociateMouseAndMouseCursorPosition(recorder.captured ? 0 : 1)
        }
    case .keyUp:
        recorder.change { r in
            var k = r.keys[Int(event.keyCode)] ?? KeyRecord()
            k.ups += 1
            if let d = k.firstDown { k.heldSeconds += Date().timeIntervalSince(d); k.firstDown = nil }
            r.keys[Int(event.keyCode)] = k
        }
    case .mouseMoved, .leftMouseDragged:
        recorder.change { r in
            if r.captured {
                r.capturedMove.count += 1; r.capturedMove.dx += event.deltaX; r.capturedMove.dy += event.deltaY
            } else {
                r.freeMove.count += 1; r.freeMove.dx += event.deltaX; r.freeMove.dy += event.deltaY
            }
        }
    default:
        break
    }
}

// MARK: - Sockets

func address(_ path: String) -> sockaddr_un? {
    var addr = sockaddr_un()
    addr.sun_family = sa_family_t(AF_UNIX)
    let bytes = Array(path.utf8)
    guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { return nil }
    withUnsafeMutableBytes(of: &addr.sun_path) { raw in for (i, b) in bytes.enumerated() { raw[i] = b } }
    addr.sun_len = UInt8(MemoryLayout<sockaddr_un>.size)
    return addr
}

func serve(_ path: String) {
    unlink(path)
    guard var addr = address(path) else { return }
    let fd = socket(AF_UNIX, SOCK_STREAM, 0)
    let ok = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } } == 0
    let bindError = errno
    recorder.change { $0.sockets["serveTmp"] = ok ? "listening" : "bind failed \(bindError)" }
    guard ok else { close(fd); return }
    chmod(path, 0o600)
    listen(fd, 4)
    Thread.detachNewThread {
        while true {
            let c = accept(fd, nil, nil)
            if c < 0 { continue }
            var buf = [UInt8](repeating: 0, count: 128)
            let n = read(c, &buf, buf.count)
            _ = "hello from target\n".withCString { write(c, $0, strlen($0)) }
            close(c)
            let got = n > 0 ? String(decoding: buf[0..<n], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) : ""
            recorder.change { $0.sockets["serveTmpReceived"] = got }
        }
    }
}

/// Keeps trying to connect to a socket the probe serves, for up to `seconds`.
func connectRepeatedly(_ path: String, key: String, seconds: Double) {
    Thread.detachNewThread {
        let deadline = Date().addingTimeInterval(seconds)
        var lastError: Int32 = 0
        while Date() < deadline {
            guard var addr = address(path) else { recorder.change { $0.sockets[key] = "path too long" }; return }
            let fd = socket(AF_UNIX, SOCK_STREAM, 0)
            let r = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
            if r == 0 {
                _ = "hello from target\n".withCString { write(fd, $0, strlen($0)) }
                var buf = [UInt8](repeating: 0, count: 128)
                let n = read(fd, &buf, buf.count)
                close(fd)
                let got = n > 0 ? String(decoding: buf[0..<n], as: UTF8.self).trimmingCharacters(in: .whitespacesAndNewlines) : ""
                recorder.change { $0.sockets[key] = "connected, received: \(got)" }
                return
            }
            lastError = errno
            close(fd)
            Thread.sleep(forTimeInterval: 0.1)
        }
        recorder.change { $0.sockets[key] = "never connected, last errno \(lastError) \(String(cString: strerror(lastError)))" }
    }
}

// MARK: - Window

final class TargetDelegate: NSObject, NSApplicationDelegate {
    var window: NSWindow?
    var monitor: Any?
    var servedPath: String?
    var termSource: DispatchSourceSignal?

    func applicationDidFinishLaunching(_ notification: Notification) {
        let mouse = NSEvent.mouseLocation
        let size = NSSize(width: 900, height: 700)
        let frame = NSRect(x: mouse.x - size.width / 2, y: mouse.y - size.height / 2, width: size.width, height: size.height)
        let w = NSWindow(contentRect: frame, styleMask: [.titled, .closable], backing: .buffered, defer: false)
        w.title = "Nokcandu sandbox probe target"
        w.acceptsMouseMovedEvents = true
        let label = NSTextField(labelWithString: "Receiving test input from the sandbox probe. It quits by itself.")
        label.frame = NSRect(x: 20, y: size.height / 2, width: size.width - 40, height: 24)
        w.contentView?.addSubview(label)
        w.makeKeyAndOrderFront(nil)
        window = w
        NSApp.activate()
        monitor = NSEvent.addLocalMonitorForEvents(matching: [.keyDown, .keyUp, .mouseMoved, .leftMouseDragged]) { e in
            record(e)
            return e.type == .keyDown || e.type == .keyUp ? nil : e  // swallow keys so nothing beeps
        }
        if let path = targetArgument("--serve") { servedPath = path; serve(path) }
        // Keep trying for most of the target's lifetime: the probe opens its sockets only after the HID wait.
        let connectSeconds = max(10, (Double(targetArgument("--quit-after") ?? "60") ?? 60) - 5)
        if let path = targetArgument("--connect-container") { connectRepeatedly(path, key: "connectContainer", seconds: connectSeconds) }
        if let path = targetArgument("--connect-group") { connectRepeatedly(path, key: "connectGroup", seconds: connectSeconds) }
        recorder.scheduleWrite()
        signal(SIGTERM, SIG_IGN)
        let term = DispatchSource.makeSignalSource(signal: SIGTERM, queue: .main)
        term.setEventHandler { NSApp.terminate(nil) }
        term.resume()
        termSource = term
        let seconds = Double(targetArgument("--quit-after") ?? "60") ?? 60
        DispatchQueue.main.asyncAfter(deadline: .now() + seconds) { NSApp.terminate(nil) }
    }

    func applicationWillTerminate(_ notification: Notification) {
        CGAssociateMouseAndMouseCursorPosition(1)
        if let servedPath { unlink(servedPath) }
        recorder.write()
    }

    func applicationShouldTerminateAfterLastWindowClosed(_ sender: NSApplication) -> Bool { true }
}

let targetApp = NSApplication.shared
let targetDelegate = TargetDelegate()
targetApp.delegate = targetDelegate
targetApp.setActivationPolicy(.regular)
targetApp.run()
