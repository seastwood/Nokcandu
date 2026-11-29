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

    /// Layers that are turned on with a toggle but have no button that leaves them: nothing in the layer (its own
    /// buttons, or the base layer's where it has none of its own) turns it off, goes back to the base layer, or
    /// toggles a layer above it (the engine shows the highest layer that's on, so toggling one below changes
    /// nothing). A layer only ever held is never stuck: letting go of the button leaves it.
    public static func stuck(_ layers: Layers) -> [Int] {
        guard layers.count > 1 else { return [] }
        var toggledOn = Set<Int>()
        for l in layers { for b in l.bindings.values { for o in outputs(b) { if case .layerToggle(let n) = o, let i = index(n, layers), i > 0 { toggledOn.insert(i) } } } }
        return toggledOn.sorted().filter { l in
            var effective = layers[0].bindings
            for (k, v) in layers[l].bindings { effective[k] = v }
            let leaves = effective.values.contains { b in
                outputs(b).contains { o in
                    switch o {
                    case .layersOff: return true
                    case .layerToggle(let n): return (index(n, layers) ?? -1) >= l
                    default: return false
                    }
                }
            }
            return !leaves
        }
    }
}
