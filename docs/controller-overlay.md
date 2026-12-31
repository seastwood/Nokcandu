# Controller overlay

Controls → **3D Overlay** (its own page since December 9, 2026; first added November 19, 2026 under Controller Settings): a 3D controller showing the buttons,
sticks, triggers and trackpads as they're used, turning with the gyro. For streaming or recording.

- **Show**: *Over games and streams*, a click-through panel above everything (full-screen games and streams too),
  dragged into place with **Move Overlay…** (position saved as a fraction of the screen, with the screen's name);
  *In its own window (for OBS)*, a resizable window to add as a macOS Screen Capture source set to Window, best with
  **Background → Colour** and a Chroma Key filter; or *Off*. Closing the window turns it off.
- **Size**, **Opacity**, **Body**, **Buttons**, **Pressed** and **Background** colours, **Turn with the gyro**,
  **Movement shown** (0–150%) and **Recentre**. Everything applies at once; settings are one JSON value in
  UserDefaults (`controllerOverlay`, `ControllerOverlaySettings`), decoded tolerantly.
- **Controller**: *The controller in use* (default) or one drawing always: Steam Controller (2015), Steam Controller
  (2026), Xbox, Switch Pro Controller, DualShock 4 / DualSense. Sources are read like the remapper reads them and left
  unchanged: Steam Controllers from `SteamControllerUSB`; controllers Nokcandu drives itself or maps
  (`MappedGamepads`, with their motion); controllers macOS knows (`GCController`, Steam ones excluded), looked at 60
  times a second while one is connected, with no handlers replaced. The one shown is the last used (a button, a pad
  touched, a stick or trigger pushed past about a third); its drawing comes from its name
  (`ControllerOverlaySettings.Model.forName`, Xbox's for anything unknown). Gravity's sign differs between sources:
  one that reads up as negative at first is turned round. Settings saved by the first version (only "steam2015")
  become *The controller in use*.

## Profile buttons (December 9, 2026)

A controller profile's **Add → 3D Overlay** menu holds every overlay action:

| Action | Token | What it does |
|---|---|---|
| Show/hide the overlay | `overlayshow` | Each press hides the overlay or brings it back. Over the screen the panel is ordered out and SceneKit paused; in a full-screen stream the overlay is removed from the frame pipeline (no per-frame cost while hidden); in its own window only the controller disappears, so a capture source keeps its window. Not saved: switching the overlay off and on, or relaunching, shows it again. |
| Mappings while held | `overlaymapshold` | Mappings shown while held, whatever **Show mappings** is set to; with *Always*, it zooms instead. Also shows a hidden overlay while held. |
| Mappings on/off | `overlaymapstoggle` | Each press shows or hides the mappings (zoom toggle with *Always*). |
| Next style | `overlaystyle` | Default, then each saved style, round again. |
| Recentre | `overlayrecenter` | Same as the Recentre button and the Back+Start hold. |

The original `overlay` token ("Show mappings on the overlay") still works as before and follows **Show mappings**;
it is no longer offered in the menu. **Show mappings** now offers *Off* and *Always*; the older *While held* and *On
and off* choices appear only while selected. The pad engine reports these actions through `sink.menu` ids 246–250.
Profiles saved with them read as *Nothing* in older versions (lenient decoding).

## Saved styles

**Styles** keeps named looks (size, opacity, view angle, colours, gradients, background) under the
`controllerOverlayStyles` default, at most 50. *Default* is built in. A style is in use when the current look equals it
exactly; any change shows as unsaved. Copy Style / Paste Style still exchange a style as text.

## How it's built

- Each drawing is an `OverlayLayout` (body outline plus parts: buttons, d-pad, sticks, trackpads, bumpers, triggers,
  grip and back buttons) built by `OverlayControllerModel` from SceneKit shapes; the 2026 controller uses the editor's
  own outline and landmarks (`Steam2026PictureGeometry`). Triggers sit raised behind the bumpers so they show from the
  front: part pulled, a soft colour and a filling bar; fully pulled, solid. Sticks light while moved. Its axes are the
  gyro's (x right, y out of the face, z towards the player), so motion applies directly.
- Motion (`ControllerOverlayMotion`, NokcanduCore): the gyro integrated as a quaternion; gravity from the
  accelerometer corrects the tilt (2/s, only between 0.8 and 1.2 g so shakes don't count); with no compass, the
  heading returns to the front (0.25/s); a slowly followed bias and a small dead zone keep a resting gyro still.
  Tests: `ControllerOverlayTests`.
- Efficiency: the SceneKit view doesn't render continuously. Each report updates the motion filter (cheap); a draw
  is scheduled at most 60 times a second and skipped unless the input looks different (`looksLike`: within 1%) or
  the drawing would turn more than a fifth of a degree. A controller at rest draws nothing.
- Anything drawn over a full-screen stream stops macOS sending the stream's frames straight to the display, which
  can add a millisecond or two; the setting says so.

## On-screen notes: position, layer colour and per-profile layer notes

December 24, 2026 (GitHub issue 26, ships in 0.17.2). The small notes Nokcandu shows when a layer or the gyro switches, a routine starts and so on are drawn by `PadHUD` (`Sources/Nokcandu/PadHUD.swift`), separately from this overlay's layer dot.

- **Position.** `PadNotePosition` (NokcanduCore, `PadNotificationPreferences.swift`) holds the seven choices and their frame maths, stored in the `padHUDPosition` default (missing or unknown: bottom centre). One setting covers every note. The window path passes the screen's visible frame; the full-screen stream path passes the stream window's frame through `streamFrame`, which flips the same frame to points from the window's top left. Both clip the top to `screen.safeAreaInsets.top`, so "Top centre" sits below the notch. macOS's own full screen already keeps the stream window below the notch, so the clip only acts for a window covering the whole screen (the covering mode for notch-area resolutions). Before this change the stream path measured from the whole screen, which put the bottom-centre note one notch height lower than intended in macOS full screen on a notched Mac; it now sits 90 points above the picture's bottom. Margins: 90 points from the bottom (the original place), 24 from the top and sides. A note too large for the area is centred on it. Changing the setting moves a note that is showing and shows a sample one.
- **Layer colour.** Layer notes pass a `tint` to `HUDView`: the layer's own colour, else the layer palette's colour for its position (`LayerLightColour.marker`, shared with this overlay's layer dot). The colour is washed over the dark backing at 45% with a 2-point outline, so white text stays readable on light colours.
- **Per-profile layer notes.** `Profile.showLayerNote` (nil: as the profile underneath, else shown) is read through `PadProfiles.top`. Only layer notes check it; the light bar, rumble and every other note are unchanged. `DesktopPad` reads the profile in use; each extra Mac controller seat (`MacControllerSeats`) reads its own profile's flag and colours.
- **Per-profile gyro notes.** `Profile.showGyroNote` (same inheritance) gates only the "Gyro on/off" note from `DesktopPad`; calibration notes and "No gyro profile running" (a reply to a button press) stay. Mac controller seats show no gyro notes. Both toggles sit together in the profile's **Notifications** panel, opened by the bell button in the layer tool strip (`Part.notifications`, `ControllerProfileExtras.notificationsInspector`). It is not inside the Gyro or Rumble panels; it links to Rumble for the light and rumble feedback. Fresh install and migration: an unset flag means shown, so no saved profile changes. Undo: turn the toggle on, or remove `showGyroNote` from the profile JSON.
- **"Per-profile notification settings" switch** (Controller Settings › Gyro and notes; `padNotesPerProfile`, `PadNotificationPreferences.perProfile`). Off: every profile follows the global note switches and the profile's Notifications toggles are shown disabled with an explanation. On: each profile's own layer/gyro note switches apply (they can only hide, never force a note the global switches turned off). The notes were first put in the Rumble and then the Gyro panel, but users did not find them there and mixing layer notes with gyro settings was confusing, so they now have their own bell button (December 30, 2026). Migration: with the key unset, it counts as on only if a saved profile already has its own note switch, so earlier choices keep working. Undo: turn the switch off. Status: unit test passes; installed, not tried with a controller.

Verified: unit tests (`PadNotePositionTests`: every position, the notch, the stream flip, clamping, the stored setting, the colour fallback and the inherited, saved flag) and the build. Not yet verified: the installed app over a game and over a full-screen stream on a notched screen. Migration: none (new optional fields; old profiles and settings behave as before). Undo: choose Bottom centre and turn the profile's toggle back on, or install 0.17.1 (it ignores the new field and setting).
