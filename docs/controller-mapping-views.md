# Controller profile editor: compact and schematic views

The controller picture in the profile editor has two views, chosen with the picture/list toggle beside **Labels**
in the editor's toolbar (saved for every profile as `controllerPictureStyle`). GitHub issue 20 asked for the
second one.

- **Schematic** (the default from December 30, 2026): the controller with every mapping in a column on either side,
  each joined to its control by a line, in the style of a wiring diagram.
- **Compact** (the previous default): each mapping written right beside its control.

**Default view** (December 30, 2026). `ControllerProfileEditor.pictureStyle` now defaults to Schematic
(`@AppStorage("controllerPictureStyle")`). Only an unset key takes the default: a choice already saved (Compact or
Schematic) is kept, so no existing user is switched. A fresh install, and an update from a version that never saved
the choice, opens in Schematic. The mapping check's whole-editor captures use the stored value, so they follow the
new default unless the launch argument is given.

**Narrow editor: the schematic keeps a 700 pt picture (resolved December 30, 2026).** The schematic draws cleanly
only from 564 pt: below that, the controller body is too small for the lines to the middle buttons to find a clear
way across it (at 540 pt the PlayStation Guide line ran over other controls and met the right stick's line; at 522 pt
Xbox and Nintendo failed too; measured with the mapping check at 400–540 pt). Until this change the picture pane kept
540 pt under floating settings, so the schematic was drawn at 522 pt in any editor narrower than about 920–1,020 pt
with the settings open. Now the pane's minimum depends on the view (`ControllerProfileEditor.pictureMinimum`):
**700 pt for the schematic** (`schematicPictureMinimum`), 540 pt for the compact picture and Edit Layout. The
settings therefore start floating sooner, and while they float they may cover the schematic's right-hand labels;
closing them (×, Esc or a click beside the controller) shows the whole picture. An editor opening too narrow
for the settings beside even the compact picture still starts with the picture alone, as before; the wider
schematic minimum doesn't hide them, so the default 1,100 pt Controller Profile window still opens with the settings
showing (floating). Only in an editor too narrow even for
that, when the schematic would be drawn below `narrowestSchematic` (564 pt), is the compact picture shown instead; the
saved view choice is not changed and the schematic returns when the editor is wider. The mapping check now tests the
schematic at its width under floating settings (682 pt, the pane less the scroll bar's room) as well as at 564 pt.
Rerouting the PlayStation Guide line at 540 pt was considered and not needed, since the schematic is no longer drawn
that narrow. Scope: every profile and controller; no settings or profiles are rewritten. Undo: set
`schematicPictureMinimum` back to 540 and remove the `narrowestSchematic` fallback in `ControllerProfileEditor`.

In both, clicking a control *or its mapping* selects it, and its settings open in the editor's settings panel
exactly as before. Neither view replaces the settings.

**One settings panel, docked or floating** (December 18, 2026). The **Mapping Settings** panel sits at the editor's
right edge, 34% of the editor's width (380–480 pt) until its edge is dragged (340–720 pt, saved as
`mappingInspectorWidth`; double-click for the automatic width). While the picture pane beside it keeps at least
`pictureMinimum` (540 pt; 700 pt for the schematic since December 30, see above), it is docked, with a divider
between them. With less room it floats over the picture in the same place at the same width, with a shadow, and the
picture keeps that minimum width underneath instead of shrinking.
Resizing the window moves between the two continuously; nothing jumps or reflows. ×, ⌥⌘I or the toolbar's sidebar
button hide it (Esc and a click on the picture's empty space or the controller's body too, while it floats), and
clicking a control or mapping brings it back (`mappingInspectorHidden`, remembered). An editor that opens too narrow
for both starts with the picture alone, without changing the remembered choice, and shows the panel again once the
window is wide enough. Until December 18 the editor switched at 880 pt between a docked column and a separate
slide-over panel (its own width, `mappingPanelWidth`, now unused) that started closed: the picture jumped from about
500 pt to the full width at the switch and the settings disappeared.

**Picture size limits.** The compact picture is drawn up to `widestCompact` (600 pt) and the schematic's controller
up to `MappingSchematicView.widestPicture` (580 pt), centred beyond that; the schematic's columns use the rest, up to
`widestSchematic` (1,100 pt). The controls follow the body's size: below a 420 pt body they shrink with it (to 62%),
and above it they grow at half the body's rate, up to 125% (`ControllerPicture.frame`, `maxScale`). Until December 18
they stopped growing at 100%, so a 1,100 pt schematic or a 760 pt compact picture showed a very large body with
small buttons. Fully proportional growth was tried and rejected: it left the compact view's captions (a fixed,
readable size) no room at 524 pt (the mapping check failed on Nintendo's Y).

**The controller stays put across layers.** The schematic's controller size and place, and the canvas's height,
come from the pane's width and the controller's controls alone, never from a layer's mappings
(`MappingSchematicView.plan`). They are chosen in a first pass over the controller's *structure*: every group at
its tallest (the PlayStation touchpad with all four zones' touch and click), columns of a fixed width (up to
130 pt), and the largest controller up to 580 pt that draws cleanly. The layer's own columns are then laid out
around that fixed controller, as wide as its rows need (96 to 200 pt, cut short with the whole text in the
tooltip); if that isn't clean, they narrow, down to the structure's width, which always fits. The middle buttons
(Back, Start, Guide, Mute) take sides by the same fixed row counts, so a layer mapping more touch zones can't send
them to the other column.

Earlier versions sized the controller from the layer's mappings in two ways that moved it: columns sized to the
longest mapping (until December 17), and then a fallback that shrank the controller when a layer's longer mappings
left no clean drawing (until December 18). Rows that came and went above the picture moved it too:

- a layer's own routing row (only for layers other than the base) is now the **Routing** button
  (`arrow.triangle.branch`) in the layer tools, tinted when the layer routes differently from the profile; with
  "Choose for each control", the selected control's routing is at the top of its settings instead of above the
  picture;
- the "No way out of …" warning (a layer turned on with a toggle and no way back) is below the picture, because it
  appears and disappears as mappings are edited;
- the layer tabs are always as wide as their semibold (selected) name, so selecting a layer can't change the bar's
  width and wrap the layer tools onto a second row.

The compact view's picture is a fixed size for its width (only the captions move).

**Header.** The profile page's title, where the profile is used, its actions and the editor's controls form one band
(`HeaderBand`: `Color.primary` at 5.5%, a divider and a 6 pt shadow) of two lines at any width: the title with a
one-line "Used by …" under it (the full sentence is its tooltip) and the actions beside it; then undo, Labels, the
view toggle, Show, Builds On and the settings button. Narrower, the actions become Use Everywhere, Use on the Mac and
a ⋯ menu, then a **Use** menu and ⋯; Labels and Show fold into one menu (its title is the label style), then Builds
On joins it. Nothing is removed. Until December 18 the page's actions were a separate row above the title, and on a
narrow window the header took five lines.

**Scroll bar.** The picture's content is narrower than its pane by the scroll bar's room and left-aligned. With
always-shown scroll bars (System Settings → Appearance, or a mouse connected), the scroll bar takes 15 pt from the
scroll view; content as wide as the pane overflowed it, shifting the picture left and pushing half the scroll bar
under the settings, where it looked cut off. The scroll bar also starts below the header's shadow.

Above the picture: a folded **Input & Routing** section (controller input, emulated controller, routing, local
co-op) whose title reads what they are set to; the layer tabs as a segmented bar with each layer's colour as a dot;
and the layer tools as icons beside them (colour, layer map, add layer, the layer menu with Import Layer, the
layer's Routing, Quick Setup, Add Device). Below it, the live **Test** strip stays in view and folds to one line.

**Custom layouts** (GitHub issue 23): a profile or controller can use a picture of its own, an image with each
control's region over it, in both views. Regions follow the same colour rules as the built-in controls, panel offsets
place the schematic's labels, and the mapping check draws the example layout too. See
[custom controller layouts](custom-controller-layouts.md).

## Labels (both views)

`PadEditorLabel` (NokcanduCore) writes a mapping short enough to read in full:

- Modifiers are their Mac symbols with their side, as on the keyboard: `L⌘+L⌥+E`, `L⌃+L⇧+Esc`, `R⌘+Tab`.
  A key combination is always written in full, however many modifiers it has; anything else shows its first two
  outputs and how many more (`Gyro + LT +1`).
- Arrows are arrows, and Return, Tab, Delete, Forward Delete, Caps Lock and Enter use their symbols; keypad keys
  read `Num 5`. Every other key keeps its name.
- The overlay's button caps keep using `PadLabel`, which drops the side to fit a cap.

The small centre buttons show what is printed on them rather than a letter (SF Symbols, never a maker's logo):
View's two windows, Menu's and Options' three lines, Share/Create's arrow, Nintendo's − + Home and Capture, and
Mute's microphone. They are drawn slightly smaller, as on the controllers, which also stops DualShock/DualSense
Create and Options from overlapping the touchpad.

## Compact view: captions

`CompactCaptions` (NokcanduCore) places every caption. Each tries its places in order, widest first (64 pt down to
30 pt, the text shrinking to fit): below, above, then outward; D-pad and face-button captions go outward from their
cluster first and never towards its middle, where they would read as a neighbour's. A caption is never drawn over
a control or another caption. A bounded search moves earlier captions when a later one has no room. A caption
that still has no free place is left out; its mapping stays in the control's tooltip. At the editor's usual
compact width (524 pt) every caption of every family fits. Below that, a single face button can be left out
(Nintendo Y at 420–470 pt, the original Steam Controller's Y at 420 pt).

## Schematic view: routing

`MappingSchematic` (NokcanduCore) lays it out; `MappingSchematicView` draws it.

- Controls are grouped (triggers with their full pull, sticks with their click, the D-pad, the face buttons,
  each paddle pair, trackpads, the touchpad with each zone the profile uses). Each group is one label, on the side
  its controls are on. Centre buttons alternate sides from top to bottom, so the columns stay balanced.
- Each line leaves its control straight out, or with one 45° step round what is in its way (PCB style), then runs
  to the picture's edge. Beside the controller it keeps to its own track, turning at 45°, so lines never cross:
  lines that go down turn in order from the lowest, those that go up from the highest.
- Sticks and buttons are treated as circles/capsules, so lines can pass their corners. A line counts from where it
  leaves its control's rim, where it is drawn from.
- Lines are routed outermost first; a line that finds no way is routed first in the next try (up to four).
- Columns are as wide as their widest row needs, the same on both sides for symmetry. When that leaves no clean
  drawing at a narrow width, narrower columns are tried (long mappings cut short, shown whole in the tooltip).
- Mirror-image controls get mirror-image lines (`MappingViewTests.testMirrorImageControlsGetMirrorImageLines`).

`MappingSchematic.problems` checks every drawing: labels inside the picture and off every control and each other;
lines only straight, 45° or 90°, never over another control, never within 2 pt of another line, never through a
label.

## Verification

- `swift test --filter MappingViewTests`: labels, caption fitting (no overlap; left out rather than drawn over
  something), schematic rules and mirror symmetry.
- `Nokcandu --mapping-check <folder>` (run by `build-app.sh --test`, pictures in `build/mapping-check`): draws
  compact (420, 470, 524, 560 and 600 pt) and schematic (564, 640, 682, 740, 824, 960 and 1,100 pt; 682 pt is its width under floating settings) pictures for Xbox, Nintendo, PlayStation
  and both Steam Controllers with long mappings on every control, and fails the build if a schematic breaks a rule
  or a compact caption is left out at 524 pt. It also draws the whole editor at 1280, 860 and 1600 pt, at 1280 × 560 pt so the picture scrolls (run with `-AppleShowScrollBars Always` to see an always-shown scroll bar), and at 760 and 520 pt with the settings floating; it fails if the schematic's controller or canvas moves or changes size between layers at any width (long mappings, short ones, none, and every touch zone mapped);
  add `-controllerPictureStyle schematic` (a launch argument, nothing is saved) to see the schematic there (at
  520 pt the editor is too narrow for it and shows the compact picture; see "Narrow editor" above).
- Verified on a test Mac (December 17, 2026): every check passes, and the pictures were reviewed for every family.
- December 18, 2026 (layout rework above): `build-app.sh --test` passes (1,241 tests, UI check, mapping check with
  the new layer-stability rule), and the editor renders at 1280, 860, 760, 520 and 1280 × 560 pt were reviewed,
  including an always-shown scroll bar. Not yet checked on screen: live window resizing across the dock/float point,
  the panel's slide and shadow animation, and the narrow header's menus.
  Not yet reviewed in dark mode or with a real profile on a live controller.
- December 18, 2026 (controller fixed across layers): `build-app.sh --test` passes (1,241 tests, UI check, mapping
  check with the four-layer comparison on every family and width), and the PlayStation 740 pt schematic was reviewed.
  Not yet checked on screen by switching layers in a real profile, and the old code was not re-run against the
  stricter check.

## Layer colours stay readable (both views)

A layer's colour can be anything, because it is also the controller's light. Drawn as set, a black layer hid the
mapping captions, chips, outlines and layer tabs in Dark Mode, and white or yellow did the same in Light Mode.
`LayerInk.readable` (NokcanduCore) keeps the colour's hue and saturation. It changes only the lightness, and only
until the colour reaches a 3.5:1 contrast ratio against the editor background (#282828 dark, #ECECEC light). The
editor's `layerColor(_:)` returns that as an appearance-following colour, so switching appearance updates it. The
default palette is unchanged in Dark Mode. In Light Mode, the light palette colours (green, yellow, cyan, orange) draw
darker. A pressed chip filled with the layer colour gets black or white text, whichever reads better
(`Color.inkOnFill`). The colour picker, the saved profile, the controller's light and the in-game overlay all use the
colour as set.

- `swift test --filter LayerInkTests`: black/white/palette/dark-hue cases and a sweep of colours in both appearances.
- The mapping check also draws `layer-000000-dark-*`, `layer-FFFFFF-light-*` and `editor-layer-*` pictures. These
  were reviewed on a test Mac (December 17, 2026): a black layer reads as grey in Dark Mode, and a white layer as
  grey in Light Mode.

### Shapes keep the chosen colour; text is readable (December 18, 2026)

This supersedes the first version above, which drew everything in the readable colour, so a black layer looked grey.
Now only text (mapping captions, schematic mapping text, the assign bar's prompt, the routing icon) uses the readable
colour (`Color.layerText`). Shapes use the colour as chosen: pressed and mapped chip fills, selection outlines, the
schematic's selected leader line and label box, change dots, layer dots and the layer map's arcs. Where the chosen
colour alone doesn't reach 3.5:1 against the background, a shape gets a thin edge in the readable colour
(`LayerInk.edge`, `Color.layerEdge`, `Shape.layerStroke`). So a black layer in Dark Mode draws black outlines and
black buttons with a grey rim, and its text stays grey; colours that already stand out get no edge. Mapped chips
also get that rim (`ControllerPicture.spot`), because a black fill on a dark controller alone barely separates mapped
from unmapped buttons. `ControllerProfileEditor.layerColor(_:)` is now the colour as set (`storedLayerColor` is gone).

- `LayerInkTests.testEdgeOnlyWhereTheColourWouldNotShow`: black gets an edge in Dark Mode and none in Light Mode;
  white and yellow get one in Light Mode; the default palette needs none in Dark Mode.
- Mapping check pictures `layer-000000-dark-*` and `layer-FFFFFF-light-*` reviewed in rendered form (black outlines
  and leader with a grey edge, grey text). Not yet checked by eye in the running app.
- Known: the selected schematic row's name chip is filled with the layer colour at 35%, which for white in Light Mode
  is barely different from the label box. The row itself is marked by the box outline.

### Inherited mappings keep the base layer's colour (December 18, 2026)

Requested in GitHub issue 20: in a layer other than Base, every mapping was drawn in that layer's colour, so it
wasn't clear which buttons the layer sets and which it inherits. Now a mapping is drawn in the colour of the layer it
comes from:

- Set in the layer being edited (here or in the same-named layer of a profile underneath): the layer's colour, and
  the change dot where this profile's layer sets it.
- Inherited from the base layer: Base's colour (`ControllerPicture.inheritedTint`, `stickInheritedTint`; worked out
  with the bindings in `ControllerProfileEditor.resolvedBindings`, `fromBase`, and `stickInheritedFromBase`).
- A button that switches layer still shows the colour of the layer it switches to.

So that the layer being edited stays obvious when most of the picture is in Base's colour, everything that belongs
to editing stays in the edited layer's colour: selection outlines (chips, sticks, Steam Controller 2026 buttons), the
schematic's selected leader line and label box, the change dots and the assign bar. The selected layer tab is
underlined in its colour (an overlay, so no tab changes width). Below the picture, a key reads "Set in *layer* n ·
Inherited from Base n" in the two colours; it is below the picture so switching layers never moves the controller.

The issue thread also asked for always-white mapping text; that was not adopted, because coloured text is what shows
layers and routing at a glance (see the readability section above).

- `build-app.sh --test`: unit tests, UI check and mapping check pass; the mapping check's pictures now include an
  inherited colour (everything except A, RB, LB and the right stick drawn in the default Base blue).
- Not yet checked by eye in the running app with a real multi-layer profile.
- Undo: revert the change; it saves nothing and changes no profile.

### Trackpad and touchpad faces follow the same colours (December 22)

The zone labels and dots drawn on Steam Controller trackpads (`SteamPadFace`, `SteamPadZoneLines`) and on a
PlayStation touchpad worked as a trackpad (`TouchpadFace`) were always orange, and their direction labels, edge band
and dial were in the system accent colour. Orange could be mistaken for a layer colour. They now take a per-input
`color` (the picture's `mappingTint`), so each zone, direction and edge is drawn like any other mapping: text in
`.layerText`, a held zone filled with its colour with `inkOnFill` text, inherited zones in Base's colour. Zone
dividers, the edge band's inner line and the dial ring are neutral (`Color.primary` at low opacity), like the pad's
axes, since they show the pad's shape rather than a mapping.

- `build-app.sh --test`: unit tests, UI check and mapping check pass. The mapping check does not set trackpad
  zones, so its pictures do not show this; not yet checked by eye in the running app.
- Nothing saved changes. Undo: revert the change.

## Test timeline (GitHub issue 24, December 23, 2026)

The live **Test** strip below the picture used to show only what the game was getting at that moment, so a quick
press, tap or combo flashed past. Below the live readout, a two-lane timeline now keeps the last few seconds:
**Pressed** (controller inputs: buttons, triggers, touch zones and taps, a stick pushed over, the gyro turned
faster than 30 °/s, a touched touchpad or Steam Controller trackpad, and other devices' buttons and moving axes,
named with the device) and **Game gets** (keys, mouse buttons, scrolling, controller outputs, typed text, radial menus, mouse
movement). The newest entry is on the left; entries slide right and fade out over about four seconds.

- `PadTestTimeline` (NokcanduCore) keeps the events: newest first, at most 40, each dropped 4 s after it was last
  seen. Continuous inputs (mouse movement, a stick, a device axis) are recorded as *combined*: while they keep
  arriving within 0.3 s they extend one entry instead of adding hundreds a second. `layout` places one lane's labels
  at their time's position, pushing an older one right just enough not to overlap a newer one, and leaves out what
  no longer fits.
- An entry that is still going moves to the front each time it is extended, so the list stays ordered by when
  each entry was last seen: a held movement stays at the left edge, and the limit never drops it first.
- `PadTester` feeds it: inputs from new members of `pressed`, from every report's stick positions (not only
  changes, so a stick held still at the rim stays), the gyro speed, touches and device inputs;
  outputs from the first press of each output in `out()` (which `flash()` and stick/trigger outputs go through),
  `move()` and radial menus opening. It is a separate `PadTestTimelineModel`, not a published property of the
  tester, and it publishes at most 30 times a second, so the editor (which deliberately does not observe the
  tester, because redraws close open menus) is not redrawn. The view animates only while events remain.
- The engine does not report which input caused which output, so the lanes line up by time only; no arrows are
  drawn. The folded summary (`PadTestSummary`) is unchanged.
- The separate Controller Input Test window is unchanged.

Verification: `swift test --filter PadTestTimelineTests` (order, ageing out, cap, combined movement, layout without
overlap); the mapping check saves `test-timeline-*.png` (420 and 640 pt, light and dark) with a sample sequence,
reviewed by eye. Not yet checked in the running app with a controller.

## Fresh install, migration and Undo

Nothing saved changes. The view defaults to Compact (superseded December 30, 2026: now Schematic, see Default view
above); existing profiles, hints and the Labels/Show choices are untouched. Undo: choose Compact again, or revert the change. Layer colour readability saves nothing: it only changes how colours are drawn in the editor, so
reverting the change restores the old drawing. The layout
preferences (`mappingInspectorWidth`, `mappingInspectorHidden`, `mappingTestFolded`, `mappingProfileSettingsShown`) start
at their defaults on a fresh install and an update: automatic width, settings shown, test open, Input & Routing folded.
The test timeline saves nothing and has no setting; folding the test hides it with the rest. Undo: revert the change.
