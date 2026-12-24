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

    /// The colour that marks a layer on screen (the 3D overlay's layer dot, the layer note): its own, else the
    /// layer tab's colour for its position.
    public static func marker(layer: Int, colours: [String?], palette: [String]) -> String? {
        if colours.indices.contains(layer), let own = colours[layer] { return own }
        guard !palette.isEmpty else { return nil }
        return palette[max(0, layer) % palette.count]
    }
}
