// SPDX-License-Identifier: GPL-3.0-only
// Frame generation for streams: Apple's low-latency frame interpolation (VideoToolbox, macOS 26) makes a frame
// halfway between each two decoded frames, so the screen shows twice as many. It can only be made once the newer
// frame has arrived, so each real frame is shown half a frame interval later than it would be: smoother motion for
// about half a frame of latency, plus the processing time.
import CoreMedia
import NokcanduCore
import CoreVideo
import Foundation
import QuartzCore
import VideoToolbox
import os

public final class StreamFrameGenerator: @unchecked Sendable {
    /// Whether this Mac can generate frames (macOS 26 or later, and a Mac the processor supports).
    public static var available: Bool {
        if #available(macOS 26.0, *) { return VTLowLatencyFrameInterpolationConfiguration.isSupported }
        return false
    }

    public typealias Frame = StreamMetalRenderer.Frame
    /// Where frames go to be drawn: real ones and generated ones, in the order they should be shown.
    private let output: (Frame) -> Void
    private let queue = DispatchQueue(label: "nokcandu.stream.framegen", qos: .userInteractive)

    // Queue only.
    private var previous: Frame?
    private var busy = false
    private var stopped = false
    /// The real frame waiting for its moment (half an interval after the generated one before it).
    private var held: (frame: Frame, id: Int)?
    private var heldID = 0
    /// Time between decoded frames, smoothed.
    private var interval = 1.0 / 60
    private var session: AnyObject?
    private var sessionKey: [Int]?
    private var starting = false
    private var unusable = false
    private var noted = false

    /// The display's refresh rate (Hz), read each frame; nil when not known.
    private let displayRate: () -> Double?
    /// Generating while the stream already runs at about the display's rate makes frames the screen can't show,
    /// for the latency and none of the smoothness: frames pass straight through then.
    private var tooFast = false

    public init(displayRate: @escaping () -> Double? = { nil }, output: @escaping (Frame) -> Void) {
        self.displayRate = displayRate
        self.output = output
    }

    /// Whether doubling a stream at this frame interval would show more frames on a display at `hz`: the doubled
    /// rate must fit, with a little room (a 60 fps stream on a 120 Hz screen, yes; 120 fps on 120 Hz, no).
    public static func helps(interval: Double, displayHz: Double?) -> Bool {
        guard let hz = displayHz, hz > 0, interval > 0 else { return true }
        return 2 / interval <= hz * 1.1
    }

    /// Any thread: a decoded frame.
    public func submit(_ f: Frame) { queue.async { [weak self] in self?.receive(f) } }

    /// Any thread: shows anything held back and stops making frames.
    public func stop() {
        queue.async { [weak self] in
            guard let self else { return }
            self.stopped = true
            self.flushHeld()
            if #available(macOS 26.0, *), let s = self.session as? Session { s.end() }
            self.session = nil; self.previous = nil
        }
    }

    private func log(_ s: String) { StreamMetalRenderer.log?(s) }

    private func receive(_ f: Frame) {
        if stopped { output(f); return }
        flushHeld()
        if let p = previous {
            let gap = f.decodedAt - p.decodedAt
            if gap > 0.002 && gap < 0.1 { interval += (gap - interval) * 0.1 }
        }
        defer { previous = f }
        let helps = Self.helps(interval: interval, displayHz: displayRate())
        if helps == tooFast {
            tooFast = !helps
            log(tooFast ? "Video: frame generation paused: the stream already runs at about the display's refresh rate" : "Video: frame generation resumed")
        }
        guard #available(macOS 26.0, *), !tooFast, !unusable, let p = previous, !busy, let s = sessionFor(f.image) else { output(f); return }
        busy = true
        let half = interval / 2
        Task.detached(priority: .userInitiated) { [weak self] in
            let made = try? await s.interpolate(previous: p.image, at: p.decodedAt, source: f.image, at: f.decodedAt)
            guard let self else { return }
            self.queue.async {
                self.busy = false
                guard !self.stopped, let made else { self.output(f); return }
                // The generated frame now; the real one half an interval later, unless a newer frame comes first.
                self.output(Frame(image: made, receivedAt: nil, decodedAt: CACurrentMediaTime()))
                self.heldID += 1
                let id = self.heldID
                self.held = (f, id)
                self.queue.asyncAfter(deadline: .now() + half) {
                    guard let h = self.held, h.id == id else { return }
                    self.held = nil
                    self.output(h.frame)
                }
            }
        }
    }

    private func flushHeld() {
        guard let h = held else { return }
        held = nil
        output(h.frame)
    }

    /// The processor for frames like this one: started in the background the first time (loading its model can
    /// take longer than a frame), frames passing straight through until it's ready.
    @available(macOS 26.0, *)
    private func sessionFor(_ image: CVPixelBuffer) -> Session? {
        let key = [CVPixelBufferGetWidth(image), CVPixelBufferGetHeight(image), Int(CVPixelBufferGetPixelFormatType(image))]
        if key == sessionKey, let s = session as? Session { return s }
        guard !starting else { return nil }
        if let s = session as? Session { s.end() }
        session = nil; sessionKey = key; starting = true
        Task.detached(priority: .userInitiated) { [weak self] in
            let result = Session.make(width: key[0], height: key[1], format: OSType(key[2]))
            guard let self else { return }
            self.queue.async {
                self.starting = false
                switch result {
                case .success(let s):
                    guard !self.stopped, self.sessionKey == key else { s.end(); return }
                    self.session = s
                    self.log("Video: frame generation on (Apple low-latency frame interpolation, \(key[0])×\(key[1]))")
                case .failure(let why):
                    self.unusable = true
                    if !self.noted { self.noted = true; self.log("Video: frame generation isn't available for this stream (\(why)); frames shown as they come") }
                }
            }
        }
        return nil
    }

    @available(macOS 26.0, *)
    final class Session: @unchecked Sendable {
        struct Problem: Error, CustomStringConvertible { let description: String }
        let processor = VTFrameProcessor()
        let pool: CVPixelBufferPool

        private init(pool: CVPixelBufferPool) { self.pool = pool }

        static func make(width: Int, height: Int, format: OSType) -> Result<Session, Problem> {
            guard VTLowLatencyFrameInterpolationConfiguration.isSupported else { return .failure(Problem(description: "not supported on this Mac")) }
            guard let config = VTLowLatencyFrameInterpolationConfiguration(frameWidth: width, frameHeight: height, numberOfInterpolatedFrames: 1) else {
                return .failure(Problem(description: "\(width)×\(height) isn't supported"))
            }
            guard config.supportedPixelFormats.contains(format), StreamMetalRenderer.canDraw(format) else {
                return .failure(Problem(description: "this colour format isn't supported"))
            }
            // Made frames in the same format as the decoded ones, so they're drawn the same way.
            var attributes = config.destinationPixelBufferAttributes as [String: Any]
            attributes[kCVPixelBufferPixelFormatTypeKey as String] = format
            attributes[kCVPixelBufferWidthKey as String] = width
            attributes[kCVPixelBufferHeightKey as String] = height
            attributes[kCVPixelBufferMetalCompatibilityKey as String] = true
            var pool: CVPixelBufferPool?
            guard CVPixelBufferPoolCreate(nil, [kCVPixelBufferPoolMinimumBufferCountKey as String: 4] as CFDictionary, attributes as CFDictionary, &pool) == kCVReturnSuccess,
                  let pool else { return .failure(Problem(description: "no frame buffers")) }
            let s = Session(pool: pool)
            do { try s.processor.startSession(configuration: config) } catch { return .failure(Problem(description: "\(error.localizedDescription)")) }
            return .success(s)
        }

        func interpolate(previous: CVPixelBuffer, at t0: Double, source: CVPixelBuffer, at t1: Double) async throws -> CVPixelBuffer {
            var made: CVPixelBuffer?
            guard CVPixelBufferPoolCreatePixelBuffer(nil, pool, &made) == kCVReturnSuccess, let made else { throw Problem(description: "no frame buffer") }
            // Colour and picture-area tags as on the frames it's made from.
            CVBufferPropagateAttachments(source, made)
            func time(_ s: Double) -> CMTime { CMTime(seconds: s, preferredTimescale: 1_000_000) }
            guard let src = Self.frame(source, time(t1)), let prev = Self.frame(previous, time(t0)), let dst = Self.frame(made, time((t0 + t1) / 2)),
                  let p = VTLowLatencyFrameInterpolationParameters(sourceFrame: src, previousFrame: prev, interpolationPhase: [0.5], destinationFrames: [dst]) else {
                throw Problem(description: "parameters")
            }
            try await processor.process(parameters: p)
            return made
        }

        private static func frame(_ b: CVPixelBuffer, _ t: CMTime) -> VTFrameProcessorFrame? { VTFrameProcessorFrame(buffer: b, presentationTimeStamp: t) }

        func end() { processor.endSession() }
    }
}
