// SPDX-License-Identifier: GPL-3.0-only
import Foundation
import NokcanduLink

/// Conversions from the remapper's controller output to the link protocol's pad state (`nkl_pad`): GameStream's
/// button bits, sticks with y up, triggers 0…255. The same conventions Streams uses for a GameStream host.
public enum LinkPads {
    /// SDL's button order, the pad engine's output (0…20).
    static let sdlOrder: [PadProfiles.Input] = [.a, .b, .x, .y, .back, .guide, .start, .ls, .rs, .lb, .rb, .up, .down, .left, .right,
                                                .misc, .paddle1, .paddle2, .paddle3, .paddle4, .touchpad]

    public static func button(sdl b: Int) -> UInt32 { sdlOrder.indices.contains(b) ? button(sdlOrder[b]) : 0 }

    public static func button(_ i: PadProfiles.Input) -> UInt32 {
        let v: nkl_button
        switch i {
        case .a: v = NKL_BUTTON_A
        case .b: v = NKL_BUTTON_B
        case .x: v = NKL_BUTTON_X
        case .y: v = NKL_BUTTON_Y
        case .back: v = NKL_BUTTON_BACK
        case .guide: v = NKL_BUTTON_GUIDE
        case .start: v = NKL_BUTTON_START
        case .ls: v = NKL_BUTTON_LS
        case .rs: v = NKL_BUTTON_RS
        case .lb: v = NKL_BUTTON_LB
        case .rb: v = NKL_BUTTON_RB
        case .up: v = NKL_BUTTON_UP
        case .down: v = NKL_BUTTON_DOWN
        case .left: v = NKL_BUTTON_LEFT
        case .right: v = NKL_BUTTON_RIGHT
        case .misc: v = NKL_BUTTON_MISC
        case .paddle1: v = NKL_BUTTON_PADDLE1
        case .paddle2: v = NKL_BUTTON_PADDLE2
        case .paddle3: v = NKL_BUTTON_PADDLE3
        case .paddle4: v = NKL_BUTTON_PADDLE4
        case .touchpad: v = NKL_BUTTON_TOUCHPAD
        default: return 0
        }
        return v.rawValue
    }

    /// A pad engine axis (SDL's: sticks −32768…32767 with y down, triggers 0…32767).
    public static func apply(engineAxis a: Int, value v: Int, to p: inout nkl_pad) {
        apply(axis: a, fraction: Double(v) / 32767, deadZone: false, to: &p)
    }

    /// A GameController reading as PadGC reports it (sticks −1…1 with y down, triggers 0…1). With `deadZone`, the
    /// small resting noise of a real controller is cut, as Streams does, so an idle controller sends nothing.
    public static func apply(axis: Int, fraction raw: Double, deadZone: Bool = true, to p: inout nkl_pad) {
        let v = !deadZone ? raw : axis < 4 ? (abs(raw) < 0.06 ? 0 : raw) : (raw < 0.03 ? 0 : raw)
        switch axis {
        case 0: p.lx = stick(v)
        case 1: p.ly = stick(-v)
        case 2: p.rx = stick(v)
        case 3: p.ry = stick(-v)
        case 4: p.lt = UInt8(max(0, min(255, (v * 255).rounded())))
        case 5: p.rt = UInt8(max(0, min(255, (v * 255).rounded())))
        default: break
        }
    }

    static func stick(_ v: Double) -> Int16 { Int16(max(-32768, min(32767, (v * 32767).rounded()))) }

    /// Whether two states would look the same to a game (the sequence number aside).
    public static func same(_ a: nkl_pad, _ b: nkl_pad) -> Bool {
        var x = a, y = b
        x.sequence = 0; y.sequence = 0
        return withUnsafeBytes(of: &x) { ax in withUnsafeBytes(of: &y) { ay in ax.elementsEqual(ay) } }
    }

    /// Mouse buttons: the pad engine's (left, right, middle, back, forward = 0…4) to the link's (1 left, 2 middle,
    /// 3 right, 4 back, 5 forward).
    public static func mouseButton(engine b: Int) -> UInt16? {
        switch b {
        case 0: return 1
        case 1: return 3
        case 2: return 2
        case 3: return 4
        case 4: return 5
        default: return nil
        }
    }
}
