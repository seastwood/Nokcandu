import XCTest
import Darwin
@testable import NokcanduCore
import NokcanduLink

/// The link protocol end to end: the C client connectors copy (nokcandu_link_client.c) against the app's server.
@MainActor final class LinkProtocolTests: XCTestCase {
    /// What the client saw, collected by its C callbacks.
    final class Seen {
        var sessions: [Int32] = []
        var welcome: nkl_welcome?
        var pads: [nkl_pad] = []
        var devices: [nkl_devices] = []
        var profiles: [nkl_profile] = []
        var events: [nkl_event] = []
        var refused: [UInt32] = []
    }

    private var folder: String!
    private var server: LinkServer!
    private var seen: Seen!
    private var client: OpaquePointer?

    override func setUp() async throws {
        // Unix socket paths are short (104 bytes): a folder in /tmp, not the test's temporary directory.
        folder = "/tmp/nkl-test-\(getpid())-\(UInt32.random(in: 0...UInt32.max))"
        mkdir(folder, 0o700)
        let path = folder + "/" + NKL_SOCKET_NAME_STRING
        setenv("NOKCANDU_LINK_SOCKET", path, 1)
        server = LinkServer(path: path)
        XCTAssertTrue(server.start())
        seen = Seen()
    }

    override func tearDown() async throws {
        if let client { nkl_client_destroy(client) }
        client = nil
        server.stop()
        unsetenv("NOKCANDU_LINK_SOCKET")
        try? FileManager.default.removeItem(atPath: folder)
    }

    private func makeClient(roles: UInt32) {
        var hello = nkl_hello()
        hello.roles = roles
        LinkServer.write("Test connector", into: &hello.name)
        LinkServer.write("1.2.3", into: &hello.version)
        LinkServer.write("Tests", into: &hello.host)
        var cb = nkl_callbacks()
        cb.ctx = Unmanaged.passUnretained(seen).toOpaque()
        cb.session = { ctx, connected, w in
            let s = Unmanaged<Seen>.fromOpaque(ctx!).takeUnretainedValue()
            s.sessions.append(connected); if let w { s.welcome = w.pointee }
        }
        cb.pad = { ctx, p in Unmanaged<Seen>.fromOpaque(ctx!).takeUnretainedValue().pads.append(p!.pointee) }
        cb.devices = { ctx, d in Unmanaged<Seen>.fromOpaque(ctx!).takeUnretainedValue().devices.append(d!.pointee) }
        cb.profile = { ctx, p in Unmanaged<Seen>.fromOpaque(ctx!).takeUnretainedValue().profiles.append(p!.pointee) }
        cb.event = { ctx, e in Unmanaged<Seen>.fromOpaque(ctx!).takeUnretainedValue().events.append(e!.pointee) }
        cb.refused = { ctx, r in Unmanaged<Seen>.fromOpaque(ctx!).takeUnretainedValue().refused.append(r!.pointee.reason) }
        client = nkl_client_create(&hello, cb)
    }

    private var clock: UInt64 = 10_000
    /// Polls the client and runs the main queue (the server's sockets) until `done` or a second has passed.
    private func pump(until done: () -> Bool) {
        let end = Date().addingTimeInterval(1)
        while !done() && Date() < end {
            clock += 5
            if let client { nkl_client_poll(client, clock) }
            RunLoop.main.run(until: Date().addingTimeInterval(0.005))
        }
    }

    private func connect(roles: UInt32 = NKL_ROLE_OUTPUT_PADS.rawValue | NKL_ROLE_FEEDBACK.rawValue) -> LinkServer.Connection? {
        makeClient(roles: roles)
        pump { seen.sessions == [1] && !server.connections.isEmpty }
        return server.connections.first
    }

    func testLayoutsMatchTheHeader() {
        XCTAssertEqual(MemoryLayout<nkl_header>.size, 16)
        XCTAssertEqual(MemoryLayout<nkl_hello>.size, 88)
        XCTAssertEqual(MemoryLayout<nkl_devices>.size, 968)
        XCTAssertEqual(MemoryLayout<nkl_pad>.size, 112)
        XCTAssertEqual(MemoryLayout<nkl_event>.size, 12)
        XCTAssertEqual(MemoryLayout<nkl_feedback>.size, 272)
        XCTAssertLessThanOrEqual(16 + MemoryLayout<nkl_devices>.size, Int(NKL_MAX_MESSAGE))
        XCTAssertLessThanOrEqual(16 + 4 + Int(NKL_MAX_EVENTS) * 12, Int(NKL_MAX_MESSAGE))
    }

    func testHandshakeHandsOverAStateSocketAndIdentifiesThePeer() throws {
        let c = try XCTUnwrap(connect())
        XCTAssertEqual(c.name, "Test connector")
        XCTAssertEqual(c.version, "1.2.3")
        XCTAssertEqual(c.host, "Tests")
        XCTAssertEqual(c.pid, getpid(), "the peer is read from the socket, not from the hello")
        XCTAssertTrue(c.has(NKL_ROLE_OUTPUT_PADS.rawValue))
        XCTAssertFalse(c.has(NKL_ROLE_OUTPUT_KEYS.rawValue))
        XCTAssertEqual(seen.welcome?.major, UInt16(NKL_VERSION_MAJOR))
        XCTAssertEqual(seen.welcome?.slots, UInt32(NKL_MAX_SLOTS))
        XCTAssertEqual(nkl_client_connected(client), 1)
    }

    func testStateTravelsAndFeedbackComesBack() throws {
        let c = try XCTUnwrap(connect())
        var pad = nkl_pad()
        pad.slot = 2
        pad.buttons = NKL_BUTTON_A.rawValue | NKL_BUTTON_UP.rawValue
        LinkPads.apply(engineAxis: 1, value: 32767, to: &pad)   // stick down in SDL's terms
        server.send(pad: pad, to: c)
        var devices = nkl_devices()
        devices.count = 1
        devices.devices.0.slot = 2
        devices.devices.0.family = UInt8(NKL_FAMILY_PLAYSTATION.rawValue)
        LinkServer.write("DualSense", into: &devices.devices.0.name)
        server.send(devices: devices, to: c)
        pump { !seen.pads.isEmpty && !seen.devices.isEmpty }
        XCTAssertEqual(seen.pads.first?.slot, 2)
        XCTAssertEqual(seen.pads.first?.buttons, NKL_BUTTON_A.rawValue | NKL_BUTTON_UP.rawValue)
        XCTAssertEqual(seen.pads.first?.ly, -32767, "y is up on the link")
        XCTAssertEqual(seen.pads.first?.sequence, 1)
        var name = seen.devices.first!.devices.0.name
        XCTAssertEqual(LinkServer.string(&name), "DualSense")

        var got: [nkl_feedback] = []
        server.feedback = { _, f in got.append(f) }
        var f = nkl_feedback()
        f.slot = 2
        f.kind = UInt16(NKL_FEEDBACK_RUMBLE.rawValue)
        f.low = 1000; f.high = 60000; f.duration_ms = 100
        XCTAssertEqual(nkl_client_feedback(client, &f), 0)
        pump { !got.isEmpty }
        XCTAssertEqual(got.first?.slot, 2)
        XCTAssertEqual(got.first?.high, 60000)
    }

    func testFeedbackIsIgnoredWithoutTheFeedbackRole() throws {
        _ = try XCTUnwrap(connect(roles: NKL_ROLE_OUTPUT_PADS.rawValue))
        var got = 0
        server.feedback = { _, _ in got += 1 }
        var f = nkl_feedback()
        f.kind = UInt16(NKL_FEEDBACK_RUMBLE.rawValue)
        nkl_client_feedback(client, &f)
        pump { false }
        XCTAssertEqual(got, 0)
    }

    func testEventsArriveInOrderAcrossSeveralMessages() throws {
        let c = try XCTUnwrap(connect(roles: NKL_ROLE_OUTPUT_KEYS.rawValue))
        let events: [nkl_event] = (0..<150).map { i in
            nkl_event(kind: UInt16(NKL_EVENT_KEY.rawValue), code: UInt16(i % 128), x: Int32(i % 2), y: 0)
        }
        server.send(events: events, to: c)
        pump { seen.events.count == 150 }
        XCTAssertEqual(seen.events.map(\.code), events.map(\.code))
        XCTAssertEqual(seen.events.map(\.x), events.map(\.x))
    }

    func testRolesChangeOnTheOpenSession() throws {
        let c = try XCTUnwrap(connect(roles: NKL_ROLE_OUTPUT_PADS.rawValue))
        var changes = 0
        server.changed = { changes += 1 }
        nkl_client_set_roles(client, NKL_ROLE_OUTPUT_PADS.rawValue | NKL_ROLE_OUTPUT_KEYS.rawValue)
        pump { c.has(NKL_ROLE_OUTPUT_KEYS.rawValue) }
        XCTAssertTrue(c.has(NKL_ROLE_OUTPUT_KEYS.rawValue))
        XCTAssertEqual(changes, 1)
    }

    func testAnInputOnlyConnectorIsRefused() {
        makeClient(roles: NKL_ROLE_INPUT_PADS.rawValue)
        pump { !seen.refused.isEmpty }
        XCTAssertEqual(seen.refused, [NKL_REFUSED_BLOCKED.rawValue])
        XCTAssertTrue(server.connections.isEmpty)
        XCTAssertEqual(nkl_client_connected(client), 0)
    }

    func testAPeerTheServerDoesNotAllowNeverGetsASession() {
        server.allowPeer = { _, _ in false }
        makeClient(roles: NKL_ROLE_OUTPUT_PADS.rawValue)
        pump { false }
        XCTAssertTrue(server.connections.isEmpty)
        XCTAssertTrue(seen.sessions.isEmpty)
    }

    func testClosingTheClientEndsTheSessionOnTheServer() throws {
        _ = try XCTUnwrap(connect())
        nkl_client_destroy(client); client = nil
        pump { server.connections.isEmpty }
        XCTAssertTrue(server.connections.isEmpty)
    }

    func testTheClientReconnectsAfterTheServerRestarts() throws {
        _ = try XCTUnwrap(connect())
        server.stop()
        pump { seen.sessions == [1, 0] }
        XCTAssertEqual(seen.sessions, [1, 0])
        XCTAssertTrue(server.start())
        clock += 2000   // past the retry interval
        pump { seen.sessions == [1, 0, 1] }
        XCTAssertEqual(seen.sessions, [1, 0, 1])
    }

    func testAMalformedHelloIsRefusedAndClosed() throws {
        let fd = socket(AF_UNIX, SOCK_STREAM, 0)
        defer { close(fd) }
        var addr = sockaddr_un()
        addr.sun_family = sa_family_t(AF_UNIX)
        let bytes = Array(server.path.utf8)
        withUnsafeMutableBytes(of: &addr.sun_path) { $0.copyBytes(from: bytes + [0]) }
        let r = withUnsafePointer(to: &addr) { $0.withMemoryRebound(to: sockaddr.self, capacity: 1) { Darwin.connect(fd, $0, socklen_t(MemoryLayout<sockaddr_un>.size)) } }
        XCTAssertEqual(r, 0)
        let junk = [UInt8](repeating: 0x41, count: 32)
        XCTAssertEqual(Darwin.send(fd, junk, junk.count, 0), 32)
        var buf = [UInt8](repeating: 0, count: 256)
        var total = 0
        let end = Date().addingTimeInterval(1)
        while Date() < end {
            RunLoop.main.run(until: Date().addingTimeInterval(0.01))
            var t = timeval(tv_sec: 0, tv_usec: 1000)
            setsockopt(fd, SOL_SOCKET, SO_RCVTIMEO, &t, socklen_t(MemoryLayout<timeval>.size))
            let n = recv(fd, &buf[total], buf.count - total, 0)
            if n == 0 { break }
            if n > 0 { total += n }
        }
        XCTAssertGreaterThanOrEqual(total, 16 + MemoryLayout<nkl_refused>.size)
        let h: nkl_header = LinkServer.read(Data(buf), at: 0)
        XCTAssertEqual(h.type, UInt16(NKL_MSG_REFUSED.rawValue))
        XCTAssertTrue(server.connections.isEmpty)
    }

    func testPadConversions() {
        XCTAssertEqual(LinkPads.button(sdl: 0), NKL_BUTTON_A.rawValue)
        XCTAssertEqual(LinkPads.button(sdl: 5), NKL_BUTTON_GUIDE.rawValue)
        XCTAssertEqual(LinkPads.button(sdl: 20), NKL_BUTTON_TOUCHPAD.rawValue)
        XCTAssertEqual(LinkPads.button(sdl: 21), 0)
        var p = nkl_pad()
        LinkPads.apply(engineAxis: 4, value: 32767, to: &p)
        XCTAssertEqual(p.lt, 255)
        LinkPads.apply(axis: 0, fraction: 0.03, to: &p)
        XCTAssertEqual(p.lx, 0, "resting noise is cut")
        LinkPads.apply(axis: 3, fraction: -1, to: &p)
        XCTAssertEqual(p.ry, 32767)
        XCTAssertEqual(LinkPads.mouseButton(engine: 1), 3)
        XCTAssertEqual(LinkPads.mouseButton(engine: 2), 2)
        var q = p
        q.sequence = 9
        XCTAssertTrue(LinkPads.same(p, q))
        q.buttons = 1
        XCTAssertFalse(LinkPads.same(p, q))
    }
}
