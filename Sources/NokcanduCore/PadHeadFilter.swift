import Foundation

/// The One Euro filter (Casiez, Roussel and Vogel, 2012): smooths a noisy signal when it moves slowly and follows it
/// closely when it moves fast, so a steady head doesn't shimmer and a quick turn doesn't lag. `minCutoff` (Hz) sets
/// the smoothing at rest; `beta` how quickly the cutoff opens with speed (per unit a second).
public struct OneEuroFilter {
    public var minCutoff: Double
    public var beta: Double
    public var derivativeCutoff = 1.0
    private var last: (time: Double, value: Double, speed: Double)?
    public init(minCutoff: Double, beta: Double) { self.minCutoff = minCutoff; self.beta = beta }
    public mutating func reset() { last = nil }
    static func alpha(cutoff: Double, dt: Double) -> Double {
        let tau = 1 / (2 * .pi * max(cutoff, 1e-6))
        return 1 / (1 + tau / dt)
    }
    public mutating func filter(_ value: Double, at time: Double) -> Double {
        guard value.isFinite, time.isFinite else { return value }
        guard let prev = last, time > prev.time else { last = (time, value, 0); return value }
        let dt = min(0.5, time - prev.time)
        let rawSpeed = (value - prev.value) / dt
        let speed = prev.speed + Self.alpha(cutoff: derivativeCutoff, dt: dt) * (rawSpeed - prev.speed)
        let cutoff = minCutoff + beta * abs(speed)
        let out = prev.value + Self.alpha(cutoff: cutoff, dt: dt) * (value - prev.value)
        last = (time, out, speed)
        return out
    }
}

/// Head yaw and pitch through two One Euro filters. Angles are unwrapped first, so turning past ±180° doesn't make
/// the filter swing the long way round.
public struct PadHeadPoseFilter {
    private var yaw: OneEuroFilter, pitch: OneEuroFilter
    private var unwrapped: (yaw: Double, pitch: Double, rawYaw: Double, rawPitch: Double)?
    /// `response` is the profile's Response (0.05…1): higher follows more closely.
    public init(response: Double = 0.5) {
        let (c, b) = Self.parameters(response)
        yaw = OneEuroFilter(minCutoff: c, beta: b); pitch = OneEuroFilter(minCutoff: c, beta: b)
    }
    /// Rest cutoff 0.4…6 Hz with Response; the cutoff opens by 8 Hz for each radian a second of head speed.
    static func parameters(_ response: Double) -> (Double, Double) {
        let r = min(1, max(0.05, response.isFinite ? response : 0.5))
        return (0.4 + r * 5.6, 8)
    }
    public mutating func reset() { yaw.reset(); pitch.reset(); unwrapped = nil }
    public mutating func filter(yaw y: Double, pitch p: Double, at time: Double, response: Double) -> (Double, Double) {
        let (c, b) = Self.parameters(response)
        yaw.minCutoff = c; yaw.beta = b; pitch.minCutoff = c; pitch.beta = b
        func wrapped(_ x: Double) -> Double { atan2(sin(x), cos(x)) }
        let u = unwrapped.map { (yaw: $0.yaw + wrapped(y - $0.rawYaw), pitch: $0.pitch + wrapped(p - $0.rawPitch)) } ?? (yaw: y, pitch: p)
        unwrapped = (u.yaw, u.pitch, y, p)
        return (wrapped(yaw.filter(u.yaw, at: time)), wrapped(pitch.filter(u.pitch, at: time)))
    }
}

/// Response curves for head motion. 1 is linear (as before); above 1, small motions do less and large ones more.
public enum PadHeadCurve {
    public static let range: ClosedRange<Double> = 1...3
    /// A stick position (−1…1) along the curve.
    public static func stick(_ v: Double, curve: Double) -> Double {
        guard curve != 1, v.isFinite else { return v }
        return (v < 0 ? -1 : 1) * pow(min(1, abs(v)), curve)
    }
    /// How much to scale a mouse movement made at `speed` radians a second: 1 at about 57° a second (1 rad/s),
    /// less below and more above, within 0.15…4 so neither end runs away.
    public static func mouseGain(speed: Double, curve: Double) -> Double {
        guard curve != 1, speed.isFinite else { return 1 }
        return min(4, max(0.15, pow(max(speed, 1e-4), curve - 1)))
    }
}

/// opentrack's UDP format, which phone apps (SmoothTrack and others), opentrack itself and FaceTrackNoIR send: six
/// little-endian doubles, x, y, z (centimetres) then yaw, pitch, roll (degrees, yaw positive to the left and pitch
/// positive up, as headphone motion), sometimes followed by a frame number.
public enum OpenTrackPacket {
    public struct Pose: Equatable, Sendable {
        public var x, y, z: Double         // centimetres
        public var yaw, pitch, roll: Double // radians
    }
    public static func parse(_ data: Data) -> Pose? {
        guard data.count >= 48 else { return nil }
        var v = [Double](repeating: 0, count: 6)
        for i in 0..<6 {
            var bits: UInt64 = 0
            for b in 0..<8 { bits |= UInt64(data[data.startIndex + i * 8 + b]) << (8 * UInt64(b)) }
            v[i] = Double(bitPattern: bits)
        }
        guard v.allSatisfy({ $0.isFinite && abs($0) < 100_000 }) else { return nil }
        let r = Double.pi / 180
        return Pose(x: v[0], y: v[1], z: v[2], yaw: v[3] * r, pitch: v[4] * r, roll: v[5] * r)
    }
    /// The same layout, for sending a pose on (to the Wine games' head-tracking bridge).
    public static func encode(_ p: Pose) -> Data {
        var d = Data(capacity: 48)
        let r = 180 / Double.pi
        for v in [p.x, p.y, p.z, p.yaw * r, p.pitch * r, p.roll * r] {
            var bits = v.bitPattern.littleEndian
            withUnsafeBytes(of: &bits) { d.append(contentsOf: $0) }
        }
        return d
    }
}
