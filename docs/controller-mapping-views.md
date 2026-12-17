# Controller profile editor: compact and schematic views

The controller picture in the profile editor has two views, chosen with the picture/list toggle beside **Labels**
in the editor's toolbar (saved for every profile as `controllerPictureStyle`). GitHub issue 20 asked for the
second one.

- **Compact** (the default and the previous view): each mapping written right beside its control.
- **Schematic**: the controller with every mapping in a column on either side, each joined to its control by a
  line, in the style of a wiring diagram.

In both, clicking a control *or its mapping* selects it, and its settings open in the editor's settings pane
exactly as before. Neither view replaces or hides that pane: on a wide window the schematic picture pane may grow
to 860 pt (compact: 560), but never at the settings' expense; on a narrow window the picture sits above the settings.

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
  compact (420, 470 and 524 pt) and schematic (564, 640, 740 and 824 pt) pictures for Xbox, Nintendo, PlayStation
  and both Steam Controllers with long mappings on every control, and fails the build if a schematic breaks a rule
  or a compact caption is left out at 524 pt. It also draws the whole editor at 1280 and 860 pt;
  add `-controllerPictureStyle schematic` (a launch argument, nothing is saved) to see the schematic there.
- Verified on a test Mac (December 17, 2026): every check passes, and the pictures were reviewed for every family.
  Not yet reviewed in dark mode or with a real profile on a live controller.

## Fresh install, migration and Undo

Nothing saved changes. The view defaults to Compact; existing profiles, hints and the Labels/Show choices are
untouched. Undo: choose Compact again, or revert the change.
