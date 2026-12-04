// SPDX-License-Identifier: GPL-3.0-only
// A stream from a PlayStation (Remote Play): chiaki-ng's session feeding the same video decoder, sound player,
// controller hub and window as a Sunshine stream. Nothing here waits: each frame goes to the decoder as it
// arrives, and controller changes go to the console the moment they happen.
import AppKit
import AVFoundation
import CoreAudio
import NokcanduCore
import NokcanduRemotePlay
import NokcanduStreamCore
import os

/// What the stream window hears from a PlayStation besides what every stream has.
@MainActor protocol PlayStationStreamDelegate: AnyObject {
    /// The console asks for the user's login passcode (`wrong`: the last one wasn't right).
    func playStationNeedsPasscode(wrong: Bool)
    /// The console's on-screen keyboard opened (with its text), changed, or closed (nil).
    func playStationKeyboard(_ text: String?)
    /// Something on screen can't be shown over Remote Play (the console blanks it), or can again.
    func playStationCantDisplay(_ cant: Bool)
}

final class PlayStationSession: @unchecked Sendable {
    private weak var connection: StreamConnection?
    private var session: OpaquePointer?
    private var retained: Unmanaged<PlayStationSession>?
    private let lock = NSLock()
    private var frameNumber: Int32 = 0
    private var videoReady = false
    private let format: Int32
    let ps5: Bool
    private(set) var ended = false
    private var audioReady = false
    private let haptics = PlayStationHaptics()
    private let microphone = PlayStationMicrophone()
    /// Haptics turned into rumble for a controller that can't play them (anything but a USB DualSense).
    private var hapticRumbleUntil: CFTimeInterval = 0
    private var lastHapticRumble: CFTimeInterval = 0
    /// The console's player index for the controller (1…4), from its lights event.
    private(set) var playerIndex: Int?

    init(connection: StreamConnection, ps5: Bool, codec: Int32) {
        self.connection = connection
        self.ps5 = ps5
        format = codec == 0 ? Int32(VIDEO_FORMAT_H264) : codec == 2 ? Int32(VIDEO_FORMAT_H265_MAIN10) : Int32(VIDEO_FORMAT_H265)
    }

    /// Starts the stream; throws with the reason if the session couldn't begin. The rest is reported through the
    /// connection (connected, ended) as for any stream. On this network: the console's address and the keys from
    /// registering. Over the internet: `internet`'s PSN connection (the session takes it) and the account's ID; the
    /// console registers this Mac afresh through PSN each time, so no keys are needed.
    func start(address: String, keys: PlayStationKeys?, internet: PlayStationPSNLink? = nil, accountID: Data? = nil,
               width: Int, height: Int, fps: Int, bitrate: Int, codec: Int32, dualSenseFeatures: Bool) throws {
        var c = nk_ps_connect()
        if let internet {
            guard let account = accountID ?? keys?.accountIDBytes, account.count == 8 else {
                internet.close()
                throw StreamError.host("Sign in to PlayStation Network again on the console's page (the account's ID is missing).")
            }
            withUnsafeMutableBytes(of: &c.account_id) { $0.copyBytes(from: account) }
        } else {
            guard let keys, let regist = keys.registKeyBytes, let rp = keys.rpKeyBytes, let account = keys.accountIDBytes else {
                throw StreamError.host("This console's Remote Play keys are missing. Register this Mac with it again.")
            }
            withUnsafeMutableBytes(of: &c.regist_key) { $0.copyBytes(from: regist) }
            withUnsafeMutableBytes(of: &c.rp_key) { $0.copyBytes(from: rp) }
            withUnsafeMutableBytes(of: &c.account_id) { $0.copyBytes(from: account) }
        }
        c.ps5 = ps5
        c.width = UInt32(width); c.height = UInt32(height); c.fps = UInt32(fps); c.bitrate = UInt32(bitrate)
        c.codec = codec
        c.auto_downgrade = true
        c.idr_on_fec_failure = true
        c.packet_loss_max = 0.05
        c.dualsense = dualSenseFeatures
        c.keyboard = true

        var cb = nk_ps_callbacks()
        let me = Unmanaged.passRetained(self)
        retained = me
        cb.ctx = me.toOpaque()
        cb.log = { _, _, line in if let line { StreamLog.shared.add("Remote Play: " + PlayStationLogPrivacy.redact(String(cString: line))) } }
        cb.event = { ctx, e in
            guard let ctx, let e else { return }
            Unmanaged<PlayStationSession>.fromOpaque(ctx).takeUnretainedValue().event(e.pointee)
        }
        cb.video = { ctx, frame, length, lost, recovered in
            guard let ctx, let frame else { return true }
            return Unmanaged<PlayStationSession>.fromOpaque(ctx).takeUnretainedValue().video(frame, length, lost: lost, recovered: recovered)
        }
        cb.audio_format = { ctx, channels, rate, frameSize in
            guard let ctx else { return }
            Unmanaged<PlayStationSession>.fromOpaque(ctx).takeUnretainedValue().audioFormat(channels: channels, rate: rate, frameSize: frameSize)
        }
        cb.audio = { ctx, data, length in
            guard let ctx, let data else { return }
            Unmanaged<PlayStationSession>.fromOpaque(ctx).takeUnretainedValue().audio(data, length)
        }
        cb.haptics = { ctx, pcm, frames in
            guard let ctx, let pcm else { return }
            Unmanaged<PlayStationSession>.fromOpaque(ctx).takeUnretainedValue().haptic(pcm, frames)
        }

        // The decoder knows the format before the first frame, and asks this session for key frames.
        connection?.video.requestKeyFrame = { [weak self] in self?.requestKeyFrame() }
        _ = connection?.video.setup(videoFormat: format, width: Int32(width), height: Int32(height), fps: Int32(fps))
        videoReady = true
        if dualSenseFeatures { haptics.start() }

        var error = [CChar](repeating: 0, count: 512)
        // The session takes the PSN connection whether or not it starts.
        c.psn = internet?.handOver()
        let made = address.withCString { a -> OpaquePointer? in
            c.address = a
            return nk_ps_session_start(&c, &cb, &error, error.count)
        }
        guard let made else {
            me.release(); retained = nil
            haptics.stop()
            let why = String(cString: error)
            throw StreamError.host("Couldn't start Remote Play with the console\(why.isEmpty ? "." : ": \(why)")")
        }
        lock.lock(); session = made; lock.unlock()
    }

    private func withSession(_ body: (OpaquePointer) -> Void) {
        lock.lock(); defer { lock.unlock() }
        if let s = session, !ended { body(s) }
    }

    // MARK: To the console

    func setController(_ state: nk_ps_controller) {
        var s = state
        withSession { nk_ps_set_controller($0, &s) }
    }
    func requestKeyFrame() { withSession { nk_ps_request_key_frame($0) } }
    func enterPasscode(_ pin: String) { withSession { s in pin.withCString { nk_ps_set_login_pin(s, $0) } } }
    func goHome() { withSession { nk_ps_go_home($0) } }
    func putToRest() { withSession { nk_ps_sleep($0) } }
    func keyboardText(_ text: String) { withSession { s in text.withCString { nk_ps_keyboard_text(s, $0) } } }
    func keyboardDone(accept: Bool) { withSession { accept ? nk_ps_keyboard_accept($0) : nk_ps_keyboard_reject($0) } }
    var roundTripMs: Double? {
        lock.lock(); defer { lock.unlock() }
        guard let s = session else { return nil }
        let us = nk_ps_rtt_us(s)
        return us > 0 ? Double(us) / 1000 : nil
    }

    // MARK: Microphone

    var microphoneOn: Bool { microphone.running && !microphone.muted }
    /// Turns the Mac's microphone (or the chosen input) on for the console, or mutes it.
    func setMicrophone(on: Bool, device: String?) {
        if on {
            withSession { nk_ps_mic_connect($0) }
            if !microphone.running {
                microphone.start(deviceUID: device) { [weak self] chunk in
                    self?.withSession { s in chunk.withUnsafeBufferPointer { nk_ps_mic_pcm(s, $0.baseAddress) } }
                }
            }
        }
        microphone.muted = !on
        withSession { nk_ps_mic_mute($0, !on) }
    }

    // MARK: From the console

    private func event(_ e: nk_ps_event) {
        let text = withUnsafeBytes(of: e.text) { raw in String(cString: raw.bindMemory(to: CChar.self).baseAddress!) }
        switch Int(e.type) {
        case Int(NK_PS_EVENT_CONNECTED):
            StreamLog.shared.add("Remote Play: connected")
            connection?.playStationConnected()
        case Int(NK_PS_EVENT_LOGIN_PIN_REQUEST):
            let wrong = e.pin_incorrect
            DispatchQueue.main.async { [weak self] in (self?.connection?.delegate as? PlayStationStreamDelegate)?.playStationNeedsPasscode(wrong: wrong) }
        case Int(NK_PS_EVENT_NICKNAME):
            StreamLog.shared.add("Remote Play: console \(text)")
        case Int(NK_PS_EVENT_KEYBOARD_OPEN), Int(NK_PS_EVENT_KEYBOARD_TEXT):
            DispatchQueue.main.async { [weak self] in (self?.connection?.delegate as? PlayStationStreamDelegate)?.playStationKeyboard(text) }
        case Int(NK_PS_EVENT_KEYBOARD_CLOSE):
            DispatchQueue.main.async { [weak self] in (self?.connection?.delegate as? PlayStationStreamDelegate)?.playStationKeyboard(nil) }
        case Int(NK_PS_EVENT_RUMBLE):
            let low = UInt16(e.left) * 257, high = UInt16(e.right) * 257
            DispatchQueue.main.async { [weak self] in self?.connection?.delegate?.streamRumble(controller: 0, low: low, high: high) }
        case Int(NK_PS_EVENT_TRIGGER_EFFECTS):
            let l = withUnsafeBytes(of: e.trigger_left) { Array($0) }, r = withUnsafeBytes(of: e.trigger_right) { Array($0) }
            let tl = e.trigger_type_left, tr = e.trigger_type_right
            let flags = UInt8(DS_EFFECT_LEFT_TRIGGER) | UInt8(DS_EFFECT_RIGHT_TRIGGER)
            DispatchQueue.main.async { [weak self] in
                self?.connection?.delegate?.streamAdaptiveTriggers(controller: 0, flags: flags, typeLeft: tl, typeRight: tr, left: l, right: r)
            }
        case Int(NK_PS_EVENT_LIGHT):
            let (r, g, b) = (e.r, e.g, e.b)
            DispatchQueue.main.async { [weak self] in self?.connection?.delegate?.streamLight(controller: 0, r: r, g: g, b: b) }
        case Int(NK_PS_EVENT_PLAYER_INDEX):
            playerIndex = Int(e.player_index)
        case Int(NK_PS_EVENT_FEC_FAILURE):
            connection?.video.stats.dropped()
        case Int(NK_PS_EVENT_CANT_DISPLAY):
            let cant = e.cant_display
            DispatchQueue.main.async { [weak self] in (self?.connection?.delegate as? PlayStationStreamDelegate)?.playStationCantDisplay(cant) }
        case Int(NK_PS_EVENT_HOLEPUNCH):
            connection?.playStationStage(e.finished ? "Connected through PSN. Starting the stream…" : "Opening the stream's path through the routers…")
        case Int(NK_PS_EVENT_QUIT):
            let message: String? = e.quit_error ? Self.explain(text, internet: connection?.playStationOverInternet == true) : nil
            StreamLog.shared.add("Remote Play: ended (\(text))")
            connection?.playStationEnded(error: message)
        default: break
        }
    }

    /// The library's reasons in words a player can act on.
    static func explain(_ reason: String, internet: Bool = false) -> String {
        let r = reason.lowercased()
        if internet {
            if r.contains("in use") { return "Remote Play is already in use on the console (another device is connected). End it there, then try again." }
            if r.contains("version") { return "The console's Remote Play version isn't supported by this version of Nokcandu. Check for a Nokcandu update." }
            if r.contains("regist") || r.contains("psn") { return "The console didn't accept this Mac through PlayStation Network. Check that the console is signed in to the same PSN account and has Remote Play enabled, then sign in to PSN again on its page." }
            if r.contains("disconnected") || r.contains("remote") || r.contains("timeout") { return "The connection to the console over the internet was lost. A wired connection or a stronger signal at either end helps; the console lowers the picture itself when it can." }
            return "The stream over the internet ended: \(reason)."
        }
        if r.contains("in use") { return "Remote Play is already in use on the console (another device is connected). End it there, then try again." }
        if r.contains("crash") { return "Remote Play stopped on the console. Restart Remote Play there (or the console), then try again." }
        if r.contains("version") { return "The console's Remote Play version isn't supported by this version of Nokcandu. Check for a Nokcandu update." }
        if r.contains("refused") || r.contains("connect failed") || r.contains("unknown") && r.contains("session request") {
            return "The console didn't answer. Make sure it's on (or in rest mode with Remote Play allowed), on this network, and that Remote Play is turned on in its settings."
        }
        if r.contains("regist") { return "The console no longer accepts this Mac. Register again (Remote Play › Link Device on the console)." }
        if r.contains("disconnected") || r.contains("remote") { return "The connection to the console was lost." }
        return "The stream ended: \(reason)."
    }

    private func video(_ frame: UnsafePointer<UInt8>, _ length: Int, lost: Int32, recovered: Bool) -> Bool {
        guard videoReady, let connection, length > 4 else { return true }
        let receivedUs = LiGetMicroseconds()
        // NAL units: parameter sets in entries of their own (the decoder makes its format from them), the rest
        // as picture data. Entries point into the console's buffer, which is valid until this returns.
        var starts: [(Int, Int)] = []          // (offset of the start code, its length)
        var i = 0
        while i + 3 <= length {
            if frame[i] == 0, frame[i + 1] == 0 {
                if frame[i + 2] == 1 { starts.append((i, 3)); i += 3; continue }
                if i + 4 <= length, frame[i + 2] == 0, frame[i + 3] == 1 { starts.append((i, 4)); i += 4; continue }
            }
            i += 1
        }
        guard !starts.isEmpty else { return true }
        let hevc = format != Int32(VIDEO_FORMAT_H264)
        var entries = [LENTRY](repeating: LENTRY(), count: starts.count)
        var idr = false
        for (k, (at, sc)) in starts.enumerated() {
            let end = k + 1 < starts.count ? starts[k + 1].0 : length
            let header = at + sc < length ? frame[at + sc] : 0
            var type = Int32(BUFFER_TYPE_PICDATA)
            if hevc {
                switch (header >> 1) & 0x3f {
                case 32: type = Int32(BUFFER_TYPE_VPS); idr = true
                case 33: type = Int32(BUFFER_TYPE_SPS); idr = true
                case 34: type = Int32(BUFFER_TYPE_PPS); idr = true
                case 16...21: idr = true
                default: break
                }
            } else {
                switch header & 0x1f {
                case 7: type = Int32(BUFFER_TYPE_SPS); idr = true
                case 8: type = Int32(BUFFER_TYPE_PPS); idr = true
                case 5: idr = true
                default: break
                }
            }
            entries[k].data = UnsafeMutablePointer(mutating: UnsafeRawPointer(frame + at).assumingMemoryBound(to: CChar.self))
            entries[k].length = Int32(end - at)
            entries[k].bufferType = type
        }
        frameNumber &+= 1
        let result: Int32 = entries.withUnsafeMutableBufferPointer { list in
            for k in 0..<(list.count - 1) { list[k].next = list.baseAddress! + k + 1 }
            list[list.count - 1].next = nil
            var du = DECODE_UNIT()
            du.frameNumber = frameNumber
            du.frameType = idr ? Int32(FRAME_TYPE_IDR) : Int32(FRAME_TYPE_PFRAME)
            du.receiveTimeUs = receivedUs
            du.enqueueTimeUs = receivedUs
            du.fullLength = Int32(length)
            du.bufferList = list.baseAddress
            du.hdrActive = format == Int32(VIDEO_FORMAT_H265_MAIN10)
            return withUnsafeMutablePointer(to: &du) { connection.video.submit($0) }
        }
        // A frame the decoder can't use: say so, and the library asks the console for a key frame.
        return result != DR_NEED_IDR
    }

    private func audioFormat(channels: Int32, rate: Int32, frameSize: Int32) {
        guard let connection else { return }
        var opus = OPUS_MULTISTREAM_CONFIGURATION()
        opus.sampleRate = rate > 0 ? rate : 48000
        opus.channelCount = channels == 1 ? 1 : 2
        opus.streams = 1
        opus.coupledStreams = opus.channelCount == 2 ? 1 : 0
        opus.samplesPerFrame = frameSize > 0 ? frameSize : 480
        withUnsafeMutableBytes(of: &opus.mapping) { $0[0] = 0; $0[1] = 1 }
        // Stereo: AUDIO_CONFIGURATION_STEREO, as moonlight-common-c packs it (mask 0x3, 2 channels).
        let stereo = Int32((0x3 << 16) | (2 << 8) | 0xCA)
        lock.lock(); let ready = audioReady; audioReady = true; lock.unlock()
        if ready { connection.audio.cleanup() }
        _ = connection.audio.setup(audioConfiguration: stereo, opus: opus)
    }

    private func audio(_ data: UnsafePointer<UInt8>, _ length: Int) {
        connection?.audio.play(UnsafeMutableRawPointer(mutating: data).assumingMemoryBound(to: CChar.self), length: Int32(length))
    }

    private func haptic(_ pcm: UnsafePointer<Int16>, _ frames: Int) {
        if haptics.play(pcm, frames: frames) { return }
        // No DualSense to play them on: felt as rumble, from how strong each side is (as chiaki-ng does).
        var l = 0.0, r = 0.0
        for k in 0..<frames { l += abs(Double(pcm[2 * k])); r += abs(Double(pcm[2 * k + 1])) }
        l = min(1, 2 * l / Double(max(1, frames)) / 32768); r = min(1, 2 * r / Double(max(1, frames)) / 32768)
        let now = CACurrentMediaTime()
        if l < 0.02, r < 0.02 {
            if hapticRumbleUntil > 0, now > hapticRumbleUntil { hapticRumbleUntil = 0; sendRumble(0, 0) }
            return
        }
        hapticRumbleUntil = now + 0.06
        guard now - lastHapticRumble >= 0.01 else { return }
        lastHapticRumble = now
        sendRumble(UInt16(l * 65535), UInt16(r * 65535))
    }
    private func sendRumble(_ low: UInt16, _ high: UInt16) {
        DispatchQueue.main.async { [weak self] in self?.connection?.delegate?.streamRumble(controller: 0, low: low, high: high) }
    }

    /// Ends the session (blocking until its threads have stopped). Safe to call more than once.
    func stop() {
        lock.lock()
        let s = session
        let wasEnded = ended
        ended = true
        session = nil
        lock.unlock()
        guard !wasEnded else { return }
        microphone.stop()
        if let s { nk_ps_session_free(s) }
        haptics.stop()
        lock.lock(); let ready = audioReady; audioReady = false; lock.unlock()
        if ready { connection?.audio.cleanup() }
        connection?.video.cleanup()
        retained?.release(); retained = nil
    }
}

// MARK: DualSense haptics

/// Plays the console's haptics on a DualSense connected by USB: macOS sees it as a four-channel sound output
/// whose third and fourth channels drive the left and right actuators. 3000 Hz from the console, played at 48 kHz.
final class PlayStationHaptics: @unchecked Sendable {
    private var engine: AVAudioEngine?
    private let ring = StreamAudioRing()
    private var lastL: Float = 0, lastR: Float = 0
    private let lock = NSLock()
    private var active = false
    private var observer: NSObjectProtocol?

    static func dualSenseOutput() -> (id: AudioDeviceID, uid: String, name: String)? {
        StreamAudioPlayer.outputDevices().first { $0.name.localizedCaseInsensitiveContains("DualSense") || $0.name.localizedCaseInsensitiveContains("Wireless Controller") }
    }

    func start() {
        lock.lock(); defer { lock.unlock() }
        guard engine == nil, let dev = Self.dualSenseOutput() else { return }
        let e = AVAudioEngine()
        var id = dev.id
        guard let unit = e.outputNode.audioUnit,
              AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout<AudioDeviceID>.size)) == noErr else { return }
        let hw = e.outputNode.outputFormat(forBus: 0)
        guard hw.channelCount >= 4, let layout = AVAudioChannelLayout(layoutTag: kAudioChannelLayoutTag_DiscreteInOrder | 4) else {
            StreamLog.shared.add("Haptics: the DualSense's sound output has \(hw.channelCount) channels, not 4; haptics play as rumble")
            return
        }
        let format = AVAudioFormat(commonFormat: .pcmFormatFloat32, sampleRate: 48000, interleaved: false, channelLayout: layout)
        ring.reset(capacity: 48000 / 4, channels: 2)
        let ring = self.ring
        let source = AVAudioSourceNode(format: format) { _, _, frames, abl in
            let b = UnsafeMutableAudioBufferListPointer(abl)
            for c in 0..<min(2, b.count) { memset(b[c].mData!, 0, Int(frames) * 4) }
            ring.read(frames: Int(frames), channels: 2) { c, i, v in
                if c + 2 < b.count { b[c + 2].mData!.assumingMemoryBound(to: Float.self)[i] = v }
            }
            return noErr
        }
        e.attach(source)
        e.connect(source, to: e.outputNode, format: format)
        do { try e.start() } catch { StreamLog.shared.add("Haptics: couldn't open the DualSense's sound output (\(error.localizedDescription)); haptics play as rumble"); return }
        engine = e
        active = true
        StreamLog.shared.add("Haptics: playing on \(dev.name)")
    }

    /// Plays a packet; false when there's no DualSense output (the caller turns it into rumble).
    func play(_ pcm: UnsafePointer<Int16>, frames: Int) -> Bool {
        lock.lock(); let on = active; lock.unlock()
        guard on, frames > 0 else { return false }
        // 3 kHz → 48 kHz: 16 output samples a packet sample, straight lines between them.
        var out = [Float](repeating: 0, count: frames * 16 * 2)
        for k in 0..<frames {
            let l = Float(pcm[2 * k]) / 32768, r = Float(pcm[2 * k + 1]) / 32768
            for j in 0..<16 {
                let t = Float(j + 1) / 16
                out[(k * 16 + j) * 2] = lastL + (l - lastL) * t
                out[(k * 16 + j) * 2 + 1] = lastR + (r - lastR) * t
            }
            lastL = l; lastR = r
        }
        // At most 40 ms kept, so haptics stay with the picture.
        out.withUnsafeBufferPointer { ring.write($0.baseAddress!, frames: frames * 16, keepAtMost: 48000 / 25) }
        return true
    }

    func stop() {
        lock.lock(); defer { lock.unlock() }
        active = false
        engine?.stop(); engine = nil
    }
}

// MARK: Microphone

/// The Mac's microphone (or a chosen input, such as a USB DualSense's) as 10 ms chunks of 48 kHz 16-bit stereo,
/// what the console's voice chat takes.
final class PlayStationMicrophone: @unchecked Sendable {
    private var engine: AVAudioEngine?
    private var converter: AVAudioConverter?
    private var pending: [Int16] = []
    private let lock = NSLock()
    var muted = true
    var running: Bool { lock.lock(); defer { lock.unlock() }; return engine != nil }

    func start(deviceUID: String?, send: @escaping ([Int16]) -> Void) {
        AVCaptureDevice.requestAccess(for: .audio) { [weak self] granted in
            guard granted else { StreamLog.shared.add("Microphone: macOS didn't allow Nokcandu to use the microphone (System Settings › Privacy & Security › Microphone)"); return }
            self?.begin(deviceUID: deviceUID, send: send)
        }
    }

    private func begin(deviceUID: String?, send: @escaping ([Int16]) -> Void) {
        lock.lock(); defer { lock.unlock() }
        guard engine == nil else { return }
        let e = AVAudioEngine()
        if let uid = deviceUID, let dev = Self.inputDevice(uid), let unit = e.inputNode.audioUnit {
            var id = dev
            AudioUnitSetProperty(unit, kAudioOutputUnitProperty_CurrentDevice, kAudioUnitScope_Global, 0, &id, UInt32(MemoryLayout<AudioDeviceID>.size))
        }
        let input = e.inputNode.outputFormat(forBus: 0)
        guard input.sampleRate > 0, input.channelCount > 0,
              let target = AVAudioFormat(commonFormat: .pcmFormatInt16, sampleRate: 48000, channels: 2, interleaved: true),
              let conv = AVAudioConverter(from: input, to: target) else {
            StreamLog.shared.add("Microphone: no input to use"); return
        }
        // A mono microphone goes to both sides.
        if input.channelCount == 1 { conv.channelMap = [0, 0] }
        converter = conv
        e.inputNode.installTap(onBus: 0, bufferSize: 480, format: input) { [weak self] buffer, _ in
            guard let self, !self.muted else { return }
            let capacity = AVAudioFrameCount(Double(buffer.frameLength) * 48000 / input.sampleRate) + 32
            guard let out = AVAudioPCMBuffer(pcmFormat: target, frameCapacity: capacity) else { return }
            var given = false
            var err: NSError?
            conv.convert(to: out, error: &err) { _, status in
                if given { status.pointee = .noDataNow; return nil }
                given = true; status.pointee = .haveData; return buffer
            }
            guard err == nil, let p = out.int16ChannelData?[0] else { return }
            self.pending.append(contentsOf: UnsafeBufferPointer(start: p, count: Int(out.frameLength) * 2))
            while self.pending.count >= 960 {
                send(Array(self.pending[0..<960]))
                self.pending.removeFirst(960)
            }
        }
        do { try e.start(); engine = e; StreamLog.shared.add("Microphone: sending to the console from \(Int(input.sampleRate)) Hz, \(input.channelCount) ch") }
        catch { StreamLog.shared.add("Microphone: couldn't start (\(error.localizedDescription))") }
    }

    func stop() {
        lock.lock(); defer { lock.unlock() }
        engine?.inputNode.removeTap(onBus: 0)
        engine?.stop(); engine = nil; converter = nil; pending = []
    }

    static func inputDevice(_ uid: String) -> AudioDeviceID? {
        var addr = AudioObjectPropertyAddress(mSelector: kAudioHardwarePropertyTranslateUIDToDevice, mScope: kAudioObjectPropertyScopeGlobal, mElement: kAudioObjectPropertyElementMain)
        var cf = uid as CFString
        var id = AudioDeviceID(0)
        var size = UInt32(MemoryLayout<AudioDeviceID>.size)
        let ok = withUnsafeMutablePointer(to: &cf) { qp in
            AudioObjectGetPropertyData(AudioObjectID(kAudioObjectSystemObject), &addr, UInt32(MemoryLayout<CFString>.size), qp, &size, &id)
        }
        return ok == noErr && id != 0 ? id : nil
    }
}

/// Remote Play over the internet: the PSN connection to a console, from signing in with a token to the moment a
/// session takes it. `connect` blocks (seconds); `cancel` may come from another thread (the stream window closing).
final class PlayStationPSNLink: @unchecked Sendable {
    private let lock = NSLock()
    private var handle: OpaquePointer?
    private var cancelled = false

    /// Prepares PSN with an access token; throws if it couldn't. `portGuessing`: offer the console many ports (for
    /// routers that change the outside port for each connection).
    init(token: String, portGuessing: Bool = false) throws {
        guard let h = nk_ps_psn_open(token, Self.log, nil) else {
            throw StreamError.host("Couldn't reach PlayStation Network. Check this Mac's internet connection, or sign in to PSN again on the console's page.")
        }
        handle = h
        if portGuessing { nk_ps_psn_set_port_guessing(h, true) }
    }

    /// PSN's log, without this Mac's or the console's public addresses, account details or IDs (Streams.log goes
    /// into bug reports).
    static let log: nk_ps_log_fn = { _, _, line in
        if let line { StreamLog.shared.add("Remote Play (PSN): " + PlayStationLogPrivacy.redact(String(cString: line))) }
    }

    /// Connecting failed after PSN and the console answered: no path through the routers opened.
    struct NoPath: LocalizedError { let errorDescription: String? }

    /// Asks PSN for a session with the console and opens the control path to it. Throws with the reason.
    func connect(deviceID: String?, ps5: Bool) throws {
        lock.lock(); let h = handle; let stop = cancelled; lock.unlock()
        guard let h, !stop else { throw StreamError.cancelled }
        var error = [CChar](repeating: 0, count: 512)
        let rc: Int32
        if let deviceID { rc = deviceID.withCString { nk_ps_psn_connect(h, $0, ps5, &error, error.count) } }
        else { rc = nk_ps_psn_connect(h, nil, ps5, &error, error.count) }
        guard rc == 0 else {
            lock.lock(); let stopped = cancelled; lock.unlock()
            if stopped { throw StreamError.cancelled }
            let why = String(cString: error)
            if rc == -2 { throw NoPath(errorDescription: why) }
            throw StreamError.host(why.isEmpty ? "Couldn't connect to the console over the internet." : why)
        }
    }

    func cancel() {
        lock.lock(); defer { lock.unlock() }
        cancelled = true
        if let h = handle { nk_ps_psn_cancel(h) }
    }

    /// For the session, which owns it from then on.
    fileprivate func handOver() -> OpaquePointer? {
        lock.lock(); defer { lock.unlock() }
        let h = handle
        handle = nil
        return h
    }

    /// Frees it if no session took it.
    func close() {
        lock.lock(); let h = handle; handle = nil; lock.unlock()
        if let h { nk_ps_psn_free(h) }
    }

    deinit { if let h = handle { nk_ps_psn_free(h) } }

    // MARK: The account's consoles

    struct Device: Identifiable, Hashable {
        var id: String { deviceID }
        var name: String
        var ps5: Bool
        var remotePlay: Bool
        var deviceID: String
    }

    /// The PS5s and PS4s on the signed-in account. Blocking (HTTPS to PSN). PSN lists PS4s rarely; a PS4 not listed
    /// can still be added (it's found through PSN by the account alone).
    static func devices(token: String) throws -> [Device] {
        var all: [Device] = []
        var failed = 0
        for ps5 in [true, false] {
            var list = [nk_ps_psn_device](repeating: nk_ps_psn_device(), count: 16)
            let n = Int(nk_ps_psn_devices(token, ps5, &list, Int32(list.count), log, nil))
            if n < 0 { failed += 1; continue }
            for d in list.prefix(n) {
                all.append(Device(name: PlayStationConsoles.cString(d.name), ps5: d.ps5, remotePlay: d.remote_play, deviceID: PlayStationConsoles.cString(d.duid)))
            }
        }
        if failed == 2 { throw StreamError.host("PlayStation Network didn't list your consoles. Sign in again, or try again in a moment.") }
        return all
    }
}
