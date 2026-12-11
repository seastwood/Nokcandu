# DualSense effects outside streams

December 10, 2026. `DualSenseEffects` decides what a DualSense's adaptive triggers do outside a stream, in this
order:

1. A stream's host: `StreamInput` sets the triggers itself while a stream does (`hostControls`); nothing else
   touches them until the stream resets them.
2. A Windows game mod talking DSX (below), while it sends and for 10 seconds after.
3. The controller profile in use: its **Adaptive Triggers** (trigger page of the editor), or the active layer's own
   (`PadProfiles.adaptiveTriggers` gives one per layer in engine order; `DesktopPad` passes the current one on
   every profile or layer change).
4. Otherwise normal triggers.

Effects are played through Apple's GameController framework (`GCDualSenseAdaptiveTrigger`): resistance, a trigger
wall and vibration. The profile presets (`PadAdaptiveTrigger.Mode`) are built from those: resistance, progressive,
trigger wall, hard stop, vibration, machine gun (fast vibration), gallop (slow vibration) and ten custom zones. A bow's
snap-back and DSX's raw custom values have no equivalent and are not offered or are left as they are. Reconnected
controllers get the current effects again. Settings decode clamped (0…1, ten zones) so a hand-edited or shared
profile can't send out-of-range values.

### DualSense taken from macOS

With a profile that takes controllers from macOS (exclusive HID access, `ControllerTakeover`), macOS's
GameController copy of the DualSense can't reach the controller, so it is left out and the effects go in Nokcandu's
own output reports instead: `StreamAdaptiveTrigger.rawEffect` encodes each effect as the controller's raw bytes
(0x05 off, 0x21 zoned resistance, 0x25 weapon, 0x26 zoned vibration), and `TakeoverPadDecoder.triggers` writes
them (enable bits 0x04 right, 0x08 left; right effect at byte 10 of the effects block, left at 21; USB report 0x02,
Bluetooth 0x31 with its CRC). Only the trigger enable bits are set, so rumble, lights and audio are untouched. A
DualSense gets the effects in use once it's taken, and normal triggers just before it's handed back (macOS's driver
doesn't reset them). In a stream, the host's raw bytes are passed through unchanged, so effects GameController has
no mode for (galloping, machine, bow) work too. Tests: `DualSenseTakeoverTriggerTests`.

## DSX bridge

Controls → Controller Settings → **DualSense Effects from Game Mods (DSX, experimental)**, off by default. Mods written for DSX
(DualSenseX, version 2) send JSON over UDP to 127.0.0.1:6969:
`{"instructions":[{"type":1,"parameters":[controller, trigger, mode, …]}]}`. Types read: 1 trigger update (trigger 1
left, 2 right; DSX's 19 trigger modes, mapped to the nearest effect by `DSXMessage.effect`), 2 light bar (r, g, b),
5 rumble (light, heavy motor). Others are ignored. Each message is answered with a status reply, as DSX does.

Security and stability: the listener binds 127.0.0.1 only (`requiredLocalEndpoint`, `acceptLocalOnly`), so nothing
on the network can reach it; Wine games reach it as on Windows. Messages over 16 KB or with more than 32 instructions
are dropped whole; at most 8 senders are kept. A port already in use (another DSX-compatible app) is reported in
the settings rather than taken over. Controller numbers are DualSense controllers in connection order. Light-bar
colours set by a mod are put back when it stops.

Tests: `DualSenseTriggerTests`. Not yet verified with a real DSX mod in a Wine game, or with DualSense Edge.
