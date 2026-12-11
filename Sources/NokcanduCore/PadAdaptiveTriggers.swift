import Foundation

/// DualSense adaptive triggers set in a controller profile (and optionally per layer): a feel for L2 and R2 while
/// the profile is in use. A game or stream that sets its own effects (a DSX mod, a stream's host) takes over while
/// it does. Played through Apple's GameController framework, which offers resistance, a trigger wall ("weapon") and
/// vibration; the presets below are built from those.
public struct PadAdaptiveTriggers: Codable, Hashable, Sendable {
    public var left: PadAdaptiveTrigger
    public var right: PadAdaptiveTrigger
    public init(left: PadAdaptiveTrigger = .init(), right: PadAdaptiveTrigger = .init()) { self.left = left; self.right = right }
    public var isOff: Bool { left.mode == .off && right.mode == .off }
}

public struct PadAdaptiveTrigger: Codable, Hashable, Sendable {
    public enum Mode: String, Codable, CaseIterable, Sendable {
        case off, resistance, progressive, wall, hardStop, vibration, machineGun, gallop, zones
        public var title: String {
            switch self {
            case .off: "Off (normal trigger)"
            case .resistance: "Resistance"
            case .progressive: "Progressive (stiffer the further you pull)"
            case .wall: "Trigger wall (weapon)"
            case .hardStop: "Hard stop"
            case .vibration: "Vibration"
            case .machineGun: "Machine gun"
            case .gallop: "Gallop"
            case .zones: "Custom (10 zones)"
            }
        }
        /// Which settings the mode uses.
        public var usesStart: Bool { [.resistance, .progressive, .wall, .hardStop, .vibration, .machineGun, .gallop].contains(self) }
        public var usesEnd: Bool { self == .wall }
        public var usesStrength: Bool { self != .off && self != .zones }
        public var usesFrequency: Bool { [.vibration, .machineGun, .gallop].contains(self) }
    }
    public var mode: Mode = .off
    /// Where along the pull it starts (0 released … 1 fully pulled), and where a trigger wall gives way.
    public var start = 0.3
    public var end = 0.7
    /// 0…1.
    public var strength = 0.6
    /// Vibration speed, 0…1 of the controller's range.
    public var frequency = 0.3
    /// Custom: resistance in each of the 10 zones from released to fully pulled, 0…1.
    public var zones: [Double] = Array(repeating: 0, count: 10)

    public init(mode: Mode = .off) { self.mode = mode }
    public init(from d: Decoder) throws {
        let c = try d.container(keyedBy: CodingKeys.self), base = PadAdaptiveTrigger()
        mode = (try? c.decode(Mode.self, forKey: .mode)) ?? .off
        func unit(_ k: CodingKeys, _ v: Double) -> Double { min(1, max(0, ((try? c.decode(Double.self, forKey: k)) ?? v).nanSafe(v))) }
        start = unit(.start, base.start); end = unit(.end, base.end); strength = unit(.strength, base.strength); frequency = unit(.frequency, base.frequency)
        let z = ((try? c.decode([Double].self, forKey: .zones)) ?? base.zones).map { min(1, max(0, $0.nanSafe(0))) }
        zones = Array((z + Array(repeating: 0, count: 10)).prefix(10))
    }

    /// The effect to play.
    public var effect: StreamAdaptiveTrigger {
        let s = Float(max(0.05, strength)), st = Float(start), f = Float(frequency)
        switch mode {
        case .off: return .off
        case .resistance: return .feedbackFrom(start: st, strength: s)
        case .progressive:
            // Nothing before the start, then rising to full strength at the end of the pull.
            let first = Int((start * 9).rounded())
            return .feedback((0..<10).map { z in z < first ? 0 : Float(max(1, z - first + 1)) / Float(max(1, 10 - first)) * s })
        case .wall: return .weapon(start: min(st, Float(end) - 0.1).clamped01, end: max(Float(end), st + 0.1).clamped01, strength: s)
        case .hardStop: return .feedbackFrom(start: st, strength: 1)
        case .vibration: return .vibrationFrom(start: st, amplitude: s, frequency: f)
        case .machineGun: return .vibrationFrom(start: st, amplitude: s, frequency: max(0.6, f))
        case .gallop: return .vibrationFrom(start: st, amplitude: s, frequency: min(0.15, f))
        case .zones:
            let v = zones.map(Float.init)
            return v.allSatisfy { $0 == 0 } ? .off : .feedback(v)
        }
    }
}

private extension Double { func nanSafe(_ d: Double) -> Double { isFinite ? self : d } }
private extension Float { var clamped01: Float { Swift.min(1, Swift.max(0, self)) } }

// MARK: - DSX (DualSenseX) messages

/// Messages Windows game mods send to DSX (DualSenseX, version 2): JSON over UDP to 127.0.0.1:6969,
/// `{"instructions":[{"type":1,"parameters":[controller, trigger, mode, …]}]}`. Nokcandu reads the ones it can play
/// on a DualSense (adaptive triggers, light bar, rumble) and ignores the rest. Strict about what it accepts: a
/// message larger than `maxSize`, or with more than `maxInstructions`, is ignored whole.
public enum DSXMessage: Equatable {
    case trigger(controller: Int, right: Bool, effect: StreamAdaptiveTrigger?, mode: Int)
    case light(controller: Int, r: UInt8, g: UInt8, b: UInt8)
    case rumble(controller: Int, light: Double, heavy: Double)

    public static let port: UInt16 = 6969
    public static let maxSize = 16 * 1024
    public static let maxInstructions = 32

    /// DSX's trigger modes (TriggerMode in DSX version 2).
    public enum Mode: Int, Sendable {
        case normal = 0, gameCube, verySoft, soft, hard, veryHard, hardest, rigid, vibrateTrigger, choppy, medium,
             vibrateTriggerPulse, customTriggerValue, resistance, bow, galloping, semiAutomaticGun, automaticGun, machine
    }

    public static func parse(_ data: Data) -> [DSXMessage] {
        guard data.count <= maxSize, let root = try? JSONSerialization.jsonObject(with: data) as? [String: Any],
              let list = (root["instructions"] ?? root["Instructions"]) as? [[String: Any]], list.count <= maxInstructions else { return [] }
        return list.compactMap { i in
            guard let type = int(i["type"] ?? i["Type"]), let p = (i["parameters"] ?? i["Parameters"]) as? [Any] else { return nil }
            let n = p.prefix(12).map(int)
            func at(_ k: Int) -> Int? { k < n.count ? n[k] : nil }
            switch type {
            case 1:
                guard let c = at(0), let t = at(1), t == 1 || t == 2, let m = at(2) else { return nil }
                return .trigger(controller: c, right: t == 2, effect: effect(mode: m, Array(n.dropFirst(3)).map { $0 ?? 0 }), mode: m)
            case 2:
                guard let c = at(0), let r = at(1), let g = at(2), let b = at(3) else { return nil }
                return .light(controller: c, r: byte(r), g: byte(g), b: byte(b))
            case 5:
                guard let c = at(0), let l = at(1), let h = at(2) else { return nil }
                return .rumble(controller: c, light: Double(byte(l)) / 255, heavy: Double(byte(h)) / 255)
            default:
                return nil
            }
        }
    }

    /// A DSX trigger mode as the nearest effect the GameController framework can play; nil for one it can't
    /// (DSX's raw custom values), which leaves the trigger as it is.
    public static func effect(mode: Int, _ v: [Int]) -> StreamAdaptiveTrigger? {
        func a(_ i: Int, _ d: Int = 0) -> Int { i < v.count ? v[i] : d }
        func unit(_ x: Int, _ top: Int) -> Float { Float(min(max(0, x), top)) / Float(top) }
        guard let m = Mode(rawValue: mode) else { return nil }
        switch m {
        case .normal: return .off
        case .verySoft: return .feedbackFrom(start: 0, strength: 0.15)
        case .soft: return .feedbackFrom(start: 0, strength: 0.3)
        case .medium: return .feedbackFrom(start: 0, strength: 0.5)
        case .hard: return .feedbackFrom(start: 0, strength: 0.65)
        case .veryHard: return .feedbackFrom(start: 0, strength: 0.8)
        case .hardest, .rigid: return .feedbackFrom(start: 0, strength: 1)
        case .gameCube: return .feedbackFrom(start: 0.75, strength: 1)
        case .choppy: return .feedback((0..<10).map { $0 % 2 == 0 ? 0.6 : 0 })
        case .vibrateTrigger: return .vibrationFrom(start: 0, amplitude: 1, frequency: unit(a(0, 10), 255) == 0 ? 0.05 : unit(a(0, 10), 255))
        case .vibrateTriggerPulse: return .vibrationFrom(start: 0, amplitude: 0.6, frequency: 0.05)
        // Resistance: start 0–9, force 0–8.
        case .resistance: return a(1) == 0 ? .off : .feedbackFrom(start: unit(a(0), 9), strength: unit(a(1), 8))
        // Bow: start 0–8, end 0–8, force 0–8, snap force 0–8 (the snap has no equivalent).
        case .bow: return a(1) <= a(0) || a(2) == 0 ? .off : .weapon(start: unit(a(0), 8), end: unit(a(1), 8), strength: unit(a(2), 8))
        // Semi-automatic gun: start 2–7, end 0–8, force 0–8.
        case .semiAutomaticGun: return a(1) <= a(0) || a(2) == 0 ? .off : .weapon(start: unit(a(0), 9), end: unit(a(1), 9), strength: unit(a(2), 8))
        // Galloping: start 0–8, end 0–9, first foot 0–6, second foot 0–7, frequency 0–255.
        case .galloping: return a(4) == 0 ? .off : .vibrationFrom(start: unit(a(0), 9), amplitude: 0.6, frequency: unit(a(4), 255))
        // Automatic gun: start 0–9, strength 0–8, frequency 0–255.
        case .automaticGun: return a(1) == 0 || a(2) == 0 ? .off : .vibrationFrom(start: unit(a(0), 9), amplitude: unit(a(1), 8), frequency: unit(a(2), 255))
        // Machine: start 0–9, end 0–9, strength A 0–7, strength B 0–7, frequency 0–255, period.
        case .machine: return a(4) == 0 ? .off : .vibrationFrom(start: unit(a(0), 9), amplitude: unit(max(a(2), a(3)), 7), frequency: unit(a(4), 255))
        case .customTriggerValue: return nil
        }
    }

    static func int(_ v: Any?) -> Int? {
        switch v {
        case let i as Int: return i
        case let d as Double where d.isFinite: return Int(d)
        case let s as String: return Int(s)
        case let b as Bool: return b ? 1 : 0
        default: return nil
        }
    }
    static func byte(_ i: Int) -> UInt8 { UInt8(min(255, max(0, i))) }
}
