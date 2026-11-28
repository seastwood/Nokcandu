// SPDX-License-Identifier: GPL-3.0-only
import Foundation

/// Lights that show which layer is on, beyond a layer's own colour (which light bars always show). Each is off
/// unless turned on, and each only ever adds to what a controller does: if a controller ignores it, nothing else
/// changes. Turning one off puts the light back as it was.
@MainActor
enum LayerLights {
    /// PlayStation light bars (and other colour lights) take the layer tab's colour when a layer has none of its own.
    static var tabColours: Bool {
        get { UserDefaults.standard.bool(forKey: "layerLightsTabColours") }
        set { UserDefaults.standard.set(newValue, forKey: "layerLightsTabColours"); DesktopPad.shared.refreshLayerLights() }
    }
    /// A Switch Pro Controller's Home ring: off on the base layer, on in any other. Only while Nokcandu reads the
    /// controller itself (taken from macOS); macOS has no way to set it.
    static var switchProHome: Bool {
        get { UserDefaults.standard.bool(forKey: "layerLightsSwitchProHome") }
        set { UserDefaults.standard.set(newValue, forKey: "layerLightsSwitchProHome"); DesktopPad.shared.refreshLayerLights() }
    }
    /// The original Steam Controller's logo: full on the base layer, dim in any other.
    static var steamLogo: Bool {
        get { UserDefaults.standard.bool(forKey: "layerLightsSteamLogo") }
        set { UserDefaults.standard.set(newValue, forKey: "layerLightsSteamLogo"); DesktopPad.shared.refreshLayerLights() }
    }

    /// The logo's brightness on a layer other than the base.
    static let steamLogoDim = 15
}
