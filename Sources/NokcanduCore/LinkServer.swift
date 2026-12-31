// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import Security
import NokcanduLink

/// Nokcandu's side of the link protocol (`nokcandu_link.h`, docs/link-protocol.md): connectors such as the Tsuki
/// connector connect to `/tmp/nokcandu-<uid>/link-1.sock`, say hello, and get a datagram socket of their own for
/// state. Everything runs on the main queue; sockets are non-blocking, so a stalled connector never holds up the
/// remapper: a full state socket drops the update (the next one replaces it), and a connector that stops reading
/// its events is disconnected once its backlog passes `maxBacklog`.
@MainActor public final class LinkServer {
    public static let shared = LinkServer(path: PadSocketFolder.path() + "/" + NKL_SOCKET_NAME_STRING)

    /// One connected connector.
    public final class Connection: Identifiable, Equatable {
        public let id = UUID()
        /// The connecting process (for Tsuki: Tsuki itself, which loaded the connector).
        public let pid: pid_t
        public let name: String, version: String, host: String
        /// "TEAMID identifier", "identifier (ad-hoc)", or "unsigned", read from the process's code signature.
        public let signer: String
        public internal(set) var roles: UInt32
        public let connected = Date()
        let control: Int32
        let datagram: Int32
        var backlog = Data()
        /// The start of a control message whose rest hasn't arrived yet.
        var controlBuffer = Data()
        var sources: [DispatchSourceRead] = []
        var writeSource: DispatchSourceWrite?
        var padSequence: [UInt8: UInt32] = [:]
        /// A send failed: the connection is dropped on the next turn of the main queue, never inside the call that
        /// sent (that may be the pad engine's own output callback), and nothing more is sent meanwhile.
        var closing = false
        init(pid: pid_t, hello: nkl_hello, signer: String, control: Int32, datagram: Int32) {
            self.pid = pid
            var h = hello
            name = LinkServer.string(&h.name)
            version = LinkServer.string(&h.version)
            host = LinkServer.string(&h.host)
            self.signer = signer
            roles = hello.roles & LinkServer.acceptedRoles
            self.control = control
            self.datagram = datagram
        }
        public func has(_ role: UInt32) -> Bool { roles & role != 0 }
        public static func == (a: Connection, b: Connection) -> Bool { a === b }
    }

    /// Roles a connector may take in this version. Sending input into the remapper needs the user's Allow, which
    /// doesn't exist yet, so a connector asking only for that is refused.
    nonisolated static let acceptedRoles = UInt32(NKL_ROLE_OUTPUT_PADS.rawValue | NKL_ROLE_OUTPUT_KEYS.rawValue | NKL_ROLE_FEEDBACK.rawValue)
    public static let maxBacklog = 256 * 1024
    static let helloTimeout: TimeInterval = 2

    public let path: String
    public private(set) var connections: [Connection] = []
    /// Called after a connector connects, changes its roles or disconnects.
    public var changed: (() -> Void)?
    /// Feedback a connector sent for one of its slots.
    public var feedback: ((Connection, nkl_feedback) -> Void)?
    /// A log line (connections, refusals).
    public var log: ((String) -> Void)?
    /// Checks a connecting process before its hello is answered (tests replace it). Default: same user.
    public var allowPeer: (pid_t, uid_t) -> Bool = { _, uid in uid == getuid() }

    private var listener: Int32 = -1
    private var listenSource: DispatchSourceRead?
    private var pending: [Int32: (source: DispatchSourceRead, buffer: Data, pid: pid_t, token: UUID)] = [:]

    public init(path: String) { self.path = path }

    public var isListening: Bool { listener >= 0 }

    /// Starts listening. A private folder is made when missing; anything else in its place is refused.
    @discardableResult public func start() -> Bool {
        guard listener < 0 else { return true }
        let folder = (path as NSString).deletingLastPathComponent
        if folder == PadSocketFolder.path() {
            if !FileManager.default.fileExists(atPath: folder) { mkdir(folder, 0o700) }
            guard PadSocketFolder.isPrivate(folder) else { log?("Link: \(folder) isn't a private folder; not listening"); return false }
        }
        // A socket left by an earlier run: remove it only if it is a socket.
        var st = stat()
        if lstat(path, &st) == 0 {
            guard (st.st_mode & S_IFMT) == S_IFSOCK else { log?("Link: \(path) exists and isn't a socket; not listening"); return false }
            // Another Nokcandu (a development copy beside the installed one) already serves it: leave it alone.
            guard !Self.answers(path) else { log?("Link: another Nokcandu is serving \(path); not listening"); return false }
            unlink(path)
        }
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { close(fd); return false }
        withUnsafeMutableBytes(of: &addr.sun_path) { raw in
            raw.copyBytes(from: bytes)
            raw[bytes.count] = 0
        }
        let bound = withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { bind(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        }
        guard bound == 0, chmod(path, 0o600) == 0, listen(fd, 8) == 0 else { close(fd); unlink(path); return false }
        Self.nonBlocking(fd)
        listener = fd
        let s = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        s.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.acceptAll() } }
        s.resume()
        listenSource = s
        return true
    }

    public func stop() {
        for c in connections { drop(c, reason: nil) }
        for fd in Array(pending.keys) { closePending(fd) }
        if listener >= 0 {
            unlink(path)
            Self.cancel(listenSource.map { [$0] } ?? [], closing: [listener])
            listener = -1
        }
        listenSource = nil
    }

    // MARK: Accepting

    private func acceptAll() {
        while true {
            let fd = accept(listener, nil, nil)
            guard fd >= 0 else { return }
            Self.nonBlocking(fd)
            var one: Int32 = 1
            setsockopt(fd, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
            var uid = uid_t(), gid = gid_t()
            let pid = Self.peerPID(fd)
            guard getpeereid(fd, &uid, &gid) == 0, pid > 0, allowPeer(pid, uid) else {
                log?("Link: refused a connection from another user or an unknown process")
                close(fd); continue
            }
            let s = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
            s.setEventHandler { [weak self] in MainActor.assumeIsolated { self?.readHello(fd) } }
            let token = UUID()
            pending[fd] = (s, Data(), pid, token)
            s.resume()
            DispatchQueue.main.asyncAfter(deadline: .now() + Self.helloTimeout) { [weak self] in
                MainActor.assumeIsolated { if self?.pending[fd]?.token == token { self?.closePending(fd) } }
            }
        }
    }

    private func closePending(_ fd: Int32) {
        guard let p = pending.removeValue(forKey: fd) else { return }
        Self.cancel([p.source], closing: [fd])
    }

    private func readHello(_ fd: Int32) {
        guard var p = pending[fd] else { return }
        var buf = [UInt8](repeating: 0, count: Int(NKL_MAX_MESSAGE))
        let n = recv(fd, &buf, buf.count - p.buffer.count, 0)
        if n == 0 || (n < 0 && errno != EAGAIN && errno != EINTR) { closePending(fd); return }
        if n > 0 { p.buffer.append(contentsOf: buf[0..<n]); pending[fd] = p }
        let headerSize = MemoryLayout<nkl_header>.size
        guard p.buffer.count >= headerSize else { return }
        let h: nkl_header = Self.read(p.buffer, at: 0)
        guard h.magic == NKL_MAGIC, h.type == UInt16(NKL_MSG_HELLO.rawValue), h.length <= UInt32(NKL_MAX_MESSAGE) - UInt32(headerSize) else {
            refuse(fd, NKL_REFUSED_MALFORMED, "Not a link hello"); return
        }
        guard h.major == NKL_VERSION_MAJOR else { refuse(fd, NKL_REFUSED_VERSION, "Nokcandu speaks link version 1"); return }
        guard p.buffer.count >= headerSize + Int(h.length) else { return }
        let hello: nkl_hello = Self.read(p.buffer, at: headerSize, length: Int(h.length))
        guard hello.roles & Self.acceptedRoles != 0 else {
            refuse(fd, NKL_REFUSED_BLOCKED, "Input connectors aren't supported yet"); return
        }
        guard let helloSource = pending.removeValue(forKey: fd)?.source else { return }
        welcome(fd, hello: hello, pid: p.pid, helloSource: helloSource)
    }

    private func refuse(_ fd: Int32, _ reason: nkl_refused_reason, _ text: String) {
        var r = nkl_refused()
        r.reason = reason.rawValue
        Self.write(text, into: &r.text)
        _ = Self.message(NKL_MSG_REFUSED, r).withUnsafeBytes { Darwin.send(fd, $0.baseAddress, $0.count, 0) }
        log?("Link: refused a connector (\(text))")
        if pending[fd] != nil { closePending(fd) } else { close(fd) }
    }

    /// On success the hello's source is cancelled and the connection takes the descriptor; on failure the
    /// descriptor is closed only once that source's cancellation has finished.
    private func welcome(_ fd: Int32, hello: nkl_hello, pid: pid_t, helloSource: DispatchSourceRead) {
        var pair: [Int32] = [-1, -1]
        guard socketpair(AF_UNIX, SOCK_DGRAM, 0, &pair) == 0 else { Self.cancel([helloSource], closing: [fd]); return }
        for s in pair {
            Self.nonBlocking(s)
            var size: Int32 = 256 * 1024, one: Int32 = 1
            setsockopt(s, SOL_SOCKET, SO_SNDBUF, &size, socklen_t(MemoryLayout<Int32>.size))
            setsockopt(s, SOL_SOCKET, SO_RCVBUF, &size, socklen_t(MemoryLayout<Int32>.size))
            setsockopt(s, SOL_SOCKET, SO_NOSIGPIPE, &one, socklen_t(MemoryLayout<Int32>.size))
        }
        let c = Connection(pid: pid, hello: hello, signer: Self.signer(socket: fd), control: fd, datagram: pair[0])
        var w = nkl_welcome()
        w.major = UInt16(NKL_VERSION_MAJOR); w.minor = UInt16(NKL_VERSION_MINOR)
        w.roles = c.roles
        w.slots = UInt32(NKL_MAX_SLOTS)
        let sent = Self.sendWithDescriptor(fd, Self.message(NKL_MSG_WELCOME, w), descriptor: pair[1])
        close(pair[1])
        guard sent else { close(pair[0]); Self.cancel([helloSource], closing: [fd]); return }
        helloSource.cancel()
        let control = DispatchSource.makeReadSource(fileDescriptor: fd, queue: .main)
        control.setEventHandler { [weak self, weak c] in MainActor.assumeIsolated { if let c { self?.readControl(c) } } }
        let state = DispatchSource.makeReadSource(fileDescriptor: pair[0], queue: .main)
        state.setEventHandler { [weak self, weak c] in MainActor.assumeIsolated { if let c { self?.readState(c) } } }
        c.sources = [control, state]
        control.resume(); state.resume()
        connections.append(c)
        log?("Link: \(c.name) \(c.version) connected from \(c.host) (pid \(pid), \(c.signer))")
        changed?()
    }

    // MARK: Reading

    private func readControl(_ c: Connection) {
        var buf = [UInt8](repeating: 0, count: 4096)
        while true {
            let n = recv(c.control, &buf, buf.count, 0)
            if n == 0 || (n < 0 && errno != EAGAIN && errno != EINTR) { drop(c, reason: "closed"); return }
            if n < 0 { return }
            // Connectors send only short ROLES messages here; one may still be split across reads.
            var at = 0
            c.controlBuffer.append(contentsOf: buf[0..<n])
            let data = c.controlBuffer
            let headerSize = MemoryLayout<nkl_header>.size
            defer { c.controlBuffer = Data(data[at...]) }
            while data.count - at >= headerSize {
                let h: nkl_header = Self.read(data, at: at)
                guard h.magic == NKL_MAGIC, h.major == NKL_VERSION_MAJOR, Int(h.length) <= Int(NKL_MAX_MESSAGE) - headerSize else {
                    drop(c, reason: "malformed message"); return
                }
                guard Int(h.length) <= data.count - at - headerSize else { break }   // the rest comes in a later read
                if h.type == UInt16(NKL_MSG_ROLES.rawValue) {
                    let r: nkl_roles = Self.read(data, at: at + headerSize, length: Int(h.length))
                    let roles = r.roles & Self.acceptedRoles
                    if roles != c.roles { c.roles = roles; changed?() }
                }
                at += headerSize + Int(h.length)
            }
        }
    }

    private func readState(_ c: Connection) {
        var buf = [UInt8](repeating: 0, count: Int(NKL_MAX_MESSAGE))
        let headerSize = MemoryLayout<nkl_header>.size
        while true {
            let n = recv(c.datagram, &buf, buf.count, 0)
            guard n >= headerSize else { return }
            let data = Data(buf[0..<n])
            let h: nkl_header = Self.read(data, at: 0)
            guard h.magic == NKL_MAGIC, h.major == NKL_VERSION_MAJOR, Int(h.length) <= n - headerSize else { continue }
            if h.type == UInt16(NKL_MSG_FEEDBACK.rawValue), c.has(UInt32(NKL_ROLE_FEEDBACK.rawValue)) {
                var f: nkl_feedback = Self.read(data, at: headerSize, length: Int(h.length))
                guard f.slot < UInt8(NKL_MAX_SLOTS) else { continue }
                f.bytes = min(f.bytes, UInt16(MemoryLayout.size(ofValue: f.data)))
                feedback?(c, f)
            }
        }
    }

    private func drop(_ c: Connection, reason: String?) {
        guard let i = connections.firstIndex(where: { $0 === c }) else { return }
        connections.remove(at: i)
        c.closing = true
        // Each descriptor is closed only once every source watching it has been cancelled, so a new socket that
        // gets the same number can't receive the old sources' events.
        Self.cancel([c.sources[0]] + (c.writeSource.map { [$0] } ?? []), closing: [c.control])
        Self.cancel([c.sources[1]], closing: [c.datagram])
        c.writeSource = nil
        if let reason { log?("Link: \(c.name) disconnected (\(reason))") }
        changed?()
    }

    // MARK: Sending

    /// Sends one slot's state. False when it was dropped (the connector's buffer is full): send it again later.
    @discardableResult public func send(pad: nkl_pad, to c: Connection) -> Bool {
        var p = pad
        let next = (c.padSequence[p.slot] ?? 0) &+ 1
        c.padSequence[p.slot] = next
        p.sequence = next
        return sendState(Self.message(NKL_MSG_PAD, p), to: c)
    }
    public func send(devices: nkl_devices, to c: Connection) { sendState(Self.message(NKL_MSG_DEVICES, devices), to: c) }
    public func send(profile: nkl_profile, to c: Connection) { sendState(Self.message(NKL_MSG_PROFILE, profile), to: c) }

    @discardableResult private func sendState(_ m: Data, to c: Connection) -> Bool {
        guard !c.closing else { return false }
        // A full buffer drops this state; the caller sends a newer one later.
        return m.withUnsafeBytes { Darwin.send(c.datagram, $0.baseAddress, $0.count, 0) } == m.count
    }

    /// Ends a connection after the current call returns (see `Connection.closing`).
    private func dropLater(_ c: Connection, reason: String) {
        guard !c.closing else { return }
        c.closing = true
        DispatchQueue.main.async { [weak self] in MainActor.assumeIsolated { self?.drop(c, reason: reason) } }
    }

    /// Ordered events (keys, mouse buttons, wheel, motion). Never dropped: kept until the socket takes them, and
    /// the connector is disconnected if it stops reading.
    public func send(events: [nkl_event], to c: Connection) {
        guard connections.contains(c), !c.closing else { return }
        var rest = events[...]
        while !rest.isEmpty {
            let chunk = rest.prefix(Int(NKL_MAX_EVENTS))
            rest = rest.dropFirst(chunk.count)
            var payload = Data()
            var count = UInt32(chunk.count)
            payload.append(Data(bytes: &count, count: 4))
            for var e in chunk { payload.append(Data(bytes: &e, count: MemoryLayout<nkl_event>.size)) }
            c.backlog.append(Self.message(NKL_MSG_EVENTS, payload: payload))
        }
        flush(c)
    }

    private func flush(_ c: Connection) {
        guard !c.closing else { return }
        while !c.backlog.isEmpty {
            let n = c.backlog.withUnsafeBytes { Darwin.send(c.control, $0.baseAddress, $0.count, 0) }
            if n > 0 { c.backlog.removeFirst(n); continue }
            if n < 0 && (errno == EAGAIN || errno == EINTR) { break }
            dropLater(c, reason: "write failed"); return
        }
        if c.backlog.count > Self.maxBacklog { dropLater(c, reason: "stopped reading"); return }
        if c.backlog.isEmpty { c.writeSource?.cancel(); c.writeSource = nil }
        else if c.writeSource == nil {
            let s = DispatchSource.makeWriteSource(fileDescriptor: c.control, queue: .main)
            s.setEventHandler { [weak self, weak c] in MainActor.assumeIsolated { if let c { self?.flush(c) } } }
            c.writeSource = s
            s.resume()
        }
    }

    // MARK: Helpers

    nonisolated static func message<T>(_ type: nkl_message_type, _ value: T) -> Data {
        var v = value
        return message(type, payload: Data(bytes: &v, count: MemoryLayout<T>.size))
    }
    nonisolated static func message(_ type: nkl_message_type, payload: Data) -> Data {
        var h = nkl_header()
        h.magic = NKL_MAGIC
        h.major = UInt16(NKL_VERSION_MAJOR); h.minor = UInt16(NKL_VERSION_MINOR)
        h.type = UInt16(type.rawValue)
        h.length = UInt32(payload.count)
        var d = Data(bytes: &h, count: MemoryLayout<nkl_header>.size)
        d.append(payload)
        return d
    }
    /// A structure from `data` at `offset`; a shorter payload leaves the remaining fields zero.
    nonisolated static func read<T>(_ data: Data, at offset: Int, length: Int? = nil) -> T {
        let size = MemoryLayout<T>.size
        let available = min(length ?? size, size, max(0, data.count - offset))
        let p = UnsafeMutableRawPointer.allocate(byteCount: size, alignment: MemoryLayout<T>.alignment)
        defer { p.deallocate() }
        p.initializeMemory(as: UInt8.self, repeating: 0, count: size)
        data.withUnsafeBytes { src in
            if available > 0 { p.copyMemory(from: src.baseAddress! + offset, byteCount: available) }
        }
        return p.load(as: T.self)
    }
    public nonisolated static func string<T>(_ tuple: inout T) -> String {
        withUnsafeBytes(of: &tuple) { raw in
            let bytes = raw.prefix { $0 != 0 }
            return String(decoding: bytes, as: UTF8.self)
        }
    }
    public nonisolated static func write<T>(_ s: String, into tuple: inout T) {
        withUnsafeMutableBytes(of: &tuple) { raw in
            raw.initializeMemory(as: UInt8.self, repeating: 0)
            var bytes = Array(s.utf8.prefix(raw.count - 1))
            // Don't cut a character in half.
            while !bytes.isEmpty, String(bytes: bytes, encoding: .utf8) == nil { bytes.removeLast() }
            raw.copyBytes(from: bytes)
        }
    }
    /// Whether something accepts connections on the socket at `path`.
    nonisolated static func answers(_ path: String) -> Bool {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        guard fd >= 0 else { return false }
        defer { close(fd) }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(path.utf8)
        guard bytes.count < MemoryLayout.size(ofValue: addr.sun_path) else { return false }
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: bytes + [0]) }
        return withUnsafePointer(to: &addr) {
            $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) }
        } == 0
    }
    /// Cancels the sources, then closes the descriptors once all their cancel handlers have run (on the main queue).
    nonisolated static func cancel(_ sources: [DispatchSourceProtocol], closing fds: [Int32]) {
        guard !sources.isEmpty else { fds.forEach { close($0) }; return }
        final class Remaining: @unchecked Sendable { var n: Int; init(_ n: Int) { self.n = n } }
        let remaining = Remaining(sources.count)
        for s in sources {
            s.setCancelHandler {
                remaining.n -= 1
                if remaining.n == 0 { fds.forEach { close($0) } }
            }
            s.cancel()
        }
    }
    nonisolated static func nonBlocking(_ fd: Int32) { _ = fcntl(fd, F_SETFL, fcntl(fd, F_GETFL) | O_NONBLOCK) }
    nonisolated static func peerPID(_ fd: Int32) -> pid_t {
        var pid: pid_t = 0
        var len = socklen_t(MemoryLayout<pid_t>.size)
        return getsockopt(fd, SOL_LOCAL, LOCAL_PEERPID, &pid, &len) == 0 ? pid : -1
    }
    nonisolated static func sendWithDescriptor(_ fd: Int32, _ data: Data, descriptor: Int32) -> Bool {
        var data = data
        let space = MemoryLayout<cmsghdr>.size + MemoryLayout<Int32>.size + 8
        var control = [UInt8](repeating: 0, count: space)
        return data.withUnsafeMutableBytes { bytes -> Bool in
            var io = iovec(iov_base: bytes.baseAddress, iov_len: bytes.count)
            return control.withUnsafeMutableBytes { ctl -> Bool in
                var m = msghdr()
                m.msg_iov = withUnsafeMutablePointer(to: &io) { $0 }
                m.msg_iovlen = 1
                m.msg_control = ctl.baseAddress
                let cmsgLen = MemoryLayout<cmsghdr>.size + MemoryLayout<Int32>.size
                m.msg_controllen = socklen_t((cmsgLen + 3) & ~3)
                let h = ctl.baseAddress!.assumingMemoryBound(to: cmsghdr.self)
                h.pointee.cmsg_len = socklen_t(cmsgLen)
                h.pointee.cmsg_level = SOL_SOCKET
                h.pointee.cmsg_type = SCM_RIGHTS
                (ctl.baseAddress! + MemoryLayout<cmsghdr>.size).storeBytes(of: descriptor, as: Int32.self)
                return sendmsg(fd, &m, 0) == bytes.count
            }
        }
    }
    /// Who signed the process: shown in Settings › Addons, and the key a future Allow list uses (never the name
    /// a connector reports, which any process could copy).
    /// Read through the peer's audit token, not its process ID, which another process could reuse.
    nonisolated static func signer(socket fd: Int32) -> String {
        var token = audit_token_t()
        var size = socklen_t(MemoryLayout<audit_token_t>.size)
        guard getsockopt(fd, SOL_LOCAL, LOCAL_PEERTOKEN, &token, &size) == 0 else { return "unknown" }
        var code: SecCode?
        let attrs = [kSecGuestAttributeAudit: withUnsafeBytes(of: &token) { Data($0) }] as CFDictionary
        guard SecCodeCopyGuestWithAttributes(nil, attrs, [], &code) == errSecSuccess, let code else { return "unknown" }
        var staticCode: SecStaticCode?
        guard SecCodeCopyStaticCode(code, [], &staticCode) == errSecSuccess, let staticCode else { return "unknown" }
        var info: CFDictionary?
        guard SecCodeCopySigningInformation(staticCode, SecCSFlags(rawValue: kSecCSSigningInformation), &info) == errSecSuccess,
              let dict = info as? [String: Any] else { return "unknown" }
        let identifier = dict[kSecCodeInfoIdentifier as String] as? String
        if let team = dict[kSecCodeInfoTeamIdentifier as String] as? String { return "\(team) \(identifier ?? "?")" }
        if let identifier { return "\(identifier) (ad-hoc)" }
        return "unsigned"
    }
}

/// `NKL_SOCKET_NAME` is a C string macro, which Swift doesn't import.
public let NKL_SOCKET_NAME_STRING = "link-1.sock"
