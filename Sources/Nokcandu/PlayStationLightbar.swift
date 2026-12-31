// SPDX-License-Identifier: GPL-3.0-only
import AppKit
import IOKit.hid
import NokcanduCore
import NokcanduAddonKit

/// The layer's colour on DualShock 4 light bars, sent with the controller's own output report as well as through
/// GameController (`PadFeedback.light`). GameController's light only applies while Nokcandu is in front, and on
/// macOS 27 the light goes back to white when another app comes to the front. A controller Nokcandu has taken
/// over isn't in GameController's list at all. The output report reaches the controller in both cases (GitHub
/// issue 21). It is sent again shortly after another app comes to the front, because that is when macOS resets it.
@MainActor
final class PlayStationLightbar {
    static let shared = PlayStationLightbar()
    private var colour: (red: UInt8, green: UInt8, blue: UInt8)?
    private var observer: NSObjectProtocol?

    /// The colour for player 1's DualShock 4s ("#RRGGBB"). nil leaves them to macOS from now on.
    func set(_ hex: String?) {
        colour = hex.flatMap(PadFeedback.rgb).map { (Self.byte($0.0), Self.byte($0.1), Self.byte($0.2)) }
        guard colour != nil else { return }
        watchFocus()
        send()
    }

    /// Sends the colour again (another app came to the front, or a controller connected).
    func send() {
        guard let c = colour, Addons.shared.runningStream == nil else { return }
        for (device, bluetooth) in targets() {
            HIDOutput.send(PlayStationPad.ds4Lightbar(red: c.red, green: c.green, blue: c.blue, bluetooth: bluetooth), to: device)
        }
    }

    /// Player 1's DualShock 4s: the ones the profile in use reads (not another player's, nor one running its own
    /// profile beside it).
    private func targets() -> [(IOHIDDevice, Bool)] {
        let devices = ControllerDevices.shared
        let seats = MacControllerSeats.shared
        return devices.connected.compactMap { c in
            guard TakeoverPad.find(vendor: c.vendorID, product: c.productID) == .ps4, let reg = c.registryID,
                  seats.running[c.key] == nil, (devices.roster.controller(c.key)?.seat.explicit ?? 1) == 1,
                  let device = ControllerTakeover.shared.device(reg) ?? HIDDevices.shared.device(reg) else { return nil }
            return (device, c.bluetooth ?? false)
        }
    }

    private func watchFocus() {
        guard observer == nil else { return }
        observer = NSWorkspace.shared.notificationCenter.addObserver(forName: NSWorkspace.didActivateApplicationNotification,
                                                                      object: nil, queue: .main) { _ in
            MainActor.assumeIsolated {
                PlayStationLightbar.shared.send()
                // macOS puts its own light back a moment after the switch; send ours after it.
                for delay in [0.3, 1.0] {
                    DispatchQueue.main.asyncAfter(deadline: .now() + delay) { MainActor.assumeIsolated { PlayStationLightbar.shared.send() } }
                }
            }
        }
    }

    private static func byte(_ v: Float) -> UInt8 { UInt8((max(0, min(1, v)) * 255).rounded()) }
}
