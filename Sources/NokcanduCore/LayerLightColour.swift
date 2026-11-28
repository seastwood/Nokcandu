// SPDX-License-Identifier: GPL-3.0-only
import Foundation

public enum LayerLightColour {
    /// The colour a light bar shows on a layer: its own, else (with tabColours, and more than one layer) the layer
    /// tab's colour for its position, else the base layer's.
    public static func colour(layer: Int, colours: [String?], palette: [String], tabColours: Bool) -> String? {
        if colours.indices.contains(layer), let own = colours[layer] { return own }
        if tabColours, colours.count > 1, !palette.isEmpty, layer >= 0 { return palette[layer % palette.count] }
        return colours.first ?? nil
    }
}
