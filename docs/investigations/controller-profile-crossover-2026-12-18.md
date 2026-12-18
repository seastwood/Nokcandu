# One controller typing another's profile; "Use on the Mac" (December 18, 2026)

GitHub issue 22. Setup reported: a DualShock 4 on Player 1 with its own profile, an 8BitDo Micro in Switch mode
(it presents itself as a Switch Pro Controller, `057E:2009`, "Pro Controller") on Player 2 with its own profile, both
connected over Bluetooth, in a Mac app (a text editor).

## Reports

1. With **Each controller uses its own profile at the same time** on, pressing Up on the 8BitDo typed both its own
   profile's key and the DualShock 4 profile's key. DualShock 4 presses typed only their own.
2. The same with the setting off.
3. With the 8BitDo's own profile set to **None** (Player 2, so "apps and games get it as it is"), its presses still
   typed the DualShock 4 profile's keys.
4. Right-clicking the 8BitDo's profile in the sidebar and choosing **Use on the Mac** made the DualShock 4's profile
   active instead (the sidebar then read "Controller on the Mac · DS4 Mac: Anki DS4 Nokcandu").

## Causes

- **Reports 1–3 (verified in code, not reproduced on hardware here):** input from a source Nokcandu can't put down to
  a listed controller counted as player 1 (`DesktopPad.drivesProfile` returns true for an unknown source). The
  8BitDo's GameController input wasn't put down to its device: matching was by name only, and taken-over controllers
  (read from their own reports while a profile maps them) were left out of the candidates, so macOS's copy of a
  taken controller was "unknown" too. Its presses therefore reached player 1's profile as well as its own seat or
  its own `owned:` source.
- **Report 4 (verified):** "Use on the Mac" set the *Mac's* profile. The Mac's profile is used only by a controller
  with no own profile, so with the controller in use having one (the DualShock 4), the choice changed nothing that
  was visible, and turning "Use a controller profile on the Mac" on made the DualShock 4's own profile apply.

## Changes

- `GameControllerMatch` (NokcanduCore): a GameController controller is matched to its HID device by name, then by
  kind (product category, for controllers whose GameController name differs from the device's), then by
  elimination; a controller whose only matches are taken-over devices is a **taken copy**, whose input is ignored
  everywhere (`ControllerDevices.isTakenCopy`, also used by `DeviceFeed.mainControllers`). Which controller each
  source is gets worked out again as soon as a driver source or takeover appears (`ControllerDevices.refreshSoon`),
  not at the next 2-second check.
- `UnidentifiedInput.holdsBack` (NokcanduCore), used by `DesktopPad.unidentifiedBesideOthers`: unknown input is held
  back from player 1's profile when another controller is kept apart (running its own profile, or set to another
  player) and the controller in use already has identified input of its own. It is logged once per source in the
  controller log. With every controller on player 1, or during a stream, nothing changes.
- **Use on the Mac** (profile right-click menu, profile page button) is now a menu: *As the Mac's Profile*, which
  lists the controllers that keep their own profile instead, and *Only on <controller> · Player n* for each
  connected controller, which sets that controller's own profile, turns on "Use a controller profile on the Mac",
  and for a controller on Player 2 or later turns on "Each controller uses its own profile at the same time" (the
  only way such a controller runs a profile on the Mac). Choosing a checked item again undoes it.
- The sidebar's profile subtitle says "Mac" only while the Mac's profile is in use, and names the controllers that
  have it as their own profile.
- Controllers: whenever own profiles are chosen but "Use a controller profile on the Mac" is off, a note says they
  aren't used, with a **Use on the Mac** button (before, the note showed only with the same-time setting on).

## Evidence

- Unit tests: `GameControllerMatchTests` (name, kind, taken copy, identical controllers, elimination) and
  `UnidentifiedInputTests` (held back beside a Player 2 controller or a running seat; never with every controller on
  player 1, when the controller in use has no identified input, or during a stream). Full suite, UI check and
  mapping check pass.
- Not yet confirmed on hardware with an 8BitDo controller in Switch mode beside a DualShock 4; the reporter's
  confirmation is pending. The maintainer's own check found it fixed; shipped in 0.16.11.

## Scope, migration and Undo

- Affects controller input on the Mac and in games for every controller kind; streams are unchanged. Nothing is
  stored differently and no settings are migrated; the menu changes only settings the user chooses in it.
- Undo: revert `GameControllerMatch.swift` (both enums), `unidentifiedBesideOthers` and the `isTakenCopy` checks in
  `DesktopPad`/`HIDDevices`, and `UseOnMacItems` in `ProfilesTab.swift`.
