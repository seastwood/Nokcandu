# Appearance (Light, Dark, System)

Nokcandu follows the Mac's Light or Dark appearance by default. Settings › General › Appearance can keep it in
Light or Dark regardless of the system setting.

## How it works

- The choice is stored as the string `appearance` in Nokcandu's defaults (`light` or `dark`). System removes the
  key. An unset or unknown value means System (`AppAppearanceChoice.saved`, in NokcanduCore).
- `AppAppearance.apply` (Sources/Nokcandu/AppAppearance.swift) sets `NSApp.appearance` (`nil`, `.aqua` or
  `.darkAqua`) at launch and when the choice changes, so every window, sheet, menu and popover follows it without
  a restart.
- App surfaces use system and semantic colours (`.primary`, `.secondary`, `windowBackgroundColor`,
  `separatorColor`), so they adapt on their own. Layer colours are adjusted for the appearance they are drawn in
  (`layerInk`, `layerStroke`, see [Controller mapping views](controller-mapping-views.md)).

## Dark on purpose

These surfaces set their own colours and stay dark in every choice, because they sit over a game or a stream:

- the stream window: its title bar, connecting and error card and stats (`StreamWindow.swift`: the window's
  `appearance` is `.darkAqua`, and the stats block also forces a `.dark` colour scheme);
- the controller overlay (SceneKit materials, its move frame in `ControllerOverlay.swift`) and on-screen notes,
  layer and gyro notes, on-screen menus and the on-screen keyboard (`PadHUD.swift`, `PadOverlays.swift`,
  `DeviceOverlays.swift`: explicit black fills with white text).

Exception: the Routines status bar (`Routines.swift`) uses `.regularMaterial` and follows the choice, as it did
before with the Mac's setting.

The small unlit labels on the controller pictures (stick directions and touchpad regions in `ControllerPicture`
and `TouchpadFace`) sat on translucent black. In Light their text (`layerText`, darkened for a light window) was
dark on mid grey, roughly 1.5:1. They now use `Color.unlitLabelChip`: translucent black in Dark, translucent
white in Light.

## Verification

- Before this setting, Nokcandu followed the Mac's appearance; only the mapping check and the stream stats
  forced one. An audit of hard-coded
  `.white`, `.black` and `Color(white:)` uses outside the dark surfaces above found shadows, chips on coloured
  fills and the photo-layout editor's handles, all readable in both appearances. One stroke was white only (the
  Routines status capsule) and now uses `separatorColor`. The Controller Input Test area set its layer colours
  once; it now resolves them again when the appearance changes.
- The choice is applied in `applicationWillFinishLaunching`, before SwiftUI shows the main window.
- `Nokcandu --mapping-check` draws the editor in Light (the default for its pictures) and the layer-colour cases
  in both appearances; its geometry rules don't depend on the appearance. Pictures at 564 and 682 pt and the
  white-layer editor in Light were checked by eye.
- Unit tests: `AppAppearanceTests` (unset and unknown values mean System).

## Fresh installs, existing installs and Undo

Nothing is migrated: an existing install has no `appearance` key and keeps following the system, as before.
Undo: choose System, or `defaults delete <Nokcandu's bundle ID> appearance`.

## Not covered

- The Nokcandu-Launcher app has no setting of its own; it follows the system.
- The UI check (`--ui-check`) checks layout only, in the appearance the check runs in.
