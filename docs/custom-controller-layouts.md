# Custom controller layouts

A custom layout is a picture of a controller that Nokcandu does not draw itself. It consists of an image of the
controller and the position of each control on that image. The profile editor shows the layout in place of the
built-in picture, in both the compact and the schematic view (see [controller mapping views](controller-mapping-views.md)).
Clicking a control's region opens its settings in the same way as on the built-in pictures.

A layout is a JSON file with the extension `.nokcandu-layout`. It contains data only, never code, so it can be
written by hand or by an AI coding agent, checked, shared and replaced without rebuilding Nokcandu. GitHub issue 23
requested the feature.

- Format: this page, and the JSON Schema [`controller-layout.schema.json`](controller-layout.schema.json).
- Example: [`examples/example-controller.nokcandu-layout`](examples/example-controller.nokcandu-layout), an original
  drawing of a generic controller. It is also built into the app (**Add Example**).
- Implementation: `ControllerLayout` and `ControllerLayoutLibrary` (NokcanduCore, `ControllerLayouts.swift`);
  drawing, the store and the Settings section in `CustomControllerLayouts.swift`.

## Using layouts

**Settings › Controllers › Layouts** lists the imported layouts.

- **Import…** reads a file, lists anything that was left out or changed, and asks before saving. If a layout with the
  same `id` already exists, the import replaces it, and everything that uses it gets the new version.
- **Add Example** adds the built-in example.
- Each layout's **⋯** menu has **Replace…** (reads another file into this layout, keeping its id), **Export…** (saves
  a copy in Nokcandu's format, for example to share a corrected layout), **Restore Previous Version** (after an edit,
  see below), **Show in Finder** and **Delete…**. Before deleting, Nokcandu lists the profiles and controllers that use the layout. Those go back to
  the automatic picture, and their mappings do not change.
- Files that cannot be read are listed with the reason, and are otherwise ignored.
- Files are kept in `~/Library/Application Support/Nokcandu/Layouts/`, one `<id>.nokcandu-layout` file each.
  `assignments.json` in the same folder records which controllers use which layout.
- Replacing a layout (Import with the same id, **Replace…**, or dropping a file on the editor) shows the new picture
  at once: decoded images are reused only while the layout's image is unchanged. Saving also removes older files in
  the folder that carry the same id under another name (for example a copy added through **Open Folder**). When two
  such files are present, the `<id>.nokcandu-layout` file is the one used. Files with other ids are never touched.

**Which picture a profile shows:**

1. The profile's own choice: the **Labels** menu in the editor's header lists custom layouts below the built-in
   pictures. It is stored as `controllerLayout` in the profile, is not inherited through Builds On, and leaves the
   mappings unchanged. Choosing a built-in picture while the connected controller has a layout stores `builtin`.
2. Otherwise, the layout chosen for a connected controller: **Picture** on the controller's card in Settings ›
   Controllers, keyed by its USB vendor:product ID. A layout's `controllers` list sets this when the layout is imported,
   unless that controller already has a layout.
3. Otherwise, Nokcandu's built-in picture.

A layout that has been deleted counts as not chosen. A profile that chose it keeps the id, so importing the layout
again brings it back.

### Correcting a layout: Edit Layout

A profile whose picture is a custom layout shows **Edit Layout** above the picture. In this mode the picture is the
compact view with every region named by the control it reads, and the settings panel becomes **Edit Layout**:

- Click a region, then set **This is** to the control it really is. Choosing a control that another region already
  has swaps the two, so a Home and Capture placed the wrong way round take one change. Each region keeps its place,
  outline, name on the picture and panel order; only the control it reads changes.
- **Press It on the Controller**, then press the button the selected region is (a stick's click names the stick).
  This answers "which region is this button" without knowing Nokcandu's input names.
- **Name on the picture** (`label`, up to 12 characters), **Outline** (`shape`) and **Remove from the Picture**.
- Drag a region to move it, or the selected region's corner handle to resize it. Regions stay inside the image.
- **Add a Control** places a control that is not on the picture yet in its middle, at a usual size, to drag into place.
- The layout's **Name** and **Button names** (`buttonStyle`).
- **Undo** (also ⌘Z while editing) steps back through the changes. **Cancel** leaves without saving.

Nothing is written until **Save**. Save replaces `<id>.nokcandu-layout` in Nokcandu's own format (also for a file
imported from ControllerKeys), so every profile and controller using the layout gets the correction. The file it
replaces is kept as `Layouts/Previous/<id>.nokcandu-layout` (one version per layout, overwritten by the next edit).
**Restore Previous Version** in the layout's ⋯ menu puts it back and keeps the edited version in its place, so choosing
it again undoes the restore. Deleting a layout also deletes its kept version. Choosing another picture in **Labels**
while editing ends the edit without saving.

Before correcting swapped buttons, check that the layout is at fault and not the controller: open the **Test** strip,
press the button, and see which region lights. If the region named for that control lights, but sits on another button
of the picture, the layout is wrong and Edit Layout corrects it. If the press arrives as a different control (for
example Home read as Capture on every picture, including the built-in ones), the controller is read wrongly, which is
not a layout problem.

**Dropping a file** (`.nokcandu-layout` or `.json`) onto the editor's picture offers **Import and Use for This
Profile**, **Import** or **Cancel**. Other files dropped there are handled as a drop anywhere in the window.

**Export Controls…** on a controller's card saves a JSON list of that controller's controls with the names a layout
uses, its vendor:product ID and its button style. This is the controller information an AI agent needs alongside a
photo. It replaces the screenshot step proposed in the issue. The list contains the usual set for the controller's
kind, plus the extra buttons Nokcandu knows that kind has (touchpad, Share/Capture/Mute, paddles). Edit it if the
controller has fewer or more.

## Format (version 1)

```json
{
  "version": 1,
  "id": "my-arcade-pad",
  "name": "My arcade pad",
  "buttonStyle": "nintendo",
  "controllers": ["2DC8:6006"],
  "image": "<Base64 PNG, JPEG or SVG>",
  "controls": [
    { "input": "lt", "x": 0.31, "y": 0.19, "width": 0.13, "height": 0.07, "group": "leftShoulder", "label": "ZL" },
    { "input": "lb", "x": 0.17, "y": 0.21, "width": 0.12, "height": 0.06, "group": "leftShoulder",
      "panel": { "dx": -0.4, "dy": -0.02 } },
    { "input": "up", "x": 0.24, "y": 0.39, "width": 0.08, "height": 0.12, "group": "dpad",
      "panel": { "dx": -0.4, "dy": 0.12, "arrangement": "cross" } }
  ]
}
```

| Field | Required | Meaning |
| --- | --- | --- |
| `version` | yes | `1`. A file with a higher version is refused, with a request to update Nokcandu. |
| `id` | yes | Stable identifier. Importing a file with the same id replaces the layout. If it is missing, an id is derived from the name and a warning is shown. |
| `name` | yes | Shown in menus. |
| `buttonStyle` | no | `xbox` (default), `playstation` or `nintendo`: the button names written in the editor, whatever controller is connected. |
| `controllers` | no | USB vendor:product IDs in hex (`"2DC8:6006"`) that get this layout when it is imported. |
| `image` | yes | The picture as Base64: PNG, JPEG or SVG. A `data:image/...;base64,` prefix is allowed. |
| `aspect` | no | The image's width ÷ height. Read from the image when missing. |
| `controls` | yes | One entry per control (below). |

**A control:**

| Field | Required | Meaning |
| --- | --- | --- |
| `input` | yes | Which control (table below). |
| `x`, `y` | yes | The **top-left corner** of the control's box, as fractions (0–1) of the image's width and height. |
| `width`, `height` | yes | The box's size, as fractions of the image's width and height. |
| `shape` | no | `circle`, `rounded`, `pill` or `arm`: the outline of the clickable region. The default follows the input: circle for sticks and face buttons, rounded for bumpers, triggers and the touchpad, pill for small centre buttons, arm for D-pad directions. |
| `group` | no | Controls with the same group share one mapping panel in the schematic view, such as the four D-pad directions or a bumper with its trigger. |
| `panel` | no | Where the group's panel goes (set it on one control of the group). |
| `label` | no | The name shown for this control instead of the button style's, such as `"L2"` on a trigger. Up to 12 characters. |

**A panel:**

| Field | Meaning |
| --- | --- |
| `dx` | Negative: the left column. Positive: the right column. 0 or missing: the side the controls are on (controls in the middle alternate). Values are kept within −1…1. |
| `dy` | Moves the panel's middle up (negative) or down (positive) from the controls' middle, as a fraction of the image's height. |
| `arrangement` | `list` (default) or `cross`: the four D-pad directions, or the four face buttons, listed clockwise from the top (top, right, bottom, left). Since 0.17.1 beta 2 every panel is drawn as a list with the controls' names lined up on the controller's side, as on the built-in pictures; earlier versions drew `cross` as a cross, which shared one row between left and right and cut their mappings short. Files using `cross` need no change. |
| `order` | The group's rows in this order, as input names. The default is clockwise from the top for clusters, otherwise the order listed. |

The schematic view keeps its guarantees whatever the offsets: panels stay inside the picture, never overlap a control
or another panel, and lines never cross or run over another control. Panels are placed in columns at the picture's
sides. `dx` selects the column and `dy` sets the preferred height; panels move apart where they would touch. A
control whose line has no clear way out (a small button boxed in by others) shares the panel of its nearest
neighbour. Nokcandu decides this from the layout's structure alone, so the picture does not move between layers.

**Input names:**

| Input | Control |
| --- | --- |
| `lt`, `rt` | Left and right triggers (the full pull is listed with the trigger) |
| `lb`, `rb` | Left and right bumpers / shoulder buttons |
| `lstick`, `rstick` | Left and right sticks; the region covers moving and clicking the stick |
| `up`, `down`, `left`, `right` | D-pad directions |
| `a`, `b`, `x`, `y` | Face buttons, by the letter the controller reports. Nintendo-style controllers report the letter printed on the button: `a` is the right-hand button. |
| `back`, `start`, `guide` | View/Select/−/Create, Menu/Start/+/Options, Home/Guide/PS |
| `misc` | Share, Capture or Mute |
| `touchpad` | Touchpad (its click; zones in use are listed with it) |
| `paddle1` … `paddle4` | Back paddles: 1 right, 2 left, 3 right (second), 4 left (second) |

**Accepted from ControllerKeys:** `leftBumper`, `rightBumper`, `leftTrigger`, `rightTrigger`, `dpadUp`, `dpadDown`,
`dpadLeft`, `dpadRight`, `buttonA`…`buttonY`, `view`, `menu`, `xbox`, `share`, `leftThumbstick`, `rightThumbstick`
(and `…Button`), `touchpadButton`, `leftPaddle`/`rightPaddle`. Other common names are accepted as well (`l1`, `zl`,
`l3`, `select`, `options`, `home`, `capture`, `cross`, `circle`, `square`, `triangle`…). On import, these names are
converted to Nokcandu's and the file is saved in Nokcandu's form.

**What import does with problems.** A control is left out, with a note, if its input is unknown or cannot be placed
(a touch zone or stick direction belongs to a control already on the picture), if it appears twice, if it has no
size, or if it lies outside the image. Positions slightly outside 0–1 (up to 0.05) are moved inside. An unknown shape
or arrangement falls back to the default. The file is refused if it is not JSON, has no readable image, has no usable
control, or has a newer version.

## Instructions for AI coding agents

Give the agent:

1. A front-facing photo of the controller (or a clean drawing you made).
2. The controller's control list from **Settings › Controllers › (the controller) › Export Controls…**.
3. This page (or its URL) and the example file.

A prompt to paste into Claude Code, Codex or a similar agent:

```text
Make a Nokcandu controller layout file for the controller in <photo file>, following
docs/custom-controller-layouts.md (format version 1) and docs/controller-layout.schema.json.
docs/examples/example-controller.nokcandu-layout is a complete example.

- Controls to place: every entry in <exported controls file>, using its "input" names.
  Use its "controllers" and "buttonStyle" values.
- Image: crop the photo to the controller with a small margin, straighten it, and scale it to
  about 1000-1600 px wide. Save it as PNG (or trace a simple SVG drawing if asked), then embed
  it as Base64 in "image". Set "aspect" to width / height.
- For each control, measure its visible extent on the final image. x and y are the
  top-left corner of the box, and width and height its size, all as fractions (0-1) of the
  image width and height. Keep boxes tight around the visible button.
- shape: circle for round buttons and sticks, arm for D-pad directions, rounded for bumpers,
  triggers and the touchpad, pill for small oval buttons.
- Groups: put each bumper with its trigger ("leftShoulder", "rightShoulder"), the four D-pad
  directions in "dpad" with panel arrangement "cross", and the four face buttons in "face".
- Panels: on one control per group, set panel dx negative for the left column and positive for
  the right, and dy to place the panel's middle near its controls (fractions of image height).
- label: only where the printed name differs from the button style (e.g. "L2").
- Give the layout a stable "id" (lowercase, hyphens) and a readable "name".
- Write <name>.nokcandu-layout. Then check: every required field is present; each control's
  box lies inside 0-1; no two inputs repeat; the boxes, drawn on the image, cover the right
  buttons (render an overlay image of the boxes to confirm).
```

With a Nokcandu build at hand, the file can also be checked without importing it:
`NOKCANDU_CHECK_LAYOUTS=<file> Nokcandu --mapping-check <folder>` lists any import warnings, checks the schematic
rules at every width and saves the compact and schematic pictures (`file-<name>-…png`) to the folder. Several files
can be given, separated by `:`. A file that cannot be read fails the check.

Then import the file (drop it on the editor's picture, or use Settings › Controllers › Layouts › Import…). Check the
regions in both views. To fix a position, edit the numbers and use **Replace…**.

## Verification

- `swift test --filter ControllerLayoutTests`: reading Nokcandu and ControllerKeys files, warnings and refusals,
  image sizes (PNG, JPEG, SVG), groups and panel order, the library (import, replace, delete, users, unreadable files,
  safe file names), which layout a profile uses, the control list, the example file matching the built-in example,
  and panel offsets moving labels without breaking the schematic's rules.
- `Nokcandu --mapping-check <folder>` (run by `build-app.sh --test`) draws the example layout, and a variant with a
  touchpad, Share and back paddles in PlayStation style, at every compact and schematic width. The build fails if a
  schematic breaks a rule or the controller moves between layers.
- `NOKCANDU_CHECK_LAYOUTS=<file[:file…]>` adds layout files to the mapping check (see above).
- December 22, 2026: the ControllerKeys layout attached to the request (a small Nintendo-style pad, 15 controls with
  ControllerKeys input names, groups and panel offsets) imports with no warnings and passes the mapping check at
  every width. Its regions fit the drawn buttons in both views.
- December 22, 2026: both pass on a test Mac, and the example's pictures were reviewed. The schematic's fallback that
  merges a boxed-in control into its neighbour's panel was added after the variant failed at 564 and 640 pt (the Share
  button between Back, Start and the touchpad had no clear way out).
- December 23, 2026 (issue 23 follow-up, "Replace isn't working"): before the fix, the app kept each layout's
  decoded image by id, so after Replace the Settings thumbnail and the editor picture (and its proportions, when the
  file gives no `aspect`) stayed on the old image until Nokcandu restarted; deleting and importing again worked
  because Delete dropped the cached image. A second, rarer cause: an older copy with the same id under another file
  name could win over the saved file, because duplicates were resolved by layout name. Both are fixed in the shared
  store and library, so Import, Replace… and dropping on the editor all benefit. `testAReplacedImageIsDecodedAgain`
  and `testReplacingKeepsOnlyTheRevisedFile` cover them. The fix ships in 0.17.1 beta 1. Not yet confirmed by the reporter or by eye in the running app.
- December 24, 2026: a `cross` group was drawn as a cross whose left and right cells shared one row, so their
  mappings were cut short ("D-…"). Every panel is now a list (clockwise from the top for `cross`, names on the
  controller's side), as on the built-in pictures; the files are unchanged. Ships in 0.17.1 beta 2. The unit tests,
  the UI check and the mapping check pass, and `custom-example-schematic-*.png` were reviewed; not yet seen in the
  running app with the 8BitDo layout.
- December 24, 2026 (Edit Layout): the imported 8BitDo Micro layout placed `guide` (Home) on the ★ button and `misc`
  (Capture) on the ♥ button, the wrong way round for that controller; the layout file, not the controller reading, was
  at fault. `ControllerLayoutEditingTests` covers swapping, reassigning to a control not on the picture, presses,
  labels, outlines, boxes kept in the image, adding, removing (the group's panel passes on), parse round trips and
  the kept previous version (save, restore, restore again, delete). The mapping check draws Edit Layout on the
  example (`editor-edit-layout-1280.png`), reviewed by eye. Not yet checked in the running app: dragging, resizing and
  Press It on the Controller with a real controller.
- Not yet checked: a layout made by an AI agent from a real photo, dragging a file onto the editor in a running app,
  the Settings section and menus by eye, and Dark Mode over a photo.

## Not included

- Editing groups and panel offsets (`group`, `panel`) in the app: these stay as the file sets them. Regions added in
  Edit Layout have no group, so each has a panel of its own.
- Replacing the image in the app: use **Replace…** with a revised file.
- The 3D stream overlay keeps its built-in models.
- Layouts for the Steam Controllers' trackpads. A layout can place the sticks, buttons, triggers, paddles and a
  touchpad; the trackpads keep their settings in the panel but have no region of their own on a custom picture.
