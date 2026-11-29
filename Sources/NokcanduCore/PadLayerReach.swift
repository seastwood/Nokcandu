// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// Which layer a button takes you to, and which layers you can get stuck in.
public enum PadLayerReach {
    public typealias Layers = [(name: String, bindings: [PadProfiles.Input: PadProfiles.Binding])]

    private static func outputs(_ b: PadProfiles.Binding) -> [PadProfiles.Output] { b.press + b.tap + b.hold + b.double + b.togetherOutputs }
    private static func index(_ name: String, _ layers: Layers) -> Int? {
        layers.firstIndex { $0.name.caseInsensitiveCompare(name) == .orderedSame }
    }

    /// The layer a binding switches to (held or toggled), 0 for Back to the base layer; nil if it doesn't.
    public static func target(_ b: PadProfiles.Binding?, layers: Layers) -> Int? {
        guard let b else { return nil }
        for o in outputs(b) {
            switch o {
            case .layerHold(let n), .layerToggle(let n): if let i = index(n, layers) { return i }
            case .layersOff: return 0
            default: break
            }
        }
        return nil
    }

    /// Layers that are turned on with a toggle but have no way out: nothing you can press while in it turns it
    /// off, goes back to the base layer, or toggles another layer on (the one turned on last is in front). That
    /// includes the buttons of a layer you can hold or toggle on from it, layer after layer: holding a layer whose
    /// own button goes back to the base layer is a way out (November 28, 2026: "layer 2", held from "Base copy",
    /// has Back to the base layer). While a layer is held over another, a button it doesn't set does what it does
    /// underneath, as the engine looks it up. A layer only ever held is never stuck: letting go of the button leaves it.
    public static func stuck(_ layers: Layers) -> [Int] {
        guard layers.count > 1 else { return [] }
        var toggledOn = Set<Int>()
        for l in layers { for b in l.bindings.values { for o in outputs(b) { if case .layerToggle(let n) = o, let i = index(n, layers), i > 0 { toggledOn.insert(i) } } } }
        return toggledOn.sorted().filter { !canLeave($0, layers) }
    }

    private static func canLeave(_ l: Int, _ layers: Layers) -> Bool {
        func over(_ under: [PadProfiles.Input: PadProfiles.Binding], _ m: Int) -> [PadProfiles.Input: PadProfiles.Binding] {
            var e = under; for (k, v) in layers[m].bindings { e[k] = v }; return e
        }
        // Breadth first through the layers you can bring to the front from here, with what each button does there.
        var queue: [(layer: Int, effective: [PadProfiles.Input: PadProfiles.Binding])] = [(l, over(layers[0].bindings, l))]
        var seen: Set<Int> = [l]
        while !queue.isEmpty {
            let (here, effective) = queue.removeFirst()
            for b in effective.values {
                for o in outputs(b) {
                    switch o {
                    case .layersOff: return true
                    case .layerToggle(let n):
                        guard let m = index(n, layers) else { continue }
                        // Turning l off, or toggling another layer to the front from l itself.
                        if m == l || (here == l && m != 0) { return true }
                        if m > 0, !seen.contains(m) { seen.insert(m); queue.append((m, over(effective, m))) }
                    case .layerHold(let n):
                        guard let m = index(n, layers), m > 0, !seen.contains(m) else { continue }
                        seen.insert(m); queue.append((m, over(effective, m)))
                    default: break
                    }
                }
            }
        }
        return false
    }
}
