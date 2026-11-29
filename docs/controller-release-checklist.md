# Controller release checklist

Hardware checks before tagging a release that touches controllers. The automated part (`build-app.sh --test`: unit tests, the engine stress test, the screen check) runs on every build; this is what only real controllers can show. Keep `~/Library/Logs/Nokcandu/Controllers.log` open (`tail -f`) while going through it: every hand-off is logged.

For each controller you have (Steam Controller by receiver and cable, Switch Pro by Bluetooth and USB, DualSense/DualShock 4, Xbox), with a profile that maps it and has at least two layers, one of which passes the controller on:

1. **Connect.** Turn it on or plug it in with Nokcandu running. The Controllers panel shows it once, with the right connection; the Input row shows real button names as you press. Switch Pro: player lights steady (not sweeping).
2. **Both links (Switch Pro).** Paired by Bluetooth, plug it in by USB. The Bluetooth entry says "Left alone: plugged in by USB too"; input keeps coming over USB for a few minutes with no dropout.
3. **Hand-off.** Switch to the layer that passes the controller on and back, ten times quickly; switch apps the same way. No stuck key, mouse button or controller button; no double input; no dropout longer than the switch itself. The log shows "taken" and "given back", nothing about restarting or switched-off reports more than once.
4. **Unplug and turn off mid-press.** Hold a mapped button and unplug or switch off the controller. Whatever it held is let go.
5. **Layers.** With a layer later in the list toggled on, hold a button for an earlier layer: that layer is in front while held and the later one returns on release. A button set to Back to the base layer leaves every toggled layer. Buttons that switch layers show their layer's colour on the overlay.
6. **Lights.** Layer lights (if turned on): light bar colour, Switch Pro Home ring, Steam logo follow the layer; turning each option off puts the light back.
7. **Rumble.** Ping from the Controllers panel; a mapped rumble while handing off stops on its own.
8. **Quit.** Quit Nokcandu with a layer on that lights the Home ring or dims the Steam logo: the lights go back; the controller works in macOS (System Settings → Game Controllers shows it responding).

Record anything odd with its time; the log line at that time is usually the cause.
