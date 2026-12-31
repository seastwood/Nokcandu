# Engineering learnings

## Profile editor: one settings panel that docks or floats, picture size limits, a controller that stays put, a two-line header, a whole scroll bar (December 18)

Scope: the controller profile editor (Controls tab page and the game sheet), both mapping views, every family.
Shared layout code only; no profile data changes.
Reports: (1) the picture's scroll bar looked cut off; (2) going from docked settings to the narrow slide-over was
abrupt (the picture shrank to about 500 pt, then jumped to the full width while the settings vanished), and a very
large picture had small controls; (3) the header took five lines on a narrow window; (4) switching layers moved or
resized the controller.
Causes (verified in offscreen renders, `-AppleShowScrollBars Always`):
- (1) The scroll content was exactly the pane's width. An always-shown scroll bar takes 15 pt out of the scroll
  view, so the content overflowed: the picture shifted left (its left edge clipped) and half the scroll bar went
  under the settings column. The overlay scroll bars used in the mapping check's earlier renders hid this.
- (2) Two separate layouts switched at 880 pt, and the slide-over started closed. The controls' scale stopped at
  100% while the body grew to 760/1,100 pt.
- (4) The schematic sized its columns to the longest mapping in the layer shown, and the picture took the rest. Rows
  above the picture came and went with the layer (a layer's routing row) and the selection (per-control routing rows).
  The PlayStation touchpad column's height also changed with the zones a layer maps.
Changes: one panel at the right edge, docked while the picture keeps `pictureMinimum` (540 pt), floating with a
shadow below that (same place, same width; the picture keeps 540 pt underneath); one width preference
(`mappingInspectorWidth`) and one hidden preference (`mappingInspectorHidden`), with a per-editor override so an
editor opening too narrow starts with the picture alone. The compact picture is capped at 600 pt, the schematic's
controller at 580 pt; controls grow at half the body's rate above a 420 pt body, to 125%. The schematic's controller
size comes from the width alone (fallback search only when no clean drawing fits). Layer routing is a toolbar button
in the layer tools; per-control routing is at the top of the control's settings. The page's actions moved into the
editor's header with three sizes (`ControllerProfileEditor.PageHeader`); Labels, Show and Builds On fold into a menu
when narrow. Scroll content is narrower than the pane by the scroll bar's room and left-aligned; the scroll bar
starts below the header's shadow. (Superseded on December 30, 2026: the schematic's minimum is 700 pt; see
"the schematic keeps a 700 pt picture" below.)
Unsuccessful comparison: controls fully proportional to the body (scale = body / 420 up to 1.32) failed the mapping
check (Nintendo compact at 524 pt: no room for Y's caption), because captions keep a fixed readable size.
Evidence: `build-app.sh --test`: 1,241 tests, UI check and mapping check pass. The mapping check now fails if the
schematic's controller moves or resizes between two layers' mappings (it caught the touchpad column), and draws
`editor-1280-scrolling.png`. Renders at 1280, 860, 760, 520 pt were reviewed.
Fresh install and migration: none needed. `mappingPanelWidth` is no longer read; older builds still read it.
Undo: revert the change.
Status: not yet checked on screen (live resize across 540 pt + panel width, the animation, the narrow header menus).

## Profile editor: the narrow-window settings panel loses its stray line, resizes, and closes on a click beside it (December 17)

Superseded December 18 (entry above): the separate panel and `mappingPanelWidth` are gone; the Divider lesson stands.

Scope: the controller profile editor below 880 pt (Controls tab and its window), both mapping views, every family.
Report: the slide-over settings panel showed a horizontal line across its middle, could not be resized, and only
closed with × or Esc.
Cause (verified): the panel's left edge was `.overlay(alignment: .leading) { Divider() }`. A `Divider` outside an
HStack/VStack is horizontal, so it drew a full-width line through the panel's vertical centre instead of an edge. This
is the "faint line across the panel's form" noted below, which was wrongly put down to the offscreen renderer.
Change: the panel's left edge is now a `PaneSplitHandle` inside an HStack (a real vertical edge, drag to resize,
double-click for the automatic width). The width is saved as `mappingPanelWidth` (`panelWidth`: 300 pt up to the editor
width minus 48 pt, so some picture always stays visible beside it), separate from the wide window's
`mappingInspectorWidth`. Clicking the picture's empty space or the drawn controller body closes the panel
(`closeSettingsPanel`, a tap on the picture row and on the scroll content's background); controls and mappings are
buttons and still take their own clicks, so they select and keep it open.
Evidence: build, 1,241 tests, UI check and mapping check pass; `editor-760-settings-panel.png` no longer shows the line.
Not yet checked by eye: drag cursor at the panel edge, and closing by clicking beside the controller.
No migration (new preference starts at automatic). Undo: revert the change; older builds ignore `mappingPanelWidth`.

## Profile editor: settings slide over the picture on a narrow window; split, layer bar, tools and test reworked (December 17)

Partly superseded December 18 (entry above): no 880 pt switch, and routing rows no longer sit above the picture.

Scope: the controller profile editor (Controls tab and its window), both mapping views, every controller family.
Report: on a narrow window the picture and its settings were stacked as two short scrolling panes, one above the other.
Change: below `sideBySideMinimum` (880 pt) the picture takes the whole editor and the settings are a panel that
slides over it from the right (`settingsPanel`): it opens when a control or mapping is clicked (`revealingSelection`,
so clicking the already-selected control opens it too), and closes with its × button or Esc. Pressing controller
buttons (the live test, Assign by pressing) never opens it. On a wide window the settings stay a column beside the
picture; the toolbar's sidebar button (⌥⌘I) hides or shows it in both layouts (`mappingInspectorHidden`, remembered on a
wide window; a click on a control shows it again). Also:
- The divider between picture and settings is draggable (`PaneSplitHandle`); the width is saved as
  `mappingInspectorWidth` (340–720 pt, always leaving the picture 480 pt), and a double-click returns to the automatic
  34% width.
- Layer tabs are a segmented bar sized to their names, each with its colour as a dot, the selected one raised; the
  full-width tinted bar is gone.
- The layer tools (colour, layer map, add, the layer menu with Import Layer, Quick Setup, Add Device) are icon buttons in
  one strip beside the tabs, below them when there's no room (`ViewThatFits`). Device chips show only once the
  profile has a device or headphones.
- Controller input, Emulated controller, Routing and Local co-op sit in a folded "Input & Routing" section whose title
  reads what they're set to (`mappingProfileSettingsShown`, folded by default), so the picture starts near the top.
  Per-control routing rows ("Choose for each control") stay visible outside it.
- The live test is a strip pinned below the picture pane, folding to one line that still names the controller and
  what the game is getting (`mappingTestFolded`, `PadTestSummary`). `tester.family` is now also set by the editor,
  because the test view isn't there while folded.
Evidence: build, 1,239 tests, UI check and mapping check pass; the mapping check draws the narrow editor with the
panel open (`editor-760-settings-panel.png`), and the pictures were reviewed. Offscreen drawing showed a faint line
across the panel; superseded: it was a horizontal `Divider` in the panel's edge overlay (see the entry above). No migration: the new preferences start at their defaults and no
profile data changes. Undo: revert the change (the four preference keys are ignored by older builds).
Status: not yet checked by eye in the running app (drag cursor, slide animation, Esc).

## Profile editor: the picture takes the spare width, and the panes lose their box (December 17)

Partly superseded December 18 (entry above): the picture is now capped at 600 pt (compact) / 580 pt (schematic controller).

Scope: the controller profile editor (Controls tab and its window), both mapping views, every controller family.
Report: on a wide window there was unused room to the right of the mapping picture, and the picture's rounded box
looked odd. It ended above the window's bottom edge, with its scroll bar inside the corner. Cause: the picture pane
was capped at 560 pt (compact) or 860 pt (schematic), and the settings form took all the remaining width.
Change: `ControllerProfileEditor.inspectorWidth` gives the settings 34% of the width, kept between 380 and 480 pt,
and the picture pane gets the rest. The picture is drawn up to `widestCompact` (760) or `widestSchematic` (1,100)
and centred beyond that. The source rows above it keep their menus within 560 pt. The picture pane has no rounded
box: the embedded editor's panes run to the window's right and bottom edges, separated by a `Divider`. Evidence: the
mapping check now covers compact at 640 and 760 pt and the schematic at 960 and 1,100 pt for every family (all pass),
and draws the whole editor at 1600 pt. The rendered pictures were reviewed. No migration: nothing saved changes.
Undo: revert the change. Status: not yet checked by eye in the running app.

## The sidebar can be narrower; its tabs show icons only when names don't fit (December 17)

Scope: the main window's sidebar (Controls, Streams and Games tabs and their lists and footers), every feature set.
Before: the sidebar's minimum width was 236 pt, set by the space the tab names needed. Change: the minimum is 170 pt
(`navigationSplitViewColumnWidth` in `LibraryView`). The tabs are `SidebarTabControl`, an `NSSegmentedControl` that shows
each tab's icon and name while the widest name fits its equal share of the control, and icons only below that. Names
stay as tooltips and VoiceOver descriptions. `SidebarTabs.sizeThatFits` takes the width SwiftUI offers, so the sidebar's
width decides. Footer labels (`AlignedIconLabelStyle`) are one line and end in "…" when narrow. AppKit's own width
with names pads every segment generously (about 290 pt for three tabs, more than the usual 260 pt sidebar). Using it as
the threshold would have hidden the names at the default width, so the threshold is measured from the icons and the
names' text instead: names show from a sidebar of about 236 pt, the old minimum. Evidence: `Nokcandu --ui-check`
now checks the control wide and narrow, that icons alone fit the narrowest sidebar, and that names show at the usual
width. Offscreen rendering (`cacheDisplay`, cell drawing) produced blank segments on macOS 26, so the change is not yet
checked by eye. No migration: a saved sidebar width stays as it is. Undo: revert the change.

## Layer colours are drawn readable in the profile editor (December 17)

Scope: the controller profile editor (compact and schematic views, layer tabs, layer map and the assign bar) for every
controller family. Report: with a layer colour set to black, the inputs could hardly be seen, because mapping text,
chips and outlines were drawn in the layer colour as set. Change: `LayerInk.readable` (NokcanduCore) moves only the
lightness, keeping hue and saturation, until the colour reaches 3.5:1 against the editor background in the current
appearance. `ControllerProfileEditor.layerColor` returns an appearance-following colour built from it. The colour
picker uses `storedLayerColor`, so the colour as set is what gets saved and what goes to the controller's light. Pressed
chips get black or white text by fill luminance (`Color.inkOnFill`). The 3.5:1 threshold sits between WCAG's 3:1 and
4.5:1; it leaves the default palette unchanged in Dark Mode. The in-game overlay is unchanged: its labels already
choose ink and shadows by luminance. Evidence: `LayerInkTests`, plus mapping-check pictures in both appearances,
reviewed on a test Mac. No migration and nothing saved. Undo: revert the change. Status: verified in rendered pictures,
not yet checked by eye in the running app.

## Layer colour shapes keep the chosen colour; folded sections open from their whole row (December 18)

Superseding part of the entry above: drawing everything in the readable colour made a black layer look grey. Now only
text uses `Color.layerText` (`LayerInk.readable`). Fills, outlines, dots, leader lines and layer-map arcs use the colour
as chosen, with a thin readable edge only where that colour misses 3.5:1 against the background (`LayerInk.edge`,
`Shape.layerStroke`). Details and evidence: [controller mapping views](controller-mapping-views.md). Lesson: keep the
user's colour on shapes for identity and fix readability with an edge; reserve colour adjustment for text.

Folded sections: the profile editor's Input & Routing (and its other folded groups: local co-op, More, zone
resistance) used the default `DisclosureGroup`, which opens only from the small arrow. They now use
`WholeRowDisclosureStyle`: the whole title row, including the summary, is a button. The style itself now lights the row
on hover with a pointing-hand cursor, which also applies to every place that already used it. Also switched to it: a game's
Per controller section, head-tracking inputs, the input test's event list, Launch Doctor's "What was checked" and a
game's advanced environment variables. Grouped `Form` sections and sidebar `List` folders keep the system style.
Nothing saved changes (the folded state keeps its key). Evidence: `build-app.sh --test` (1,242 tests, UI check, mapping
check). The hover highlight is not yet checked by eye. Undo: revert the change.

## Stream audio buffer limit is a per-profile setting (December 17)

Scope: Moonlight/Sunshine and PlayStation streams (both play through `StreamAudioPlayer`). Before: at most 60 ms of
decoded sound was kept queued, fixed. Now Stream profile → Sound → **Audio buffer limit** (`StreamProfile.Audio.bufferLimitMs`,
20–500 ms, clamped; 500 ms is the ring's size) sets it, and it applies live during a stream. Lower values bring sound
closer to the picture but are more likely to crackle on Wi-Fi; the right value per network is not yet measured.
Migration: profiles without the key decode as Automatic (60 ms), so existing behaviour is unchanged. Undo: choose
Automatic, or revert the change. Covered by `StreamCryptoTests.testAudioBufferLimitIsAutomaticByDefaultClampedAndLive`.
Status: implemented, not yet built or heard on a Mac.

## DualShock 4 light bar: GameController's light is focus-bound (December 17)

Scope: layer colours on DualShock 4 light bars (GitHub issue 21, reported on macOS 27 over Bluetooth). Report: the
layer's colour showed only while Nokcandu was in front; once another app came to the front the light turned white, and
layer changes no longer changed it. Cause: layer lights were set only through GameController's `GCDeviceLight`
(`PadFeedback.light`), which applies only to the frontmost app. Also, a controller Nokcandu has taken over is left out of
`mainControllers()`, so it never got a layer colour. Change: `PlayStationLightbar` also sends the colour as the DS4's own
output report (`PlayStationPad.ds4Lightbar`, after SDL's PS4 driver: USB 0x05 with flag 0x02, Bluetooth 0x11 with flag
0x02 and CRC). The report changes only the light, not rumble. It goes to player 1's DualShock 4s, through the device
ControllerTakeover holds or through HIDDevices otherwise. It is sent on each layer change and again 0, 0.3 and 1 s after
any app comes to the front. It is not sent during a stream, because the host sets the light then. A third-party
background utility that writes the same report keeps its colour on macOS 27, which supports this approach. That
macOS resets the light only once per switch is a hypothesis, because the report is not re-sent continuously.
DualSense is unchanged (still GameController only). Covered by `TakeoverPadTests.testDualShock4LightbarReports`.
Status: implemented, not yet verified on a Mac with a DS4. No migration. Undo: revert the change. A profile with no
colour leaves the light to macOS.

## Toolbar profile re-resolves while Nokcandu is in front (December 17)

Scope: the toolbar's "profile in use" button (`DesktopPad.played`, shown by `RunningStrip`). Before: `played` was only
recomputed while another app was in front, or when the Everywhere profile was chosen, so turning Everywhere off or
stopping a profile on the Mac from Nokcandu's own window left the old profile in the toolbar until another app came to
the front (GitHub issue 19, reopened). The stream window is Nokcandu's own window, so the stream's profile was never
shown there either. Now the resolution chain is one function (`DesktopPad.resolve`), used both for the app in front and,
while Nokcandu is in front, for the last game or app used (`lastOutside`) with the current settings; with nothing used
yet since start, the Mac's settings apply, matching the Controllers panel (`macStatus`). Returning from a running
stream's window keeps the stream's profile. No stored settings change, so there is no migration; Undo is reverting the
change. Status: implemented, not yet verified on a Mac build.

## Toolbar shows every profile in use, not only the main one (December 17)

Scope: the toolbar's profile button (`RunningStrip`) with Controllers → "Each controller uses its own profile at the
same time" on. Before: the toolbar showed only `DesktopPad.played` (the main remapper's profile), while the profile list
showed a second profile as "Active · Player 2 · On the Mac" (GitHub issue 19 follow-up). Now `PadMacSeats.inUse`
(Core, covered by `PadMacSeatsTests.testInUse*`) merges the main profile with `MacControllerSeats.running`: the main
profile stays first with its switch menu, and each other profile follows as its own chip that opens it. Once more than
one profile is in use, each chip shows its players ("P1", "P2", "P1,2" for a shared profile). With one profile the
toolbar is unchanged. No stored settings change, so there is no migration; Undo is reverting the change. Status: tests
pass; not yet checked by eye with two controllers.

## Overlay parts: SCNBox can't round a thin slab's corners (December 2)

`SCNBox.chamferRadius` is limited to half the smallest dimension, so a 0.03-thick trackpad could never get visibly
rounded corners. Square pads are now an extruded rounded rectangle (`roundedSlab`), laid flat on a child node so the
part's own node keeps y up for labels, dots and presses. Overlay labels choose black or white ink from the luminance of
the surface they sit on (body labels vs part labels), a gradient's average standing in for its colour.

## Stock Sunshine: no mid-stream bitrate, trigger effects need its Virtual HID Driver (December 2)

Stock LizardByte Sunshine's nvhttp registers serverinfo, pair, applist, appasset, launch, resume and cancel only: there
is no `/bitrate`, so Nokcandu keeps bitrate as a next-stream setting and must not probe extra endpoints during a stream
(the secure port is the one that stopped answering after streams). On Windows, trigger rumble (Xbox One/Series) and
DualSense effects reach the client only with Sunshine's optional Virtual HID Driver; the ViGEmBus fallback makes an Xbox
360 or DualShock 4, which have neither.

## Mapped triggers keep their analog pull (December 2)

Before: any binding on a trigger (`rt`, or only `rtfull`) made the pad engine send that trigger as 0 or fully
pulled, so a trigger set to a trigger (or a two-stage trigger with only the full pull set) stopped working as a
throttle in streams and Wine games. Now `trig_from` counts which trigger holds an output trigger: held only by a
trigger pull, the output follows that trigger's raw value (from the "Pressed at" point up); any button or toggle
holding it still sends it fully pulled. A trigger with only its full pull set stays itself below that point.
0.15.9 follow-up: a trigger whose soft pull is plainly set to a trigger (held, nothing else) now follows the whole pull
from rest (`plain_trigger_target`), not only from its "Pressed at" point; tap/hold/double/cycle bindings stay buttons.
Unchanged: a trigger set to a key, mouse button or controller button sends nothing on that trigger. Covered by
`PadEngineTests.testTriggersStayAnalogWhenSetToATriggerOrOnlyFullPull`. Adaptive-trigger resistance remains
DualSense-only (the host sends it only to a PlayStation-type controller); Xbox trigger motors get trigger rumble.

## Lower display latency needs our own presentation (November 19)

`AVSampleBufferDisplayLayer` always waits for a refresh and can't report when a frame was shown, so its latency can only
be estimated. The Metal renderer (`StreamMetalRenderer`) can turn V-sync off and measures presentation per drawable. Keep
three drawables (direct-to-display path), never block the decoder on a drawable (newest frame wins), keep the overlay
hidden when it shows nothing, and keep the automatic fallback to the display layer for Macs whose GPU can't import decoded
frames. [Details, measurement method and Undo](investigations/metal-renderer-2026-11-19.md).

## Upstream streaming fixes arrive through moonlight-common-c, not Moonlight PC's renderers (November 19)

Reviewing Moonlight PC 6.2.0: its renderers don't apply to Nokcandu (VideoToolbox + AVSampleBufferDisplayLayer), but the
streaming core does. Diffing the core Moonlight ships against our VoidLink-derived copy found three loss-recovery fixes and
the extended-key flag missing; these are now applied and named in [streams.md](streams.md#layout). When a Moonlight release
mentions recovery, input or security, compare the submodule commit range first. Swift can't import an array of anonymous C
structs (`SS_HDR_METADATA.displayPrimaries`); read such fields from the struct's bytes and test the offsets. 10-bit decoding
must follow the requested colour range like 8-bit does. [Review, scope, tests and Undo](investigations/moonlight-qt-6.2.0-review-2026-11-19.md).

## Release 0.14.5 acceptance scope (November 18)

The tester confirmed feature hiding works and authorized release with the new controller capabilities
still awaiting physical testing. Keep these options opt-in and disclose their experimental status in the
release notes; retain the existing default behavior. Gesture recording now explains the initial lift and
draw/lift steps. The DMG's first-open instructions explain feature selection and optional Windows/Wine
setup rather than implying every user needs an engine download. [Release notes](../release-notes/v0.14.5.md).

The release preparation's broad local suite encountered process-inspection/helper restrictions and did
not provide a complete passing result. Three representative failures (native IPX adapter selection,
recipe override preservation and game display edits) were reproduced against an unchanged 0.14.4
archive in the same environment. Do not call the broad suite green or classify every other failure from
that comparison alone. The 127 focused regression tests passed, including local DSU transport/rebind;
the hosted release workflow retains its full-suite test gate before publishing.

## Advanced remapping needs common cleanup and independent motion consumers (November 18)

Keep trigger arbitration and menu selection in the shared C engine, including Wine helpers; avoid
desktop-only implementations of otherwise common profile behavior. Append virtual input identifiers,
keep new profile fields optional, and verify legacy compiled defaults. Timed trigger decisions need
deadlines even without another axis report. Button-menu choices must consume both edges, cancel
without selecting on focus loss, and associate pending pulses with the opening controller for release.

Absolute pad positions use surface fractions and explicit Mac/stream coordinate paths; clear the last
absolute click target when relative or hardware mouse movement takes over. Drawn gestures emit on
lift, bound path complexity, and discard partial recognition on ownership/focus/configuration changes.

GameController has one motion callback: mapping and DSU must share a dispatcher. Keep packet work
off the input thread, bind DSU to loopback, expire subscriptions, and wait for listener cancellation before
rebinding the same port. The real UDP subscription/restart test passed; physical gyro axis/emulator
acceptance and actual game behavior remain pending. [Scope and Undo](advanced-controller-remapping.md).

## Stream profile precedence must include controller routing (November 18)

An Everywhere override cannot change only DesktopPad's chosen mapping. Resolve one effective snapshot
for that mapping, player allocation, Steam direct-reader selection and host identity; otherwise raw and
mapped input can collide or disappear. Re-resolve live without overwriting the stream's saved selection.
Release old mapped holds before replacing the host controller, and reattach input callbacks when the
engine takes its in-place profile-update path. Default new precedence options off for legacy compatibility.
[Behavior and test limits](streams.md#use-everywhere-controller-override-november-18).

## Optional features and independent update notices (November 18)

Feature visibility must not own saved content. Preserve existing installations with an all-enabled default,
normalize hidden selections, and support the all-hidden state with a route back to settings. Apply service
policy at entry points as well as navigation: hidden Games must skip discovery/maintenance and Wine
catalog checks. Keep active-session exit controls and shared profile processing for games/streams, while
removing desktop remapping and its lifetime controller ownership. Changing visibility must not tear down
a direct reader still held by an active game or stream.

Separate update availability from notification dismissal. Ignore keys include component, host and target
version; held engines and current trials are separate decisions. Derive badge priority from unignored,
visible notices (app red, game components orange), and retain manual install actions. Cache app availability
independently of the Wine catalog so hiding Games and relaunching cannot suppress Nokcandu updates.
[Behavior, validation limits and Undo](optional-features.md).

## Controller ownership and annotation geometry (November 17)

A running profile and a process-local reader lock do not establish exclusive physical-device ownership.
Track actual IOHID open results; a refused exclusive open must stay blocked rather than silently falling
back to shared. Keep status locks separate from blocking opens, pair release with the acquired option,
and retain a reader independently of active mappings when application-lifetime ownership is requested.
Steam Controller direct-reader exclusivity is implemented; native Steam shutdown/coexistence needs physical
acceptance. GameController-backed devices remain shared, so do not advertise universal suppression.

Draw physical controls independently of mapping captions. Reserve bounded annotation lanes and test them
against every control/other caption at several sizes; wrap/truncate long names with a full tooltip. Physical
pad tilt is separate from the user's input angle. Expose that input angle for every behavior, preserve
explicit values, and apply it to Existing mappings as well as newer movement/zone modes. Circular scrolling
is invariant under constant rotation, but its directional zones are not. Left-pad default remains 0°.
[Scope, validation, migration and Undo](investigations/controller-ownership-and-picture-2026-11-17.md).

The first 2026 picture passed canvas/caption tests but still let pads cross the shell cutout. Photo-based
control positions must be checked against the actual silhouette, not just its bounding rectangle. The
renderer and containment tests now share one shell path and check an expanded rotated-pad perimeter,
including clearance below the sticks and above the inner cutout. Raising only the cutout would conceal the
incorrect control positions: the follow-up also moves the pads, sticks and QAM to the reference landmarks.

## Empty receiver probes must not run on the video/input thread (November 17 follow-up)

The tester installed session-activity protection and still saw no-controller stream freezes. The new logs show
roughly half-second display gaps with low RTT, 3–4 ms average decode and no recorded drops. The receiver
remains present with four vendor channels after the remote disconnects; `chooseController()` was probing them
synchronously on main every two seconds. Move read-only liveness discovery onto the serial feature worker,
bound pending scans and cancel generations, then revalidate channel/session plus the existing identity/mode
lease before publishing input. A failed safe capture must not starve another candidate. Simulated blocked
probes now prove main-queue progress; the tester installed the fix and confirmed the reported freeze is gone.
The earlier App Nap hypothesis alone
failed the tester's test. An initially considered display-rate change was removed to isolate discovery.
[Evidence, scope, tests and Undo](investigations/stream-stalls-and-statistics-2026-11-17.md#follow-up-activity-protection-did-not-stop-the-freezes).

## Streaming needs its own activity lifetime (November 17, 2026)

A stream stalled over wired and wireless connections while VoidLink Extreme did not; attaching a controller
appeared to help. The source had a latency-critical activity for active controller mapping but none for the
stream itself. Give the session its own activity from startup through all finish paths, independent of hardware
and UI, and release it on failure/cancel/stop/destruction. This closes a confirmed source gap; its effect on
the reported freeze remains a hardware hypothesis. The user's buffer=2 separately explains some latency.
Upstream also tracks bytes, frame-sequence gaps and host extrema. Distinguish decoder-only work, assembly,
queueing and actual layer enqueue, preserve unavailable values, and graph bounded interval samples. Keep
graph visibility independent of text statistics and never reset sampling merely to redraw an overlay.
[Comparison, metrics, tests, scope and Undo](investigations/stream-stalls-and-statistics-2026-11-17.md).

## Input silence and ownership are separate (November 17, 2026)

The original Steam Controller reader discarded verified receiver capture after a 0.3-second input gap,
and after three missed settings replies even with fresh input. Both paths can extend an interruption with
unnecessary scans and feature transactions. Release stale held actions promptly while retaining the channel;
revoke on an actual mode mismatch/disconnect, or reacquire when both input and repeated feature replies are
silent. Reset health on successful reads/new capture. Simulated recovery tests pass; physical improvement is
pending. Controller receipt is event-driven, separate from the mapping timer: opt-in per-reader cadence
statistics now expose arrival rates/gaps without claiming hardware polling rates. See
[scope, audit, tests, migration and Undo](investigations/controller-receiver-stalls-and-rates-2026-11-17.md).

Last reviewed: October 30, 2026. These findings come from Nokcandu development and troubleshooting on an Apple Silicon MacBook Air M4. A successful local test is evidence for that tested setup, not a promise that every game or launcher works.

Detailed implementation notes live in [compatibility-fixes.md](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/compatibility-fixes.md). Dated investigations retain the failed trials and configuration snapshots; this document summarizes the current conclusions.

## Confirmed shared lessons

| Lesson | Retained behavior | Evidence and implementation |
| --- | --- | --- |
| A session's background programs can outlive its Wine server. | The shared Steam's script ends them (`nokcandu-settings --end-leftovers`, `WineTools.endLeftovers`) after Steam closes and before it starts; never while a server of that environment runs, and never a program younger than 15 s. | November 16, 2026: three sets of services.exe, winedevice.exe and steamwebhelper.exe in the shared Steam (one from November 13), one wineserver. Each winedevice had Nokcandu's helper and the controllers open and followed the same controller profile. Seen alongside a Switch Pro gyro that stopped in Trackmania; not shown to be its cause. Why they survive is not established (suspected: the helper's own threads keep a process alive after Wine ends its threads). |
| Extra DLL fixes must not replace graphics-backend rules. | Merge renderer defaults with component/user rules by DLL name; explicit per-DLL choices win. Apply to standalone and hosted launchers. | Tests execute generated shell exports for all six graphics modes and hosted games. [CustomGame.swift](../Sources/NokcanduCore/CustomGame.swift), [HostedSettings.swift](../Sources/NokcanduCore/HostedSettings.swift), [tests](../Tests/NokcanduCoreTests/RendererOverrideTests.swift). |
| Installation and the application started by setup have different lifetimes. | General EXE/MSI setup hands control back without waiting for a launcher to quit. Continue checks installed programs; program selection and self-check remain separate validation steps. | Reproduced by Ubisoft setup leaving its client open. Tests reject empty installations and verify no indefinite `/wait` handoff. [CustomInstall.swift](../Sources/NokcanduCore/CustomInstall.swift), [tests](../Tests/NokcanduCoreTests/InstallerHandoffTests.swift). |
| Descendants can retain installer output pipes after the original process exits. | Bound output, drain nonblocking, honor cancellation/timeouts, and stop waiting for EOF held by descendants. | EA/DLC setup exposed the hang. [Support.swift](../Sources/NokcanduCore/Support.swift). |
| Native ARM utilities must not load an Intel Wine helper. | Scope injection to Wine invocations; preserve child-process routing without exporting the helper globally to Python/shell utilities. | Zero Hour's native Python failed with an incompatible-architecture error; visible game startup recovered after the shared fix. [HelperPatch.swift](../Sources/NokcanduCore/HelperPatch.swift). |
| Browser workers and background services are not foreground games. | Exclude known service/browser/elevation workers from native game-window and input/display hooks. Keep the actual launcher and game eligible. | EA, Steam and Ubisoft worker roles have shared classification and regression coverage. [process roles](../Resources/rawmouse/windows-process-role.h), [tests](../Tests/NokcanduCoreTests/WindowsProcessRoleTests.swift). |
| A stopped Wine server does not necessarily mean every native child exited. | Check the selected environment's owned processes, wait for shutdown and supervisors, then apply settings/reopen. Explain the scope and unsaved-progress risk. Avoid global Wine kills. | An EA game survived its server. Fixture tests verify an owned orphan is stopped and unrelated processes survive. [WineTools.swift](../Sources/NokcanduCore/WineTools.swift). |
| Shared launchers need per-program settings and explicit routing. | Keep supported graphics, arguments, performance and mouse state in each game shortcut; resolve its host for Windows tools. A missing per-game raw-mouse flag means off. | Verified helper loading and per-program matching; settings/profile coverage. [HostedSettings.swift](../Sources/NokcanduCore/HostedSettings.swift), [RawMouse.swift](../Sources/NokcanduCore/RawMouse.swift). |
| The game's registered installation root can be much larger than its executable directory. | Count the registered root; distinguish app/runtime, external content, settings and shared space. Missing files and disconnected drives are different states. | DAO was counted as about 198 MB (`bin_ship`) instead of its full roughly 63 GB installation. [LauncherInstallation.swift](../Sources/NokcanduCore/LauncherInstallation.swift). |
| Removing a shortcut is different from removing an installation. | Offer app-only versus app-and-verified-game-files removal, show paths/drives, preserve shared roots and offline drives, use Trash, and filter genuinely stale launcher entries. | Shared removal fixtures cover path replacement, overlapping roots, offline drives and Trash failures. [GameRemoval.swift](../Sources/NokcanduCore/GameRemoval.swift), [tests](../Tests/NokcanduCoreTests/LauncherRemovalTests.swift). |
| Rollback data belongs to a specific engine. | Keep the original audio driver with its engine's rollback record; never apply another engine's saved driver as a buffer adjustment. | Tests cover present/missing baselines and exclude hosted shortcuts as engine owners. [Updates.swift](../Sources/NokcanduCore/Updates.swift). |
| Game-owned configuration evolves during normal use. | Manage allowlisted settings individually where supported, retain unrelated edits and preserve backups. Fingerprint generated launchers before migration; do not overwrite manual edits. | BF1942 resolution/mod troubleshooting and shared journal/profile tests. [ChangeJournal.swift](../Sources/NokcanduCore/ChangeJournal.swift). |

## Shared media loading and settings restart — October 29, 2026

Chrono Trigger's logo-then-black-screen failure was resolved in a controlled launch by including the bundled GStreamer library directory in Wine's library search path. Media Foundation had failed to create its parser before decoder selection, despite LAV already being installed. `WineEnvironment` now provides this directory centrally for fresh launchers, shared hosts, installers and tools. Recognized generated scripts migrate safely; Steam detects that its old running environment needs restarting. This is not evidence that the unresolved EA gameplay audio issue is fixed.

Apply and Restart now relaunches the selected game's standard launcher after a successful edit, so it starts both its host and the game. An edit failure recovers only the host. The full suite passed 182 tests with six optional skips; the signed build passed. The installed normal restart API check also passed; visual inspection of that relaunch stalled. See the [dated evidence and limits](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/chrono-trigger-media-2026-10-29.md).

### Follow-up: choose graphics from the engine, not just the main executable

Chrono Trigger's normal launch needed Compatibility as well as the media path fix. Its default Older 3D games mode failed to create the movie presentation surface; the direct diagnostic had not selected that renderer. The tester confirmed the corrected normal Steam launch works. The OpenGL import resides in `libcocos2d.dll`, which the main executable imports. Shared detection now follows bounded, same-directory imported engine dependencies; install defaults and Recommended Settings use that evidence, while preserving saved choices and confirmed working modes. Unrelated DLLs, outside-directory symlinks and wrong-architecture dependencies cannot choose the mode. See the [follow-up evidence](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/chrono-trigger-media-2026-10-29.md#follow-up-normal-launch-black-screen-and-engine-detection).

## Wine 11 launcher surfaces — October 30, 2026

Foreign top-level swapchain support does not imply foreign child-window support. Modern browser
workers need both the Metal-surface API and a correctly positioned remote layer in the window-owning
process. The new Wine 11 driver supplies that path and frame-presentation notifications. A separate
process targeting a child HWND failed before the port and presented successfully after it.

A working launcher also depends on its browser renderer. Steam's software path stayed black; its
GPU browser rendered with DXMT isolated to browser workers while games retained Older 3D graphics.
Export cross-process capability before Windows process creation; changing Unix getenv in a native
constructor cannot retroactively change the inherited Windows environment block. Wine 10 retains
its prior defaults. Steam also persists its own GPU preference; launch flags alone do not override
an older saved off value. Synchronize that preference to Nokcandu's effective choice before startup.
The tester confirmed the installed app renders after this alignment. Remote hosted layers also need
explicit participation in virtual-screen relayout: they are not NSView children. Fixed remote pixel
bounds plus transformed host targets corrected the stale resize/fullscreen picture; the user
confirmed both behaviors in installed Steam and EA. An already-running EA process needed its driver
refresh and restart before receiving the correction. Explicit GPU/software choices
are saved, and effective browser policy enters the restart identity. See the [dated trial record, provenance, migration and limits](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/wine11-launcher-surfaces-2026-10-30.md).

## Launcher-specific findings

### Ubisoft Connect — sign-in rendering verified

On the tested Wine 10/DXMT setup, Ubisoft's browser rendered its sign-in form when GPU work stayed in the main browser process. Ubisoft disables CEF launch switches internally, so simply adding `--in-process-gpu` was insufficient.

The `ubisoft-browser` component makes an exact-hash-checked compatibility edit to the tested 32-bit browser library, adds that switch, and enables DXMT cross-process support. The selected renderer's rules are preserved. The original file is backed up and Undo is supported; no browser sandbox or certificate checks are disabled. It is visible only for Ubisoft, can be saved/shared in profiles, and is applied by fresh dedicated Ubisoft setup with the shader compiler and DXMT selection.

The working result was observed both in the disposable comparison and the normal installed app. The alternate WineCX engine, disabling the GPU/software rendering, other graphics comparisons, and removing the native helper did not establish a working solution. Temporary comparison environments were removed. Unknown browser versions are not patched; restoring the same verified build is handled at normal launch. This is a launcher fix, not evidence that all Ubisoft games or account flows work.

Implementation: [UbisoftBrowser.swift](../Sources/NokcanduCore/UbisoftBrowser.swift). Verification: [UbisoftBrowserTests.swift](../Tests/NokcanduCoreTests/UbisoftBrowserTests.swift), including real official bytes supplied locally rather than committed. Checkpoints: `9ea20ac` (component/setup) and `0d7fc29` (portable integration-test input). The recorded full suite completed 173 tests with five optional skips and no failures.

### EA app — retain its working client while fixing shared setup paths

The official MSI's supported symlink option and package metadata resolved the bootstrapper failure. Matching bundled C++ libraries, Microsoft's shader compiler, DXMT/cross-process support and borderless presentation addressed the tested client startup/rendering issues. Game setup uses the original downloaded prerequisite/DLC commands; download-manager status is not fabricated.

EA can restore installer-added `RUNASADMIN` flags. The retained repair is confined to registered EA game roots, backs up values, removes only the standalone token, preserves other flags, and runs again when install/repair restores it. This allowed Populous to launch without the recurring prompt. Do not strip administrator flags from arbitrary publishers or programs.

DAO's `NxCharacter.dll` existed; a dependency was missing. PE-import detection and NVIDIA's pinned official PhysX runtime restored startup. Diagnose dependencies rather than downloading a random DLL matching an error message. BC2 and DAO reached visible gameplay, but their audio issue remains open below.

See [EA implementation details](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/compatibility-fixes.md#ea-app-installation) and the [dated investigation](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/ea-gameplay-audio-2026-10-28.md).

## Game-specific findings stay scoped

- **BF1942:** shader/renderer components are reusable; video-profile commands, verified menu-copy edits and mod-restart handling belong to its built-in recipe. Unknown executable builds must not receive guessed edits. User verified mod activation and match loading on the tested setup.
- **OpenUA:** its `NUCLEUS.INI` VBO/menu-resolution settings resolved the invisible window and tiny menu in the tested edition. Keep those settings in the OpenUA-only component, not generic Wine defaults.
- **BC2:** generic borderless resizing produced an input offset. Its own fullscreen initially aligned input, but later launches still showed cropping/positioning failures. Do not call the display issue permanently solved on the basis of one successful launch.

## Open investigations and boundaries

| Issue | Current conclusion | Next useful evidence |
| --- | --- | --- |
| BC2/DAO repeating and delayed gameplay audio | Unresolved. Menu sound is not an adequate test. Buffer, driver, synchronization, stereo, sample-rate, sound-profile, older-renderer and virtual-device comparisons did not resolve BC2. Most later comparisons were BC2-only. | A recording containing actual sound; measure repeat timing; reproduce DAO separately. [Full trials](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/ea-gameplay-audio-2026-10-28.md#audio-trials-and-results). |
| BC2 fullscreen/cropping across launches and app switching | Not consistently solved; smaller window used during audio investigation. | Repeatable cold launch and Command-Tab sequence with window/display coordinates. |
| New browser builds or other launcher workarounds | A hypothesis until the exact app/version is tested. Ubisoft's patch is not a generic CEF default. | Verified binary identity, a controlled comparison, visible rendering, restart/update behavior and Undo. |
| Compatibility beyond startup | Running processes, passing tests and a visible sign-in form do not prove gameplay, audio, input, downloads or DRM compatibility. | Record each tested layer separately, with edition, hardware, engine, renderer and date. |

## Keep this knowledge current

For each new issue, follow the [recording checklist](index.md#recording-new-findings). Add durable findings to the relevant implementation notes and update this status summary; retain detailed unsuccessful trials in a dated investigation. Link tests/commits and explicitly correct earlier conclusions when later evidence contradicts them. Do not promote an experiment to a default merely because it sounded plausible.

## Fullscreen containment is a presentation capability, not a window-style flag

Wine 10 explicitly disables virtual desktop configuration for the native Mac driver. The existing borderless helper changes frame styles and geometry; it does not emulate a display or scale/remap game input. A general resizable fullscreen-in-a-window feature needs a verified presentation backend and renderer/input support, then shared settings/profile integration. Do not enable an ineffective checkbox or claim universal support. The [dated feasibility record](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/windowed-fullscreen-feasibility-2026-10-29.md) includes primary-source evidence, the proposed prototype boundary and release acceptance tests. No new mode is implemented or tested yet.

## Shared graphics inference (2026-11-01)

No recognized graphics API is an unknown result, not evidence of DirectX 8–9. Shared PE inspection now includes delay imports and bounded, agreeing sibling-game evidence for generic bootstrap launchers. New automatic selections use Compatibility when detection remains unknown. Existing settings are preserved: use **Check graphics requirements** in Graphics to review and apply a journaled correction; manual launchers retain hash protection and confirmed modes are not silently replaced. The installed Rocket League regression detects DirectX 11 behind `Launcher.exe`; gameplay is not verified. See [investigation, scope, migration and Undo](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/graphics-detection-2026-11-01.md).

## LAN discovery is separate from direct joining (2026-11-01, resolved on Windows host)

The tester disabled the Windows host’s virtual Ethernet adapter and confirmed that the Mac now sees its Battlefield 1942 LAN game. This establishes virtual-adapter involvement, not the exact socket binding/routing mechanism. No shared Wine broadcast patch or Mac firewall change was required. Do not automatically disable adapters for other users or games; inspect physical/virtual interface bindings first. Undo is re-enabling the same host adapter (the discovery failure may return). See [evidence, scope and Undo](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/lan-discovery-2026-11-01.md). The reusable read-only query tool has two passing local UDP tests; post-change joining/gameplay and other games were not retested.

## BF1942 Internet directory is separate from LAN discovery (2026-11-01)

Confirmed: the verified installed executable points to non-resolving `master.bf1942.sk`; the community master `master.bf1942.org` answers TCP 28900. The built-in BF1942 menu/mod-restart copy generator now replaces both verified padded hostname slots, preserving the original executable. Existing journal-owned copies migrate only with an unedited managed launcher and while the game is closed; explicit settings remain intact. Combined recipe Undo is available in Display. The old five-byte-only description below/above is historical: the current generated copy additionally changes six hostname bytes across two slots. Full suite: 203 tests, 6 skipped, zero failures. The tester confirmed LAN browsing after disabling the Windows host’s virtual adapter. The first Internet correction failed because it changed only one of two hostname slots; after the two-slot revision, the tester confirmed that Internet servers appear. Browser population is verified; public joining/gameplay has not been retested. See [hashes, evidence, migration and Undo](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/bf1942-internet-browser-2026-11-01.md).

BF1942 follow-up: the first installed Internet correction was incomplete because there are two identical old-hostname strings. Runtime tracing confirmed the browser still used the second. The revision updates both verified slots and asserts that no obsolete hostname remains, with a new full-file output hash and migration from the first attempt. The revised 203-test suite passed before installation; the tester then confirmed that Internet servers appear in the installed game. Windows reportedly works with the same game folder, but its resolver/hosts settings and launch target were not compared. See the dated investigation for the failed first comparison; do not reinterpret this game-specific endpoint correction as a universal Wine networking patch.

Final verification (2026-11-01): user confirmed both LAN discovery (Windows virtual adapter disabled) and Internet server-list population (two-slot BF1942 master correction). Preserve the distinction between host-wide adapter configuration and a game-specific directory endpoint correction. Do not extend the BF1942 hostname patch to unrelated games; apply shared diagnostic and migration protections wherever relevant. Public-match joining/gameplay and other games were not retested.

## Shared legacy networking and profile completeness (2026-11-01)

The optional `ipx-networking` component installs checksum-pinned IPXWrapper 0.7.2 through the common protected installer for eligible private 32-bit games. It is not tied to ROM2’s name. Existing differing files/links are refused, native DLL rules are private to the game, and normal Undo preserves unrelated settings. ROM2’s engine returned Winsock 10047 without it; local IPX send/receive and legacy DirectPlay initialization passed with it. Basic TCP/IP passed with and without the wrapper. The tester subsequently confirmed ROM2 hosting and cross-machine TCP/IP joining. Native-IPX discovery against the unchanged Windows 98 VM remains unresolved; see the native-IPX investigation below.

Saved/shared profiles include this trusted component ID automatically; the separate live service allowlist was also updated and checked against all 11 current fix IDs. New fixes must pass both app round-trip tests and service allowlist/normalization checks (`Tools/profile-check/`); do not silently lose a fix during sharing or publish DLL bytes/adapter identifiers in profiles. See [evidence, scope, installer protections, profile service change and Undo](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/ipx-rom2-networking-2026-11-01.md).


### Legacy DirectPlay IPX hosting requires more than provider initialization

IPXWrapper 0.7.2 exposes legacy send callbacks; Wine 11's builtin DirectPlay can
call an unset extended group-send callback on host player creation. The corrected
shared IPX component supplies checksum-pinned Microsoft legacy `dplayx.dll` and its matching provider/session helper in the private 32-bit system directory,
with an owned-file/settings migration, unchanged profile ID and normal Undo.
Always test Open/CreatePlayer, not only DirectPlayCreate or AF_IPX socket loopback.
See [the ROM2 investigation](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/ipx-rom2-networking-2026-11-01.md).


### Installation progress must not own the whole library

A modal installer sheet blocked unrelated games even while setup ran as a separate
Windows process. Installation now has its own window and an app-owned model, so
closing/reopening progress retains the executor, log and in-flight work. Only
completion or explicit removal clears the session. Keep every setup entry point
on this shared path; test library interaction with progress open, plus close/reopen.
See [the investigation](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/nonblocking-installation-2026-11-01.md).


### Preparing a destination is insufficient unless setup uses it

An external-drive link at `C:\Games\<name>` did not influence GOG's default
`C:\GOG Games\<title>`, causing a second full transfer. Recognized Inno installers
now receive their documented `/DIR=` argument for the verified prepared folder.
Unknown formats keep interactive setup and an explicit destination instruction;
retain safe relocation for paths the installer/user still chooses differently.
See [the destination investigation](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/installer-destination-2026-11-01.md).


### Native Ethernet IPX: gameplay verified; shared optional component

The tester confirmed native IPX discovery, joining and gameplay from unchanged
Windows 98 into Mac-hosted ROM2, with the Mac on Wi-Fi and the Windows host on
Ethernet. A cable is not required for that tested setup. Wine needed its omitted
wpcap module, Darwin immediate/nonblocking capture translation and a real
`pcap_getevent` implementation. Capture alone was insufficient: IPXWrapper’s
DirectPlay provider uses a different discovery protocol from the original Microsoft
provider. The optional shared `native-ipx-networking` component uses the compatible
private Microsoft provider plus the matching capture module. Normal UDP IPX remains
available. Runtime enablement is private 32-bit Wine 11 only; SPX is unsupported.

The new component has guarded file/registry ownership, base-component dependency,
local LAN-adapter and portable frame choices, generated-launcher integration and
normal Undo. User-launch-only packet authorization is session-bound: access remains
available until the last native-IPX game closes, with no fixed match timeout.
Profiles do not grant packet access. Profiles include the native ID and schema-2
`nativeIPXFrame`, never MAC/interface/permission state. The shared validator supports
both and all 12 fix IDs; native frame round trips and invalid inputs were checked.

The signed 0.12.2 development update and guarded ROM2 migration are installed.
The complete pre-adapter suite passed 212 tests with seven optional skips; all ten
focused native tests passed after the adapter correction, including official-package
installation and migration/Undo. macOS can redact a Foundation-launched ifconfig
MAC to 02:00:00:00:00:00, so the shared code now reads the actual adapter identity
through a fingerprinted Wine adapter reader. Only unchanged owned placeholder
settings migrate; original Undo values, manual edits, frames, saves and content
are preserved.

The tester confirmed normal permission approval opens ROM2. After game closure,
the session manager exited, removed its state and restored BPF ownership to
root:wheel 0600. The final discovery failure was traced to a VM snapshot restoring
NAT mode. With the VM bridged again, the tester confirmed discovery and joining in
both hosting directions. Earlier Mac-hosted gameplay also passed. No VM game or
system DLL changes were required. Record bridge mode when diagnosing snapshot
regressions; local capture tests alone do not prove peer connectivity. Other games
use the same optional infrastructure but still need their own interoperability test.
See [confirmed evidence, failed comparisons, migration and Undo](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/native-ipx-mac-2026-11-01.md).


### External game folders: native entry identity and honest runtime sizing

A moved Battlefield 1942 failed because macOS attributed its script-only app to
/bin/bash and denied removable-volume access to shasum without a prompt. The shared
native entry retains the game's identity, preserves the script and lets macOS ask
normally. After approval, the tester confirmed Battlefield opened. Closed owned
custom/recognized recipe launchers migrate safely; edited scripts/helpers/plists
are preserved, and the private record supports guarded Undo. Fresh general installs
and Steam shortcuts use the same entry. Startup receipts and a shared observer
turn early launcher failures into visible errors with bounded log detail; pending
permission/sign-in dialogs remain waits, not failed launches.

Move To on game-files-only filesystems keeps Wine and the private Windows setup
locally. The old UI showed private APFS blocks as allocated size (Battlefield about
17 MB instead of 1.94 GB), obscuring this runtime. Usage and move-capacity estimates
now count allocated blocks without following external links; deletion savings keep
private-block semantics. Shared APFS clones can make removal savings smaller than
allocated app totals. Game files were verified on Elements (Battlefield 4.82 GB);
no runtime/content deletion or reformat is required. See the
[confirmed launch, storage, migration and Undo investigation](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/external-game-launch-storage-2026-11-02.md).


### Verify clean packaging inputs, not only a prepared developer tree

CI's three native-adapter unit failures on `4cf2429` depended on a prebuilt adapter
reader available only on the developer Mac. Fake-Wine tests now supply explicit
packet-package fixtures; native entry tests build their helper from source. Real
package interoperability remains opt-in. Verify the test-before-build order in a
fresh tree and the GitHub result. See [the CI investigation](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/ci-clean-tests-2026-11-02.md).


### Microphone off must cover setup and capture, not just enumeration

**Follow-up correction:** Zero Hour proved the earlier prompt guarantee incomplete. Off also requires omitting the macOS microphone declaration, and the guard must cover Core Audio’s legacy device APIs. On preserves normal eligibility and input forwarding. Shared-client consent follows the responsible parent; do not mistake an enabled parent’s capability for permission to capture in an Off child. See [confirmed evidence, failed alternatives, migration and Undo](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/microphone-playback-permission-2026-11-02.md).

The microphone flag was exported after an earlier Wine setup call, audio-follow
registered input listeners regardless of the switch, and cached endpoints could
reach capture EnableIO. Shared Steam also omitted its per-game microphone choice.
The shared correction applies explicit policy before Wine calls, propagates it to
tools/child environments and per-program settings, and blocks input queries,
listeners and capture setup while preserving output. Steam-client consent is a
separate opt-in from each game's switch. Existing explicit choices and manually
edited scripts are preserved; unchanged generated scripts/helpers migrate normally.
A separate Wine 11 probe reported zero inputs and four outputs with microphone off;
hardware-free native tests verify both policy states. The tester confirmed no microphone prompt on a fresh launch. Saved prefix/program
policies also enforce off when a child drops the inherited environment; a separate
output-only probe passed with the environment flag removed. TCC capability checks
can still occur during output-only use and do not establish input capture. The full
suite passed 233 tests with seven optional skips. See [scope, evidence, migration and Undo](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/microphone-off-enforcement-2026-11-02.md).

### Shipped recipes are editable defaults, not a settings lock (2026-11-02)

Recipe installations lack `CustomGameConfig`; do not use its presence as a proxy for movable content or configurable Wine settings. Resolve the recipe's dedicated content folder centrally and retain specialized launch methods when layering user overrides. In particular, Zero Hour must keep the tested .NET `Launcher.dll` path by default. Marked additions must normalize back to the recognized launcher for migration, display and repair checks. Preserve manual edits. Test ExFAT content relocation with the existing C-drive link, return moves, literal shell arguments, performance reads, and profile Undo. See [the confirmed investigation](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/recipe-storage-settings-2026-11-02.md).

### Live microphone consent must account for cached endpoints (2026-11-02)

The earlier hidden-device implementation is correct for startup isolation but prevents enabling a microphone in an already-running Wine process: Wine caches its endpoint list. Live mode separates read-only discovery from capture authorization. Keep HAL playback's legacy query guard and Off purpose-metadata removal; enforce permission at EnableIO, active capture Stop/Start and Render. Read policy off the realtime thread and serialize unit disposal against background changes. Save only the microphone choice while a game runs, preserving launcher bytes, ownership hashes and unknown settings. A same-process scratch-prefix test confirmed refused startup, real samples after On, stopped delivery after Off, and resumed samples after On. See [verification, limitations, migration and Undo](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/live-microphone-switch-2026-11-02.md). Older reports of zero inputs while Off describe the pre-live mode, not the new discoverable-but-blocked mode.

First-use caveat: macOS caches missing purpose metadata in a session started Off. Adding it mid-session did not prompt in the fresh-identity test; first authorization may require one close/reopen with On. The no-restart capture test used an already authorized identity.

### Preserve program identity before Wine rewrites argv; keep polling off the UI (2026-11-02)

A per-program microphone policy must not repeatedly resolve `_NSGetArgv()[1]`: Wine removes its loader argument and can overwrite the argument strings. Copy the executable identity in an early constructor, then read its mutable policy separately. A private-prefix On capture test does not validate routing under a shared prefix's blocked default. Also, synchronous process scans on a repeating UI timer can make every click beachball; coalesce one background status pass using one shared process snapshot. Repair must restore owned audio/input helpers in the owning host before shared-shortcut early returns and report that loaded processes need reopening. See [evidence, scope, migration and Undo](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/shared-microphone-routing-ui-repair-2026-11-02.md).

Installed validation: the tester confirmed working CS2 voice input and live microphone switching after the shared identity fix. The full suite passed 248 tests with ten optional skips.

### macOS closed sockets can become false Winsock exceptions (2026-11-02)

A BF2Hub login hang can occur after TCP authentication has already connected, while a later GameSpy HTTP request waits on a gracefully closed socket. Independent loopback tests reproduced Darwin's closed-socket urgent-event indication being exposed in Winsock's exception set. The shared helper now normalizes only confirmed clean TCP half-closes inside wineserver, preserving real urgent data, refused connects, resets and errno. It avoids changing game renderers, server protocol or account endpoints. Synthetic tests passed on Wine 10 and 11 and both Windows architectures. After activation, the tester confirmed actual BF2Hub login and a populated server browser; joining/gameplay remain a separate check. See [scope, evidence, migration, profiles and Undo](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/wineserver-closed-socket-readiness-2026-11-02.md).


### Helper activation, process-scan failure and companion recovery (2026-11-02)

An installed helper hash does not prove live Wine processes loaded it. Track the embedded helper build with PID plus kernel start time, include daemonized wineserver children through both poll and kqueue (Wine 11 can bypass poll), and compare against both the installed bytes and current bundled build. Show restart-needed separately from Repair-needed; never restart a working game automatically. A failed or overlapping process scan is unknown, not evidence of exit: retain prior UI running state, suppress cloud-save exit uploads and refuse closed-game mutations. Perform scans outside the cache lock and UI actor.

Repair now checks the shared helper, screen tool, native app entry, generated Wine wrappers and installed compatibility companion binaries. Preserve manually edited launchers/entries and linked destinations. Store hash-verified recovery copies only for small journal-owned companion binaries; restore missing files only with verified payloads, and report unavailable recovery or external edits rather than claiming success. Capture wrapper hashes after signing and store them outside the signed wrapper. See [scope, migration, evidence and Undo](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/helper-activation-repair-hardening-2026-11-02.md).

BF2 follow-up: the tester confirmed Internet account login, populated servers, joining a multiplayer match and moving around. Real Wine 10/11, 32/64-bit closed-socket tests now run in CI with pinned engine archives, synthetic loopback responders and disposable prefixes; refused connections, urgent data and resets must stay visible. Extended sessions/all anti-cheat configurations are not established by that result.

### Storage settings performance (2026-11-03)

A detached disk scan can still be expensive if every settings appearance repeats all categories, blocks presentation on the slowest category, and eagerly builds every row. Load only the selected Storage section, virtualize long lists, show names before sizing, and reuse recent session estimates with explicit Refresh. Coalesce scans and guard both invalidation and superseded completions; canceled UI requests must not publish into another section. Keep folder-capacity queries and cleanup off the UI thread, and revalidate cached orphan rows before Trash. Preserve storage accounting definitions and move safety checks. See [scope, cache behavior, verification and Undo](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/storage-browser-performance-2026-11-03.md).

### Storage location coverage must be shared (2026-11-03)

The Games inventory and game-detail summary must not maintain separate location rules. Resolve launcher registration/manifests and known native install data as well as private linked content; a selected hub executable can be outside the actual game directory. Keep discovery bounded to dedicated game containers, deduplicate canonical roots, and exclude separately listed game content from shared launcher inventory rows. Unknown/unavailable game content is an incomplete estimate, not a complete tiny-app total. Moves must invalidate session measurements even when the app path/config is unchanged. [Evidence, scope, migration and Undo](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/storage-game-location-accounting-2026-11-03.md).

### Installer media is not a permanent game drive

Wine may map a mounted native installer image into otherwise unrelated private environments. Never infer safe removal solely from an offline `/Volumes` path. Track only newly created mappings proven to belong to an attached disk image during managed initialization/update, preserve explicit mappings and game/registry references, and clean up unchanged link pairs only in reliably closed environments. Unknown historical mappings require explicit authorization. Record recovery before unlinking; Undo must not overwrite a reused letter or block the UI. [Evidence, migration, protections and limits](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/automatic-installer-drives-2026-11-03.md).

### Store completion must update the library independently of store views

Use local installed-game readers in one background discovery path, with a single in-flight scan and a bounded poll interval. Add by stable product/host identity, never by display name; share an idempotent creation transaction with manual Add. Preserve existing settings and intentional removals, distinguish offline folders from uninstalls, and avoid recreating shortcuts on disconnected app libraries. A retained installer should notify the library after its self-check, without requiring window dismissal. [Implementation, evidence, migration and Undo](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/automatic-store-game-discovery-2026-11-03.md).

### Wine selection is explicit, scoped and persistent

A global installation default must not migrate existing games or unfinished installs. Snapshot it when new work starts, preserve legacy resume semantics and allow a per-install override only before preparing Wine. Game dropdowns resolve the actual Windows host, clearly state shared-client scope, keep the existing rollback transaction and record fresh selected-runtime provenance for Repair. Use checksum-verified official Sikarugir engines from Wine 10 onward with the verified wrapper; preserve dependent-feature requirements and cache entries needed by defaults/unfinished work. [Design, validation, migration and Undo](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/wine-version-selection-2026-11-03.md).

### Saving desired settings must not require restarting a game

Persist typed changes separately from applying them. Active/unknown Windows sessions defer safely, idle infrastructure can close without relaunching a game, and fresh process evidence must authorize mutations. Keep pending state outside active app bundles; a live clone rejected new bundle-internal writes. Reuse one application path for Play and app icons, serialize application while allowing further saves, preserve failures for retry/discard, and show requested/pending values. Live microphone/mouse controls keep their immediate behavior. [Evidence, migration, tests and Undo](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/deferred-game-settings-2026-11-03.md).

## App updates need independent recovery (2026-11-03)

Save a verified Nokcandu app copy before both upgrades and rollbacks. Use one replacement path for local backups, verified published releases and developer installation; never proceed after a wait timeout. A UI-only rollback is insufficient for a release that cannot launch: keep a separate recovery command/helper outside the replaced app. Preserve game/runtime/settings data, refuse stale plans and keep damaged originals for investigation. Signed-resource fingerprints detect resource-only changes as well as executable changes. See [app-version rollback](investigations/app-version-rollback-2026-11-03.md).

## Test engine upgrades with existing identity wrappers (2026-11-03)

A scratch-engine self-test and a historical Wine 10 selection do not cover Wine 10 → 11 with an existing Wine 10 game wrapper. Upgrade preflight must run the new loader directly, retaining privacy policy. Both helper redirection paths must reject stale wrapper engine stamps, and utility classification must accept `wineboot`/`cmd` before `.exe` resolution. The Falconeer clone reproduced the reported ntdll path failure and verified upgrade plus exact engine/registry rollback after correction. See [stale-wrapper investigation](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/wine-upgrade-stale-wrapper-2026-11-03.md).

## Distinguish blocked capture from suppressed consent (2026-11-03)

A refused input-open call, Off policy and previously allowed OS permission do not prove a fresh launch will avoid a microphone dialog. The Falconeer report demonstrates the gap. Trace the earliest consent-requesting call and check fresh identities; record the difference between a silent OS refusal and no request at all. The unresolved prompt is disclosed in both 0.12.3 and 0.12.4; the former 0.12.4 target was not met. No new fix version is promised; see [the open investigation](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/microphone-off-prompt-2026-11-03.md).

## Launcher architecture is not game architecture

A 64-bit borderless launcher can start a 32-bit DirectX 8 game: the Moongamers BF1942 installation reproduced a false compatibility refusal. Resolve only an unambiguous, directly evidenced adjacent DX8 target inside the managed folder; preserve the selected launcher. Artwork selection is independent of program selection and must not regenerate launchers or change arguments. See [evidence, scope, tests and Undo](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/launcher-dx8-and-icon-editing-2026-11-03.md).

BF1942 resolution-only receipts must not own the launch program. The save guard now distinguishes these from the recommended menu-copy recipe, and Undo preserves later program choices. Recognizing the known Borderless1942.exe wrapper, retaining content validation, and resolving receipt-owned Undo paths keep recovery reachable without offering BF1942 recipes to unrelated programs. The saved pending request remains retryable. Nine focused launcher/icon/profile regressions passed.

Profile application must share one complete operation across catalog/local profiles and note snapshots. Notes previously restored settings without installing listed components. Both UI paths now use `Profiles.applyComplete`, which returns explicit partial-result reasons and tracks newly added compatibility components for Undo, preserving earlier installations. The focused component/apply/reapply/Undo regression passed. Cinematic/LAV keeps its separate component Undo. [Investigation](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/launcher-dx8-and-icon-editing-2026-11-03.md).

BF1942 Moongamers menu crash at `0x007fbeb2` was resolved in testing by changing the active profile’s `game.setHardware 1` to `0`; online match joining also succeeded. This establishes a hardware-audio workaround, not its internal root cause or a renderer defect. Optional `bf1942-software-audio` applies it only to BF1942’s safely identified active player profile, preserves unrelated audio settings with key-level Undo, and is captured/applied by profiles. Reapply after changing player profiles. Original diagnostic settings are retained locally. [Evidence and limits](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/launcher-dx8-and-icon-editing-2026-11-03.md).

Final combined verification: 335 tests, 14 optional skips, zero failures; required Wine/IPX production package built and installed through app-only recovery, with strict/deep signature verification. Installed UI shows independent icon editing, BF1942 software sound and reachable display Undo. No live profile or game settings were changed during UI verification. BF2 Spaces input and microphone-Off prompts remain outside this fix.

A built-in compatibility fix must be accepted by both the app and the separate profile catalog validator before users share it. The missing `bf1942-software-audio` catalog ID rejected issue 22 as “unknown fix”. Companion `8005d70` adds it, gives explicit unknown-ID errors and enables revalidation; the issue is now valid and in the published catalog. App CI checks all 13 IDs against the companion source allowlist without executing downloaded code. [Evidence and scope](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/profile-validator-parity-2026-11-03.md).

BF2 native-fullscreen Space-away/back input loss remains unresolved. A deferred focus re-offer candidate passed native safety tests but failed the actual game comparison; minimizing/restoring recovered controls. The tester reported better behavior with BF2’s resizable virtual screen Off and deferred the investigation. The temporary driver and active build/source candidates were removed; no shared focus fix was shipped. Preserve the working Off setting and do not claim the first candidate solved the issue. [Findings and cleanup](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/fullscreen-space-input-2026-11-03.md).

November 4 profile follow-up: an isolated end-to-end run installed all five BF1942 profile components from actual pinned packages and built helpers, applied resolution-only settings, verified matching PE DLLs/receipts and profile capture, then successfully undid the operation with original sound/display settings, program and environment restored. This tests the shared `applyComplete` installation path without launching a game. It supports the missing-component bug fix, not a guarantee that all profiles work with every game. See [verification details](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/launcher-dx8-and-icon-editing-2026-11-03.md).

## Drain deferred work on idle observation (2026-11-04)

A durable setting queue with launch preflight is incomplete if normal session polling never applies work after exit. Use the same protected executor from an independent background monitor, retain active/unknown-session deferral, and recheck activity between operations. Coalesce polls and remember failed request sets to avoid repeated downloads/errors. Pending-control indicators must compare desired values to persisted settings rather than the UI preview, and distinguish host-wide settings from per-game settings. See [idle application](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/pending-settings-idle-2026-11-04.md) for scope, verification and Undo.

## Verify the actual CI toolchain and terminal network errors (2026-11-04)

A local test pass is not evidence that GitHub CI passed. Non-sensitive stage markers localized an older-runner XCTest crash to the pending monitor's async call; replacing default async callback values with nil injection and direct production calls passed the runner's full test step. Keep callback behavior covered rather than removing the test. A nonblocking connect probe must distinguish an immediate terminal refusal from an asynchronous failure notification; checking only select can reject valid synchronous error delivery. The earlier log lacked the initial connect result, so do not present that explanation as retrospectively proven. [Investigation and verification](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/ci-pending-monitor-and-refusal-2026-11-04.md).

## Label actual state, not unexplained development status (2026-11-04)

The installer’s unconditional Preview badge had no behavioral meaning and confused real installation progress. Removed it from the shared header for all installation flows; no state migration is required. See [installer notes](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/nonblocking-installation-2026-11-01.md).

## Scope shared-launcher components to registered game programs (2026-11-04)

A shared prefix is not a reason to block all compatibility components. Resolve a dedicated registered game root and actual PE program, keep receipts and DLL rules on its shortcut, and apply them before DLL search initialization through complete-path routing. Whole-folder removal rules are too strict for games nested inside a client; component validation must instead ensure the client is outside the selected game root. Receipts must keep targeting stable across UI renames. Treat incomplete installs as inactive recovery records, and never export them as working profile fixes. Shared profiles must not redirect game graphics to client settings or restore unrelated shared preferences that they never changed. See [implementation and evidence](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/shared-launcher-compatibility-2026-11-04.md).

## Request platform-specific runners only for platform-specific work (2026-11-04)

A scheduled engine watcher failed before executing any step because GitHub could not supply its hosted ARM Mac. Retrying succeeded. Run version discovery on a general runner and request macOS only for a genuinely needed native build; do not classify runner-capacity failures as product build defects. [Evidence](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/ci-pending-monitor-and-refusal-2026-11-04.md).

## Poll cheaply, rarely in the background, and never on the main thread (2026-11-04)

A 3-second status pass that hashed helper libraries and built file URLs for every process on the Mac cost ~25–40% CPU while idle and competed with games. Ownership tests must be string comparisons against a precomputed real path (remember `/private` prefixes and symlinked apps), hashes must be cached by file identity, and expensive passes should run on change events (app launch/quit, drive mount) with slow background polling. Library scans and anything reading per-game files must stay off the main actor; publish values only when they change. [Measurements](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/space-efficiency-moves-2026-11-04.md).

## Report clone-aware sizes and bound every safety copy (2026-11-04)

Each Wine app's engine is an APFS clone, so allocated size overstates what a game uses (BF2: 2.9 GB allocated, 12 MB unique). Show unique size and the shared part separately. Restore points, roll-back engines and logs need limits and an owner: restore points cannot cross drives, so a move must relocate or replace them, and orphaned sets must be offered for deletion. ExFAT drives with large clusters can multiply small-file games several times; suggest an APFS volume rather than reformatting. [Details](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/space-efficiency-moves-2026-11-04.md).

## A move must update every record that names the old path (2026-11-04)

Saved install progress kept the old app path, so moved games looked unfinished and the installer resumed a stale record; background writers that started before the move recreated a ghost folder at the old path. Moves now relocate install records, maintenance skips games being moved, settings writers refuse to create a missing app, and existing ghosts/records are reconciled. Launchers whose path many records share move with a link left behind instead of rewriting every reference. [Details](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/space-efficiency-moves-2026-11-04.md).

## Controller mouse-event identity (November 10, 2026)

Desktop controller movement must derive event type and button number from the same held button. Previously left+right chose left-drag with right button; middle/extra held buttons produced ordinary moves. `PadMouseEvent` centralizes desktop event construction and tests all 32 held-button combinations plus release transitions, with delta/location/flags checks. No profile migration or installed game modification. This confirms an event-construction defect, not a fix for Overwatch delayed aim or BF1942 click jumps. See [Phase 0 investigation](investigations/controller-overhaul-2026-11-10.md) for architecture, pending manual validation, opt-in route diagnostics and Undo.

## Controller overhaul continuation (November 10, 2026)

Input receipt, event emission and target consumption are separate acceptance gates. The current incremental changes add opt-in process-directed mapped pointer capture (not physical mouse seizure), event marking, captured click ownership, foreground release, callback-independent editor previews, conservative binding-only live updates, persistent key/mouse toggles, button routing and source-aware hold composition. Profile backups precede first new-feature save; old decoded macro timing stays unchanged. Native macOS suppression and virtual controller identities remain unproven. The unchanged HEAD reproduces all four privacy-test failures under denied process inspection; retain unknown-process safety. See the [implementation checklist](investigations/controller-overhaul-2026-11-10.md#progress-checklist) for tested scope, pending software/hardware gates, research, migration and Undo. Experimental headphone motion uses the documented API and starts disabled; no audio, pairing or permission changes were performed.

Sequence cleanup must track as many outstanding down-events as the accepted step count. The previous six-output chord container was too small for a longer sequence: untracked keys survived normal macro completion. The shared macro ledger now accommodates 48 steps and releases in reverse order; eight-key completion/cancellation tests cover the regression. Explicit mapped-only button routing must also disable unbound passthrough, not merely omit a binding. The Wine reload owner now uses the same conservative binding-update API as DesktopPad.

## Live timer ownership and manual capture recovery

Ordinary hold/double/turbo timers should not force unrelated bindings to restart during an edit. The shared binding-update path now preserves unrelated deadlines, cancels changed-input deadlines, and treats identical compiled text as a no-op even during latched output/sequence execution. Turbo off-phase releases previously decremented shared output counts twice; tracking the off phase prevents another input's hold from being released. Regression tests cover both phases, overlapping holds, cancellation and equivalent saves. Manual capture now forgets activation after missing window/permission or rule changes; disabled rules skip repeated window enumeration. See the [continuation evidence](investigations/controller-overhaul-2026-11-10.md#live-timers-and-authorized-mac-inspection-continuation). Remembered controller assignment rows are not proof of a connected device.

## Compatible controller tuning and exact application targeting

Numeric stick/gyro edits can preserve the running engine when output topology and all other compiled lines match. Keep configuration separate from dynamic state: the stick acceleration accumulator was moved into the runtime portion before copying configuration prefixes. Tests verify acceleration, holds, layers, macro/toggle state and next-sample sensitivity. Structural output changes still rebuild safely. Application capture inheritance now requires an explicitly selected canonical wrapper path and an exact generated helper layout; remembered names are insufficient. Canonical path comparison avoids file-URL directory-metadata mismatches. See [implementation and Undo](investigations/controller-overhaul-2026-11-10.md#compatible-live-tuning-and-exact-wrapper-targeting).

## Controller route composition and debounced editor persistence

Selective stick/trigger/gyro routing now shares the C engine with buttons. Native/Both analog contributions use strongest magnitude on a shared output axis rather than summing the same physical input twice; Disabled/Mapped suppress legacy raw fallback where appropriate. Native sensor/device identity must not be promised merely because mapped output is off. Editor persistence now coalesces committed edits for 250 ms while runtime reads pending values immediately. Scope own profiles by canonical persistence-source path, flush before structural profile actions, and reject stale scheduled callbacks to avoid recreating deleted profiles. Exact tests and rollback are tracked in the [investigation](investigations/controller-overhaul-2026-11-10.md#axis-routing-persistence-and-real-pro-controller-receipt). A GUI probe received continuous Pro Controller motion callbacks while Steam and installed Nokcandu ran, despite the CLI probe seeing no devices; keep evidence scoped to the process and actual connection session.

## Controller cleanup ownership and safe profile persistence

Cleanup must cancel input without creating a radial-menu choice, virtual tap or new pulse. Track activating source across toggle/macro/timer outputs, release removed/replaced slots independently, and refuse a pulse if no release timer can be allocated. Sequence wait allocation failure must unwind held outputs. Tests exercise queue exhaustion and unrelated owners. Validate existing profile JSON before replacing it, back up own as well as shared profiles, and never recursively delete an unexpected controller-map directory/link. Report partial map refresh explicitly while retaining saved settings and good map updates. The four earlier privacy failures reproduce at unchanged HEAD under denied process inspection; per-fixture process observations make those tests hermetic without weakening production unknown-state safety. [Evidence, limits and Undo](investigations/controller-overhaul-2026-11-10.md#ownership-recovery-and-test-delivery-continuation).

A window-local target input monitor is useful separately from adapter receipt counters. The new Help input test returns local events unchanged and throttles display to 10 Hz; its isolated preview verified UI event receipt/reset/normal quit without initializing the real library. Preserve the distinction between computer-control events, physical controller receipt and game consumption. Compatible basic stick output changes can now preserve state; keyed/directional/flick/mixed structural changes still use replacement. [Test procedures](controller-overhaul-testing.md).

The test package passed deep signature/plist checks with the new universal helper; selected regression run executed 131 tests with one environment skip and no failures. A clean temporary SwiftPM scratch/native build avoided a denied existing dSYM update. Build-only environment overrides leave normal build/install defaults intact. The staged copy is ad-hoc signed and may need a separate user permission decision; it was not installed or launched against the real library. Existing iconutil failure is a documented nonfatal packaging limitation.

Binding-edit compatibility should depend on actual active owners rather than the mere presence of a macro, pulse or simultaneous timer. Stable binding-table addresses and by-value output stores allow unrelated live edits to preserve original deadlines. Affected owners/peers still use the nonmutating rejection/replacement path. New live continuity/rejection tests passed. [Evidence](investigations/controller-overhaul-2026-11-10.md#unrelated-running-actions-during-editing).

Persistent layer/gyro latches are separate owners from a button's active press outputs. Replacing their activating binding must clear the owned latch after table replacement, while retaining unrelated holds/latches. Before/after regression tests verify base-layer/gyro restoration and captured held-key cleanup. [Evidence](investigations/controller-overhaul-2026-11-10.md#replacing-latched-mode-bindings).

## Toggle discoverability and compatible key-stick updates

Persistent-output support hidden in an Add submenu is insufficient discoverability. The button inspector now exposes Toggle beside While held and explains first-press latch/second-press release; controller-button/trigger output latches share the same ownership/refcounts as key/mouse. Distinguish logical Wine output from native virtual-device capability. Switching a key-stick's codes must release the old codes before copying configuration; overlapping owners must retain their references. Full release must clear gyro activation flags as well as held outputs. Regression/model/backup tests passed, with isolated real-editor UI verification. Optional local timing aggregates and an offline counting-sink benchmark explicitly exclude end-to-end hardware/game latency. [Evidence, migration and Undo](investigations/controller-overhaul-2026-11-10.md#directional-key-updates-visible-toggle-behavior-and-timing-diagnostics).

Local recording decisions are now independently testable: Escape cancels without creating an output and resets modifier state. Monitor lifetime remains a UI responsibility with disappearance cleanup. Automated UI keyboard targeting introduced a click before Escape in the preview comparison; this did not isolate a human starting-click bug. A deferred-install trial did not help and was removed. Keep deterministic recorder tests separate from confounded UI/hardware evidence. Final selected run: 159 tests, one environmental skip, zero failures; sanitized offline engine-update smoke passed.

A staged app is not the running installed app. After explicit install authorization, use the app-only recovery installer, verify executable identity, reopen the exact usual path and check the real editor. The installed Toggle UI is now verified; renewed Accessibility authorization is a separate security-sensitive step. Do not overwrite profile changes the user makes concurrently during UI inspection.

Controller-picture toggle labels must name the actual held output, not just its action category. Reuse the existing output title and effective press-output conversion so explicit toggle metadata and old toggle tokens agree with the inspector. Compact label scaling plus full hover/accessibility text preserves discoverability. [Evidence](investigations/controller-overhaul-2026-11-10.md#toggle-output-labels-on-the-controller-picture).

For this ad-hoc update, a stale macOS privacy entry stayed visually on while AX trust was false. On/off alone did not restore trust; user-authenticated removal/re-add of only the exact installed Nokcandu restored the app's normal Everywhere status. Permission switches alone are insufficient verification—check effective app status afterward. The installed picture's actual Toggle Space label was verified alongside restored trust; hardware acceptance remains separate.

## Signing continuity and real Wine registry fixtures

A configured keychain hidden by restricted execution must fail a build, not silently downgrade it to ad-hoc and lose the user's grants. Reuse the existing signing identity and verify incoming code against the installed requirement. Two changed test binaries have the same certificate-bound DR; full-app/TCC verification remains distinct. Wine persists CurrentControlSet as a registry link: offline edits must resolve its UTF-16 target, not create literal shadow children. Realistic ControlSet002 fixtures exposed the defect; reliable process observation is required before migration. [Evidence and open gates](investigations/signing-routing-sidebar-drives-2026-11-10.md).

Explicit Gyro-off holds now gate separately opted-in head motion and reset its transform during pause. Construct headphone-motion managers only after user opt-in, never merely to render settings or stop a disabled owner. Shared footer layout must reserve physical list space, rather than relying on sidebar inset underdraw behavior.

An explicit native controller choice must outrank automatic profile-driver adaptation. Shared profiles previously forced Xbox even for a game's explicit native selection; change only Automatic's resolution, and disclose that native routing bypasses the SDL controller remapper. Alias repair alone cannot fix a precedence bug. New tests cover a shared profile driver with explicit native plus actual ControlSet migration.

The installed signed app verifies normally and already recognizes Accessibility without a refresh; a restricted codesign verification failure was a keychain-context limitation, not justification to weaken certificate requirements. Installed sidebar/search tests verified section-first ordering, separate footer, Command-F, filtering and clear/reset.


## Scope SDL interception to Wine's caller

The empty native-controller panel was reproducible with real Pro Controller
hardware even after native policy/registry repair. An empty-prefix comparison
separated device access from helper interference: native IOHID plus no helper
registered Pro Controller; the full helper failed without any profile state.
A forwarding-only hook still recursed; stack sampling showed repeated
SDL_WaitEventTimeout_REAL, and scoped tracing showed SDL's own dlsym lookup before
Wine's. Only intercept lookups originating in winebus.so / winebus.sys.so; allow
SDL's internal dispatch and unrelated callers to keep original addresses.
The actual-helper fake-library regression fails the old hook and passes the
caller-scoped fix, including ordinary game processes. The installed real Steam
prefix and actual panel now enumerate Pro Controller 057e:2009 through DirectInput;
an isolated SDL/Xbox comparison also enumerates XInput. Original Steam hardware,
actual buttons/gyro and game acceptance remain separate. Existing running Wine
processes must exit naturally to load the helper update. [Comparisons, migration
and Undo](investigations/signing-routing-sidebar-drives-2026-11-10.md#reproduced-native-detection-failure-and-scoped-sdl-fix).

Actual changed-code updates using the same existing certificate retained effective
Accessibility without another grant. Verify the running executable path: duplicate
workspace app copies can make an otherwise valid UI observation ambiguous.


## Profile-selected experimental input and window receipt

Headphone mapping belongs in a profile's source list. Store optional per-profile
configuration with inherited removal/disable, resolve it before the runtime's
compiled-text early return (head settings intentionally do not alter Wine/C
output), and keep source creation lazy. Old profiles must remain opted out;
first-feature-save backup now recognizes headMotion. General preferences retain
status rather than global tuning. Compatible headphone identity is selected by
macOS, not a fake HID vendor/product. Hardware/audio acceptance remains pending.

A test window can show observed held outputs and ordered receipt transitions to
help users validate toggles/sequences, but focus loss invalidates that observation.
Clearing an observed set must never be presented as proof an OS key/button was
released. Keep bounded local history, no typed-character/global input capture,
and explicit local Copy rather than background logging. [Scope/tests/Undo](investigations/signing-routing-sidebar-drives-2026-11-10.md#preparation-for-user-testing-held-output-receipt-and-profile-headphone-source).


## Original Steam Controller receiver is not an awake controller

USB 28DE:1142 is the original receiver: its keyboard and four vendor interfaces
exist with the controller off. Label receiver presence separately from controller
power/pairing/input and do not advertise observed gyro from that inventory. Normal
Wine Mac IOHID rejects its vendor interface; the Pro Controller native fix does not
establish Valve passthrough. A strict opt-in, original-ID/vendor-usage-only research
patch exposed four receiver HID interfaces to Windows in a temporary engine;
default-off did not. This is a feasibility result, not Steam/profile compatibility.
WINEDLLPATH did not override the built-in engine path; a copied temporary runtime
was needed for a valid comparison. The candidate lacks SDL and must not ship.
No firmware/pairing/mode commands were used. [Evidence and next gates](investigations/steam-controller-2015-2026-11-10.md).


## Field tests: admission and coordinate spaces

Headphone activation is an independent source gate: use physical input/actual engine
layer, retain controller gyro, recenter on admission transitions and inactive samples,
and default old saved sources to Always. Resolve before compile-text equality; head
settings intentionally do not affect C/Wine tokens. Installed UI/195 regression
checks passed; real hold/layer use still needs acceptance.

Validate Wine mouse events in **Windows** coordinates, not the CGEvent's Mac point.
Presentation origin/scale and Retina broke the old learning comparison. Wine 10/11
now expose their own conversion to the helper, including tracked cursor bounds and
restoration. Explicit captured Wine moves should prefer its relative socket: the
raw-mouse hook can swallow synthetic process-posted movement. Retain default menu
behavior and native-client routing. Unknown process scans must block managed driver
refresh. Both drivers and coordinate/header/helper regressions pass; game retests
remain distinct.

A physical Pro Controller emitted stable full-state button fields while DirectInput
flipped hundreds of buttons. Its USB descriptor labels packet counter/battery bits
as buttons; a device-specific Steam reader can still decode the actual raw protocol.
Do not blame a toggle/profile or silently override As itself. Exact-descriptor USB
correction now has a full-SDL reproducible build and bounded native Windows idle
acceptance (375 successful samples/zero transitions in the repeat alongside stable
host input). Exact descriptor and stock-module fingerprints prevent applying a
protocol workaround to unrelated hardware or edited engines. Preserve a verified
original and persistent Undo opt-out; physical mapping/Steam/game acceptance stays
separate. Expanded related tests pass 200 with no failures/skips.
[Evidence, checklist and Undo](investigations/controller-field-tests-2026-11-10.md).

## Original wired Steam HID and headset stick mapping

USB 28de:1102 exposes mouse/keyboard plus a vendor FF00:1 interface. Admit only
that exact vendor interface to Wine; do not broaden keyboard/mouse matching or
confuse receiver slots with controllers. A full-SDL bus successfully opened/read
its actual Windows HID interface and preserved Pro idle stability; this is not
Steam Input/game acceptance. Preserve known-module migration and original recovery.
A passive profile reader avoids speculative device resets; report-stream freshness
must be refreshed by duplicate valid state but never status packets. Distinguish
full packet decoding tests from physically verified controls.

Headset stick control needs attitude displacement from an activation pose, rather
than mouse deltas: remaining turned must keep a key held, and centering must release.
Feed the existing source composer/C engine so physical-axis restoration, layered
key mappings and held radial menus retain their ownership. Keep mouse the legacy
default and neutralize a previous stick source on admission/output/lifecycle changes.
[Evidence and limits](investigations/steam-wired-head-mappings-2026-11-11.md).


## Controller calibration and foreground transitions — November 11, 2026

A foreground PID change must release old outputs, but need not destroy an unchanged mapping engine. Destruction discards measured sensor bias. Retain the engine only when compiled profile/source are unchanged, clear source snapshots and reattach; profile/source/forced changes retain existing rebuild behavior. Actual-engine tests verify bias, old holds/toggles release and renewed motion. This does not establish hardware-stall recovery. See [field-test evidence](investigations/controller-field-tests-2026-11-11.md).


## Verify the actual renderer before applying upstream workarounds — November 11, 2026

BF2's selected Older 3D mode was overridden by an already-installed DirectX 8 compatibility component to a legacy DXVK-Sikarugir 2.3 library. Its actual graphics log lacked the later upstream BF2 focus-loss default even though the ordinary renderer bundle was newer. Inspect effective launch exports, runtime log and option support together. Keep this proven game-specific compatibility setting scoped and opt-in, preserve explicit options, and distinguish a supported candidate from verified gameplay. [BF2 evidence and tests](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/bf2-deployment-menu-2026-11-11.md).


## Compatibility receipts must survive maintenance and queued edits — November 11, 2026

Live BF2 verification caught an Installed receipt whose owned setting disappeared in a later generated settings write. Read current disk configuration before automatic launcher/helper regeneration; preserve installed component requirements when applying an older queued full-custom edit. Reconcile only known receipt-owned keys and retain manual-launcher hash protection, running-session checks and explicit component Undo. Actual queue/installation/stale-snapshot/repair/Undo regressions pass. Final live flag and launcher append survive restart and Play. [Evidence and limits](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/bf2-deployment-menu-2026-11-11.md).


Legacy BF2 transport follow-up: supported option names do not prove support for inline DXVK_CONFIG. This installed Sikarugir fork requires DXVK_CONFIG_FILE; actual D3D9 initialization confirmed the file and exact BF2 section are parsed. The component now uses a journal-owned scoped file and Windows path, with explicit-user-file conflict refusal. Foundation can leave parent symlinks unresolved for nonexistent leaves: resolve the valid directory before constructing a new settings filename, while separately refusing leaf links. See the superseding BF2 evidence above.


Preserve owned environment/DLL requirements at the central ordinary save boundary as well as stale-snapshot callers; otherwise a new or overlooked writer can drop installed component keys again. Explicit component Undo bypasses that narrow safeguard, and non-environment config fields retain their prior semantics. Full 589-test suite passes with 19 documented optional skips. BF2's selected DXMT mode actually loaded WineD3D/OpenGL for its D3D9 game process; use actual module/log evidence for renderer comparisons.

### Preserve the stock controller runtime dependency

Wine's controller bus dynamically loads SDL by configured SONAME. An engine can contain both an obsolete unversioned SDL2 and a newer versioned SDL2 compatibility runtime. Header detection and “SDL enabled” do not establish the right runtime. Match the stock module dependency, validate the actual install name and generated configuration, and test isolated Windows enumeration with connected devices before packaging. The wrong library produced an Apple Pro alias and omitted converted Pro/Steam XInput slots. [Controlled comparison, scope and Undo](investigations/controller-priorities-2026-11-11.md).

### Mouse buttons must share the movement coordinate contract

Wine's ordinary Mac mouse-button handler adds absolute movement. A controller-relative movement followed by a CGEvent at the frozen Mac pointer therefore jumps even when button-event deltas are zero. Use a capability-gated button-only Wine queue path, preserve physical mouse behavior, and pin release to the down's process/window. Compile/test the actual patched handler, including all buttons and invalid encodings, rather than testing a duplicate formula. [Contract, evidence and pending game checks](investigations/controller-priorities-2026-11-11.md).

### Import profile layers transactionally

Layer actions can reference inherited macros and menus, and names/IDs can collide in another profile. Copy explicit settings into a fresh layer, recursively clone dependencies with new IDs, rewrite self references and reject missing dependencies or capacity overflow before replacing the profile. Never partially edit the destination on an import error. [Scope and tests](investigations/controller-priorities-2026-11-11.md).

### Original Steam Controller needs a reversible mode lease

Passive full-state receipt does not disable firmware desktop mapping or enable sensor reports. Query selected settings first; a measured original USB controller had lizard mode enabled and IMU disabled. A bounded query/write/read-back/restore trial verified a volatile handoff without resetting mappings. Keep the original per connection, verify the applied mode, restore only while it still matches, and fail closed rather than injecting alongside an unverified desktop mode. Keyboard duplication remains an independent acceptance gate until retested. [Evidence and limitations](investigations/controller-priorities-2026-11-11.md).

### Trackball uses contact displacement and a separate momentum clock

Treating pad position as joystick velocity causes continued turning under a stationary finger. Relative pad modes must anchor each contact and integrate finger displacement. Trackball momentum starts on lift, decays by elapsed time, and cancels on renewed contact/focus/source loss. Finger-up reports are status updates, not new lift events: they must neither reset the integration clock nor repeatedly apply the lift timeout. A cadence-equivalence/heartbeat regression caught both conditions before shipping. Both pad preview and runtime share the processor, and mouse mode removes the right-pad joystick-axis contribution to prevent double conversion. [Tests, migration and handoff](investigations/controller-handoff-2026-11-11.md).

### Verify the executable and exclude competing controller owners

Installed/development macOS apps sharing a bundle ID can confuse UI selection, leaving a development process alive when the installed copy quits. Verify the actual running executable, not only LaunchServices/app name. Original-controller mode leases additionally need a kernel lock shared by updated copies; otherwise two sources can overwrite the same recovery receipt or restore while another reader is active. Keep lock FDs close-on-exec and reject symlink paths. [Observed competing-copy incident and handoff](investigations/controller-handoff-2026-11-11.md).

### Estimate trackball launch from motion history, not the last derivative

A real original-controller swipe capture showed the last two contact samples reversing X and jumping Y before touch-up. Ignoring zero touch-up coordinates alone cannot prevent this. Use a robust recent velocity estimate for momentum while keeping direct finger movement immediate; preserve a measured regression fixture and distinguish corrected coast from remaining pre-lift coordinate noise. Touch activation should be an explicit engine gate, with gyro-off holds/native routing still authoritative and immediate neutralization on release. Transient haptic commands need per-pad pacing shared by preview/runtime and bounded bursts rather than persistent controller reconfiguration. [Evidence and acceptance limits](investigations/controller-handoff-2026-11-11.md).

### Separate haptic cadence, texture and notification policy

Strength alone cannot tune trackpad feedback: repeat rate and within-burst spacing affect different sensations. Keep both bounded and shared across preview/runtime, preserve absent-field defaults, and explain that a single test burst cannot demonstrate movement cadence. Gyro touch gating can change state frequently, so provide an independent gyro-note preference without suppressing layer/calibration feedback. User confirmed corrected fling direction, right-pad feedback and touch-only gyro; new pulse feel remains a subjective acceptance check. [Final tests, migration and Undo](investigations/controller-handoff-2026-11-11.md).

### Match feedback to emitted travel, not report frequency

Speed-linked trackpad feedback should integrate cursor-output distance, with a bounded pending pulse and a separate maximum rate. Counting input callbacks makes feel depend on report frequency; accumulating an unbounded backlog produces buzzing after motion ends. Preview must not count the same travel alongside the active desktop source. A per-pad fixed-cadence fallback preserves the earlier option. Tests cover slow/fast travel, bounds, isolation, idle/reset and zero motion; actual new feel remains a hardware acceptance gate. [Installed behavior and Undo](investigations/controller-handoff-2026-11-11.md).

### A wireless receiver slot is not a controller identity

The original 1142 receiver exposes four vendor channels even with the controller off. Select only after a full settings reply and verified capture, keep callbacks per channel, and separate radio disconnect from USB removal. The receiver registry entry survives remote replacements, so do not replay a saved wired-style lease into a later radio session. Bound pending-radio feature retries and move haptic writes off the input thread; serialize restoration after queued output. Actual receiver receipt, mode restore, installed off/on state and user aiming/haptic/typing acceptance are recorded in the [wireless investigation](investigations/steam-wireless-profiles-2026-11-11.md). BLE and native Windows Steam discovery remain separate.

### Keep profile presentation local and control columns consistent

Controller family labels are profile metadata, separate from routing and base-profile mapping inheritance. Falling back to connected hardware for old JSON is safe; copying one legacy hardware-name preference into every profile is not. Shared fixed-width settings slots must align their intrinsic controls to the trailing edge. Installed Display/Performance panels and independent Steam/Overwatch label choices were checked; see [scope, tests and Undo](investigations/settings-profile-labels-2026-11-11.md).

### Verify wireless ownership beyond report receipt

Vendor reports can continue after a receiver-connected controller returns to desktop mode. Stream receipt alone is not proof of capture. Verify the selected settings away from the input loop, recapture only the exact measured baseline with bounded retries, and pause on unknown ownership. Recovery across remote wake requires the remote identity, not the persistent USB receiver slot; store only its digest and verify before restoration. A controlled mode-loss trial failed with timeout-only recovery and passed with the ownership check. Preserve that negative result. [Hardware evidence and remaining typing issue](investigations/steam-wireless-profiles-2026-11-11.md).

### Separate coast errors from direct sensor wobble

A measured vertical swipe rolled laterally at the outer pad boundary before release. Its old coast estimator launched sideways; using the approach window for short boundary dwells corrects that fixture without hard axis locking. Optional per-axis spatial hysteresis addresses tiny direct wobble and preserves zero/raw behavior. User acceptance was with changed X/Y tuning too; do not attribute every improvement to a single filter. [Measured regression and acceptance](investigations/steam-wireless-profiles-2026-11-11.md).

### Separate contact feedback from movement feedback

A pad can confirm finger contact without moving the cursor. Track rising contacts independently for each side, including while feedback is disabled, and emit a finite pulse rather than a held rumble. Share preview/runtime ownership and the existing cancellable radio sender; do not queue a delayed buzz behind motion. Optional strength fields keep old profiles off. User confirmed one pulse on each stationary right-pad touch over the original receiver; full 630-test suite passed. [Evidence, scope and Undo](investigations/steam-wireless-profiles-2026-11-11.md).

### A click that jumps: find out whose click it is first

Three different things moved the game's cursor on a click, and they looked identical. A controller click delivered as a Mac event carried the Mac pointer's position; a physical click during raw capture carried the frozen pointer's position; and the Steam Controller's click was the controller's own built-in trigger action, a real mouse click that no profile had mapped. Before changing delivery code, read the saved profile: if nothing maps that button to a click, the click is the device's. Pads NONE and lizard mode off do not clear the original Steam Controller's built-in *button* actions; those are digital mappings (clear 0x81, defaults 0x85). [Evidence and limits](investigations/controller-click-jump-and-polish-2026-11-11.md).

### Relative input leaves the Mac pointer behind — every reader of it must know

Wine asks the Mac driver for the cursor position after 100 ms without input, and the driver answers with the Mac pointer. Any path that moves Wine's cursor by relative events (controller mouse, raw capture) must tell the driver the pointer is stale, or polling games snap back to it. Keep one flag in the driver, set by whoever posts relative movement and cleared by the first real pointer move, rather than estimating the game's cursor in the helper.

### Smooth by speed, not by dead band

A per-axis dead band steadies a resting finger but must be crossed twice on every change of direction, which users feel as resistance. A low-pass whose cutoff rises with speed removes the same wobble with no distance to push through. Ease movement in for the first 30 ms of a touch: the contact patch is still growing. Match Valve's 15° pad rotation before judging "straightness".

### Don't ask macOS who is in front on every controller report

A CPU sample of the installed app with a Steam Controller profile active (about 15% of a core) showed `NSWorkspace.frontmostApplication` as the largest single cost: the controller runtime asked on every report and every 4 ms tick. The answer is now kept, replaced on app activation and re-asked at most four times a second. Controller mapping still runs on the main thread, so anything slow there delays input; automatic library rescans therefore run only when Nokcandu comes to the front with nothing running, at most once a minute, at background priority, and leave the window alone when nothing changed. Re-measure after installing before claiming a figure.

### "Background" on macOS throttles network and disk too — never apply it to a process the game depends on

`PRIO_DARWIN_BG` is not just a low CPU priority. Putting every store client in the background while a game is in front also throttled the client the game belongs to, which an online game talks to throughout a match. Decide by Wine environment: the game's own client stays normal, others step back. Give wineserver an explicit high QoS; it serves every thread of the game and inherits nothing from them. [Evidence and what is still unconfirmed](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/investigations/online-play-and-shader-stutter-2026-11-12.md).

### Replay the pad's own reports before tuning filters

"The trackpad hooks and stops mid-move" was not the pad angle (the first guess, ruled out in testing). A three-minute passive recording of the right pad (Tools/controller-probe/steam-pad-release.swift `--all-samples`, 1,771 reports at ~8 ms), replayed through `PadSteamTrackpad` under each setting, showed no direction reversals but stalls: with the user's steadiness 1.58 px and default Smoothing 0.4, up to 4 consecutive empty reports mid-swipe and 130 px of lag; with steadiness out, 2 and 56. A per-axis dead band combined with a low-pass catches most small reports. Smoothing now supersedes steadiness. Measure with a recording before changing feel; keep raw recordings out of git.

### A 32-bit game on a 64-bit renderer: watch for host pointers

dgVoodoo2 (32-bit D3D9 → D3D11) on DXMT crashed BF2 reading garbage high addresses, with a 64-bit host pointer next to them on the stack. In WoW64 the 32-bit side must only ever receive memory below 4 GB; a translation layer that hands back host memory fails only when something actually reads it. Check the stack for full 64-bit values before blaming a game or a configuration. [Details](https://github.com/seastwood/Nokcandu-Launcher/blob/main/docs/compatibility-fixes.md).

### A client certificate on macOS without the keychain

GameStream hosts authenticate clients by a self-signed certificate. URLSession and Network.framework only take a `SecIdentity`, which on macOS means importing the private key into a keychain (and prompts). Streams does its few HTTPS requests with Mbed TLS instead (`nk_http.c`), keeps the key in a mode-600 file, and pins the host's certificate from pairing. Test the protocol against a fake host before a real one: the PIN exchange (steps 1–4) is plain HTTP and fully checkable in a unit test. [Streams](streams.md).

### One mapping engine, many destinations

Profile passthrough to a stream didn't need a second mapper: `DesktopPad` already turns a controller into controller, key and mouse output. While a stream window is key, it uses the stream's profile and its output sink goes to the stream (`StreamPadRoute`) instead of macOS. Route at the sink, not by copying the engine, so every profile feature (layers, gyro, Steam trackpads, menus) reaches the new destination at once.

### Never hold a lock across a call that waits for your own callback

The stream froze Nokcandu because the decoder held its lock while calling `VTDecompressionSessionDecodeFrame`, and VideoToolbox's output handler (which DecodeFrame can wait for) took the same lock; the display refresh on the main thread then waited forever. `sample <pid>` showed it at once. Give shared output state its own small lock that the callback and the main thread use, and keep the caller's lock off the callback's path. [Streams](streams.md).

### Library major versions change defaults silently

moonlight-common-c's Mbed TLS path assumes 2.x, where `mbedtls_cipher_setup` set PKCS #7 padding. In 3.x it doesn't, so AES-CBC decryption failed on every packet while AES-GCM (no padding) worked. Test a vendored library's call sites against a standard vector, not only the library itself.

### A controller identity is a protocol, not a name

Giving Wine's generic gamepad a Switch Pro's IDs would make it worse: Pro-aware software (SDL's HIDAPI driver) reads the Pro's 0x30 reports and sends it commands, and a generic 15-byte gamepad answers none of them (checked in Wine: "Nintendo Switch Pro Controller", no replies). The working identity imitates the protocol: the Pro's descriptor, its reports, and replies to its handshake, device info and flash reads. Xbox is the exception only because Wine's own reports already have the Xbox layout. Check from the Windows side with a small HID probe, not by reading IDs.

### A test that edits user files must refuse to run without its backup

A restart cleared the scratch folder that held a game's profile backup; the next identity check couldn't restore, and left two test lines in the profile (caught and removed, verified by the original's hash). Test scripts that touch a user's files now copy the file, compare the copy, refuse to start otherwise, and restore in an exit trap. Keep the original's hash somewhere that survives, and check it afterwards.


### A stream window is a "Mac game" for keyboard layouts

Key remapping for streams reuses the Mac-game path (`hidutil` UserKeyMapping with the active marker for crash recovery), keyed on the stream window being key rather than on the frontmost app. The frontmost-app watcher must not restore the mapping while Nokcandu itself is in front with a stream layout applied, or the two fight. [Streams](streams.md).

### Ask for full screen until it happens

`NSWindow.toggleFullScreen` is ignored, with no error, when called right after `showWindow` before the app is active, or during another full-screen transition. Ask, then check `styleMask.contains(.fullScreen)` after the window delegate's transition callbacks and ask again. [Streams](streams.md).

### Name the display, don't inherit it

A window opens on whatever display AppKit picks (the saved frame, or the main screen), and a dummy plug or virtual display counts. Anything sized from "the screen" must choose the display explicitly and store a stable ID (`CGDisplayCreateUUIDFromDisplayID`; `NSScreenNumber` changes between connections), with a fallback when it's gone. [Streams](streams.md).

### One bad value must not empty the controller library

November 13, 2026: every controller profile disappeared. The file was intact (nine profiles), but one binding in "Steam Controller 2" held `pad:lptap`: setting the left trackpad tap to Tap/Hold filled its tap with the input itself, which the encoder wrote and the decoder rejects (a virtual input isn't an output). `profiles()` decoded the whole array with `try?`, so one bad value showed as an empty library; the save guard (refuse to save over an unreadable file) kept the data safe. Fixed centrally: the library and a game's own profile read leniently when strict reading fails (an unknown output becomes Nothing, the original is kept once as `controller-profiles.json.unreadable-backup` / `pad-own.json.unreadable-backup`), saving over a file needs it to read at least leniently (not-JSON still refuses), the encoder writes "none" for any output that wouldn't read back, and Tap/Hold no longer seeds a virtual input's tap with itself (`isVirtual`, not only stick directions). Existing installs recover on the next start with no migration; Undo is the backup file. Tests: `ProfileLibraryResilienceTests`; checked against a copy of the affected file (all nine load).

### Windows commit checks see macOS's growable swap

Wine 11 on macOS reports available commit (`GlobalMemoryStatusEx.ullAvailPageFile`) as free + inactive pages plus unused swap from `vm.swapusage` (`dlls/ntdll/unix/system.c`, `get_performance_info`). macOS swap grows on demand, so a 16 GB Mac with 4 GB of swap (0.7 GB free) reported about 4 GB, and Trackmania warned "free up at least 5.0 GB … page_file/committed memory" (November 13, 2026). Replacing `ntdll.so` is not an option: the engines are Sikarugir builds with msync patches that a stock 11.0 `ntdll.so` lacks. The Wine helper (`Resources/rawmouse/commit-memory.c`, in `nokcandu-rawmouse.dylib`) interposes `sysctl` for `CTL_VM/VM_SWAPUSAGE` only and reports swap able to grow to the size of RAM, never into the last 10 GB of free disk on the swap volume, never less than macOS reports — like Windows' system-managed page file. Physical memory figures are unchanged. Applies to every Wine environment when Nokcandu next starts (it refreshes the helper), and to processes started after that (quit Steam or the launcher first). Undo for one environment: `NOKCANDU_MACOS_SWAP=1`. Test: `Tests/BuildScripts/test_commit_memory.py` (the model, and the built helper injected into a probe). Not yet confirmed in Trackmania.

### Find which half runs the profile before debugging a mapping

A profile runs in two places: Nokcandu (keys, mouse, Mac apps) and Wine's controller driver inside the game's environment (what the game sees as a controller). When a controller-side mapping (gyro as a stick, a remapped trigger) does nothing in a Windows game, first check that the driver half is active: `SharedSupport/nokcandu/pad-active` names the game's pid and map while it's in front, and `pad-status` is written every 2 s while a profile runs there. Missing both meant "Use a Profile Everywhere" had switched the driver off (now fixed; see controller-capabilities). Separately, Wine silently drops rumble for a controller whose SDL driver fails the opening rumble probe; Nokcandu's helper now covers that. [Controller capabilities](controller-capabilities.md).

### One source per controller in games

A profile whose input Nokcandu reads itself (the Steam Controller read directly) and Wine's driver running a profile on the same physical controller through SDL see different inputs, so running both gives the game a controller mapped twice, differently. The rule: whichever half reads the controller is the only one that produces it for the game. For directly read controllers that is Nokcandu, feeding Wine's driver over a socket while the raw device's input is dropped (`source steam`, `PadFeed`). When adding a new input source, decide which half owns it before anything reaches the game. [Controller capabilities](controller-capabilities.md).

### Judge a resting finger against the pad's own noise

November 13, 2026: with the right Steam Controller pad as a trackball (smoothing and steadiness at 0), a still thumb sometimes jiggled the cursor and buzzed the movement haptics continuously; a replug didn't help. A read-only recording of the pad (125 reports/s) showed the readings scattering about 0.003–0.0045 of the pad (single readings up to 0.014) under a still thumb, in steps of 66 and 98 of 65,536, before and after a replug: the pad's normal noise under some thumbs, not a firmware fault. `PadSteamTrackpad` decided "resting" from an instant speed, which that noise kept above `restSpeed`, and the trackball also waited for its own momentum, which the noise kept alive; the raw noise reached the cursor (±8 px per report at the user's sensitivity) and its haptics shook the pad further.

Now: resting is judged on the average position over 80 ms windows (noise averages out, movement doesn't) and the momentum condition is gone. Leaving rest stays instant: one reading beyond `noiseMultiple` (5) times the pad's current scatter (measured around the finger's straight-line path, so the start of a movement doesn't count as noise) releases the cursor on that report. On a quiet pad that is the old 0.008 landing distance, so responsiveness is unchanged; the bar rises only on a noisy pad, capped at 0.03. Movement itself is never averaged: once moving, readings go to the cursor as before. The tester asked explicitly for no added latency. Tests replay a 4.4 s slice of the recorded thumb (`RestingThumbRecording`, `RecordedRestingThumbTests`: 5.5 px per report before, under 0.2 now), plus a synthetic wobble, a start-from-rest check (under 50 ms), and the existing feel tests unchanged. Rejected: a fixed higher threshold (delays every small start), and an 80 ms or 4-report average for leaving rest (cost 1–2 reports of each slow start; failed the existing feel tests). Applies to every pad set to trackball or trackpad mouse, in every profile. The tester confirmed the cursor holds still under a resting thumb.

### Filter a moving finger by how noisy the pad is, with a cutoff that opens with speed

November 13, 2026: once the resting thumb held still, the cursor still jittered while the thumb moved (same controller and profile: trackball, Smoothing 0). Findings from the same recording (`docs/investigations/data/steam-right-pad-2026-11-13.txt`):

- The scatter around the finger's path is the same moving as resting (per axis about 0.002 x / 0.003 y of the pad at every speed up to 1 pad/s), and its autocorrelation shows no period near the movement haptics' 12.8 Hz. The cursor is still at rest, so no movement haptics fire there: the haptics are not the cause, and the noise is the sensor's, close to white. At the user's sensitivity that is 7–8 px of difference from one report's step to the next.
- White noise can be low-passed; the cost is lag, which matters as a distance. A slow finger can trail by 10 ms and be 1–2 px behind; a swipe can't.

`PadSteamTrackpad` now keeps a running estimate of the pad's noise (`noiseLevel`: the scatter of the last 80 ms around a straight line, averaged; it rises five times slower while the finger moves, since a curving swipe also scatters briefly) and filters movement in proportion: nothing below `quietNoise` (0.0008, so a quiet pad and every earlier synthetic test stay exactly raw), fully from `noisyNoise` (0.002). The filter is One Euro-style: a low-pass at 4 Hz plus 80 Hz per pad-width/s of finger speed, where the speed is counted beyond what the noise alone reads as (60 × the noise level; the pad's noise by itself read as 0.4–0.5 pad/s and would have opened the filter). The Smoothing setting uses the same corrected speed, which is why it used to do little on this pad; whichever of the two is stronger applies. It applies to both pads, trackball and trackpad mouse, every profile, with no setting and nothing to migrate; Undo is not needed for stored data (profiles are untouched).

Measured on the recorded movement (`MovingThumbRecording`, `MovingThumbTests`): step-to-step jitter on slow movement (under 0.5 pad/s) 11.6 → 3.8 px per report; on faster movement 12.4 → 10 px, where each step is 5–35 px. A 2.5 pad/s swipe on an equally noisy synthetic pad is under 12 px (sensitivity 1000; about 2 ms plus noise) behind when it stops, and never overshoots. In the offline comparison the lag was about 9 ms below 0.2 pad/s (1–2 px), 6 ms at 0.2–0.6, 3 ms at 0.6–1.5 and 1 ms above.

Rejected, with numbers in `docs/investigations/steam-pad-moving-jitter-2026-11-13.md`: a plain low-pass (15 Hz: 10 ms at every speed, 26 px behind a swipe); straight-line prediction (least-squares endpoint or alpha-beta: no lag at constant speed but 11–32 px overshoot when a swipe stops); the classic One Euro speed estimate at 1 Hz (slow to open on a swipe: 7 px behind); a median of three. Not tried: the controller's own `SETTING_SMOOTH_ABSOLUTE_MOUSE` (would mean writing an untested setting to the controller). The tester confirmed the jiggle is gone and movement is smoother (in a stream; the Mac pointer was still choppy for the separate reason below).

### A posted pointer move isn't visible at once: don't mistake the old position for someone else's move

November 13, 2026: with the trackpad filter in, the tester found movement smooth in a stream but choppy on the Mac desktop. A read-only recording of the pad's reports next to the pointer's position polled every 0.5 ms showed the pointer jumping forward by the trackpad's step on each report and back again about 0.6 ms later, leaving only a step of a pixel or so (795 of 2,921 pointer changes came within 2 ms of the one before). The profile also aims with the gyro. `DesktopPad.move` keeps the pointer's exact position between moves and starts afresh from the real position when something else has moved the pointer, which it recognised by the real position being more than 2.5 px from its own. macOS shows a posted move about half a millisecond later, so the gyro's move in the same report read the position from before the trackpad's move, took that for a foreign move whenever the trackpad's step exceeded 2.5 px, and posted from the old position: the trackpad's step was overwritten. A stream takes relative steps, which simply add, so it was smooth.

Now `PadPointerContinuity` (NokcanduCore) also accepts, for 30 ms, the positions macOS may still be showing: the ones Nokcandu posted just before and where the pointer was seen before them. A position first seen longer ago than that no longer counts, so a pointer macOS holds at an edge isn't pushed beyond it; the real mouse, an app warping the pointer and a 0.25 s pause still start afresh. This affects every source that moves the Mac pointer through `DesktopPad.move` (trackpads, gyro, sticks, DualSense touchpad) whenever two of them move in the same few milliseconds or one moves faster than macOS shows it; games fed through Wine's socket and streams were never affected. No settings or stored data change. Tests: `PadPointerContinuityTests` (two sources per report with a 0.6 ms display delay, sub-pixel steps, foreign moves, a held edge). The tester confirmed the Mac pointer is smooth with the installed build.

### Gyro drift: a hand is not a table, so correct it from five quiet seconds, silently

November 13, 2026. The tester asked for drift to be corrected much sooner ("start after not sensing movement for like 5 seconds"), without notes on screen all the time, and reported that a good calibration was sometimes lost again. How it worked: an automatic measurement needed the controller "put down" (readings changing by under 1 degree/s between reports for 1.5 s), averaged the next 1.5 s, ran at most every 30 s, and showed a progress bar and "Gyro calibrated" each time; the resting reading lived in the profile engine and was discarded whenever the engine was rebuilt.

Evidence: 300 s of the user's Steam Controller, hand-held (`docs/investigations/data/steam-pad-gyro-in-hand-2026-11-13.txt`, gyro columns × 2000/32768 = degrees/s). The true drift was about (+0.4, −0.6, +0.3). In a calm hand the change between reports stayed under 1 degree/s for seconds at a time, so the hand passed for "put down", while 2 s averages wandered about 1 degree/s from the true drift (one calm 2 s window averaged +1.35 on x). So the quick measurement itself replaced good readings with worse ones: the "randomly lost" calibration. A 3 s rule tried offline accepted a window 1.3 degrees/s off; a 5 s stretch whose half-second averages agree within 1.2 degrees/s accepted only good values (one in that recording, within 0.1–0.2 of the others).

Now, in the shared engine (`padengine.c`, so also inside Windows games):
- **Quiet tracking**: whenever nothing has moved for 5 s (in the hand or put down), the average of those 5 s becomes the resting reading, and again for each further 5 s. "Nothing moved": every reading within 8 degrees/s of the current resting reading and within 5 of the stretch's average, no jump of 6 between reports, the half-second averages within 1.2 of each other on every axis, and gravity (the accelerometer, now always passed to the engine) within 2° of where it pointed at the start, which tells a slow steady tip from drift.
- The quick put-down measurement only gives the first resting reading; it no longer replaces one.
- Automatic measurements show nothing while they run, and a note only for the first one or a correction of 1 degree/s or more. The existing setting still turns those off; a calibration you ask for shows as before.
- `DesktopPad` carries the resting reading over when the engine is rebuilt (`pe_calibration_get`/`pe_calibration_set`): another profile for the app in front, an edited profile, a stream starting.

Known limit: a perfectly even turn about the vertical (which gravity can't show), under 8 degrees/s for a full 5 s, would be taken for drift; the next quiet 5 s corrects it. A Windows game's own engine (controllers not read by Nokcandu itself) still starts without a resting reading each time the game starts. Tests: `GyroQuietCalibrationTests` (hand tremor with changed drift corrected in 5 s and announced once, a small correction silent, a calm 3.5 s slow turn ignored, uneven and tipping turns ignored, first measurement and carry-over, automatic off), `PadCalibrationKindTests` updated. No stored data changes; profiles' "automatic calibration" switch keeps its meaning. Not yet confirmed by the user.

Added the same evening: once there is a resting reading, the quick put-down measurement may still replace it (after 1 s of stillness, at most every 5 s), but only if every reading of its 1.5 s stayed within 1 degree/s (`TABLE_RANGE`; the calmest recorded 2 s in the hand spanned 1.6–2 per axis) and gravity didn't move by 2°. So a controller put down is corrected in about 3 s and one held still in about 5. An existing test (`GyroDriftRecoveryTests`: a bad first measurement corrected by the next rest) failed without this.

### An update must come from the signer of the running app

November 14, 2026 (from a first security survey after a repository scanner's report was linked publicly). The updater checked the DMG against the SHA-256 GitHub publishes for the asset, that the app inside has an intact signature (`codesign --verify --deep --strict`), and its version. None of that says who made it: a tampered release on the account would have been installed. `AppUpdate.install` now also requires the new app's signing certificate (leaf, compared byte for byte, `AppSigner`) to be the running app's. A running development build (ad-hoc, no certificate) has nothing to compare with and updates as before; an ad-hoc or unsigned update never replaces a signed app. A refused update says so and points to the Releases page for a manual install, which is also the path for a deliberate change of signing identity (for example to Developer ID) and for rolling back to a release signed differently. Verified November 14, 2026: the published 0.12.18 and 0.13.0 DMGs (each matching its published SHA-256), the installed app and a local build all carry the same "Nokcandu Signing" certificate (SHA-256 of the DER `6c6f93ad…cf470ee`), so the check passes for existing users. The CI signing secret must stay the same for this to keep holding. Tests: `AppSignerTests`. Rest of the survey, not yet acted on: the game input sockets in `/tmp` (same-user only; move to Application Support), and telling users that VBAN is unencrypted and that clipboard sync sends the clipboard automatically. Not surveyed: the vendored streaming and crypto code, host reply parsing, store clients, the Wine helper library.

### Release notes for every version an update skipped

November 14, 2026. What's New showed only the notes of the version being installed (`release-notes/v<version>.md`, copied into the app as `WhatsNew.md`), so someone updating from 0.12.15 to 0.13.1 never saw 0.13.0's notes. The app already records the last version whose notes were seen (`whatsNewSeen`). Now `build-app.sh` also copies every notes file into `Resources/ReleaseNotes/`, and after an update the window lists each version newer than the last one seen, up to the running one, newest first under its own heading, ten at most (`ReleaseNotesSelection`, limit chosen by the user), with a line pointing to All Release Notes when older ones were left out. Help → What's New, and an update of one version, show the running version as before. `###` subheadings in notes are now drawn as subheadings (they appeared as literal text). Existing installs: the first update to a version with this change shows everything since their recorded version. Tests: `ReleaseNotesSelectionTests`. The window with several versions has not been looked at on screen.

Follow-up (December 24, 2026): updating from 0.16.11 to the first full 0.17 release would have listed five notes (0.17.1, 0.17.1 beta 1, 0.17.0 beta 1 and the never-released 0.16.12 and 0.16.12 beta 1), repeating the same features and repeating beta-only install advice. A full release's notes already cover its betas, so when the running version is a full release `ReleaseNotesSelection` now lists only full releases; a beta still lists the betas before it. Notes for versions that were never tagged (0.16.12, 0.16.12 beta 1) were removed. Scope: What's New after an update, in Nokcandu and Nokcandu-Launcher. Migration: none. Undo: revert the filter; the window then lists betas again. Test: `ReleaseNotesSelectionTests.testAFullReleaseLeavesOutBetaNotes`.

### No built Windows program in the repository

November 14, 2026. `Resources/bonjour/nokcandu-bonjour-service.exe` (the stand-in for a game's Bonjour service) was kept as a built file, which a repository scanner flagged and which nobody could check against its source. It is now compiled at build time by `Resources/borderless/build.sh` with the pinned Zig, like the other Windows helpers. Verified: the old and new programs have the same type (PE32+, console), the same imported libraries and service functions, and each, registered as a service in a fresh Wine 11 environment (`sc create`, `net start`, `sc query`, `net stop`), started, reported RUNNING, stopped and reported STOPPED. Not tried: a Blizzard game with it. Also for the scanner: test helpers named `compile` renamed, and test scripts pass their shell text on standard input rather than with `bash -c`.

### Sockets shared with a game go in a folder only the user can enter

November 14, 2026 (second item of the security survey). The Wine helper (`padmap.m`) listened on `/tmp/nokcandu-pad-<uid>-<pid>.sock` and `/tmp/nokcandu-padfeed-<uid>-<pid>.sock`, and left a `.sock.buttons` note next to the first; Nokcandu sent controller mouse movement, clicks and fed controller input there. Only the same user could write to those sockets, but `/tmp` is shared by every account on the Mac: another account could create a socket's name first (the game's process number is guessable) and receive what Nokcandu sent, or keep the helper from listening. Now both sides use `/tmp/nokcandu-<uid>/`, created 0700, and each checks before use that it is a real folder (not a link), owned by the user and closed to everyone else (`pad_socket_dir`, `PadSocketFolder.isPrivate`); otherwise no socket is made. Application Support was rejected: a socket path is limited to 103 characters, which a long account name exceeds. Migration: Nokcandu still tries the old `/tmp` name second, for a game started before the update and still running (`PadSocketFolder.candidates`); leftovers are cleaned in both places. The fed-controller socket's path is read from the environment's `pad-feed` file as before. Scope: every Windows game with controller profiles or the controller mouse. Tests: `PadSocketFolderTests`; `test_pad_feed.py` runs the built helper and checks that its socket is in the private folder, that the folder is the user's and closed to others, that a message sent there arrives, and that the socket is removed afterwards. The pointer socket uses the same path function but is only made inside a real game; the tester confirmed on November 14, 2026 that a controller works in a game with this build. Also from the survey: the Share the clipboard and VBAN microphone settings now say what they expose (the clipboard is sent on returning to the stream; VBAN is unencrypted).

### A window switch lets go of outputs, not of the controller's own state

November 13, 2026: "why does my controller's layer change when I switch windows?" On a change of the app in front, `DesktopPad` called `pe_release_all`, which ends everything held or toggled into the old app and also cleared the layer switched on with a layer toggle and the gyro's on/off toggle. Now a focus change (and a change of capture target) calls `pe_release_outputs`: the same release, but toggled layers and the gyro toggle stay; a held layer button is picked up again from the next report as before. `pe_release_all` (sleep, no controller left, engine teardown) still resets them. If the app in front has a different profile, the engine is rebuilt and starts on its base layer, as before. Also: `PadSteamTrackpad.reset()` (called on each focus change) keeps the pad's measured noise level, so the first second after a window switch is filtered too. Test: `PadFocusKeepsLayerTests`. Not yet confirmed by the user.

### The first-run welcome offers all three parts of Nokcandu; only Games needs Rosetta and the engine

November 14, 2026. The welcome was a Windows-games setup checklist: Rosetta and the 1.1 GB engine came first, the choices only appeared once both were ready, and Controls and Streams weren't mentioned. It also opened on every launch while `Setup.needsAttention` was true, so someone using only remapping or streaming, with no engine, saw it again and again. Now `WelcomeView` opens on a choice — **Remap a controller** (Controls tab, "Controller on the Mac" selected), **Stream games from your PC** (Streams tab), **Play Windows games on this Mac** (the old checklist and ways to add a game, with Back). It opens once, on a new installation (`welcomeDone` unset). File → Setup Checklist… and Settings → About open the games page directly; Help → Getting Started… opens the choice. Migration: anyone who already closed the welcome has `welcomeDone` and doesn't see it again; the one case that still opens the checklist by itself is a library with Windows games while Rosetta or the engine is missing (checked off the main thread after the first library load). Undo: revert `WelcomeView.swift` and the `showWelcome`/`welcomePage` lines in `AppModel.swift`. Verified: builds, test suite passes. **Not yet seen on screen** (the installed Nokcandu was running, so a second copy wasn't started).

### Detail pages: the width limit goes inside a full-width frame

November 14, 2026. A stream host's page and a stream profile's page limited the `ScrollView`'s content to 720 points with no full-width frame after it, so on a wide window the page sat in the middle with its scroll bar next to it rather than at the window's edge. The game page already used `.frame(maxWidth: 720, alignment: .leading).frame(maxWidth: .infinity)`; both Streams pages now do the same. Any new scrolling detail page with a width limit needs the second frame. Builds and tests pass; not yet seen on screen.

### Automatic gyro calibration can be turned off everywhere at once

November 14, 2026. Automatic calibration (measuring drift again whenever the controller has been still for five seconds) could only be turned off per profile, in each profile's Steadiness settings. **Calibrate the gyro automatically** in Controls → Controller Settings now turns it off for every profile: `PadProfiles.compile` writes `cal=off` whatever the profile says (`PadProfiles.automaticCalibration`, defaults key `padAutomaticCalibration`, default on), and the change reloads the running engine. The gyro is then calibrated only by the calibrate shortcut. Scope: everything that uses `compile` — Mac apps, Windows games and streams. Migration: none needed; on by default, profiles keep their own setting, which applies again when the switch is on. Undo: turn it back on. Test: `testTheSettingTurnsAutomaticCalibrationOffForEveryProfile` (with `testWithAutomaticCalibrationOffNothingChanges` for the engine side). Not yet tried with a controller.

### Controller settings live in the Controls tab

November 14, 2026. Settings → General held the controller sections (Controller on the Mac, pointer capture, headphone motion, diagnostics) and Settings → Advanced listed connected controllers, where people looking in the Controls tab didn't find them. The gyro calibration and note switches were also inside "Use a controller profile on the Mac", so they disappeared when that was off although they apply in games and streams too. Now the Controls tab's sidebar has a **Settings** section with **Controller on the Mac** (profile on the Mac, per-app and per-controller choices) and **Controller Settings** (`PadGyroAndNotesSettings` — calibrate shortcut, automatic calibration, notes — then pointer capture, headphone motion, connected controllers and diagnostics), always shown. Settings → General keeps one Controllers section that says where they went and opens that page. Nothing stored moved: the same views and defaults keys, so no migration. Builds and tests pass; not yet seen on screen.

## Posted arrow keys need the flags a keyboard gives them (2026-11-14)

A controller layer mapping B to Left Control and the stick to the arrows did not switch Spaces (⌃←/⌃→) or open Mission Control (⌃↑) on the Mac. macOS stores those symbolic hotkeys with the Fn and keypad flags that a real keyboard's arrow events carry; `DesktopPad.key` replaced the event's flags with the held modifiers alone, so a posted ⌃↑ had Control but not Fn/keypad and never matched. `PadKeyboardState.keyFlags` now adds a key's own flags (arrows: keypad + Fn; Home/End/Page/⌦/Help and F-keys: Fn; keypad keys: keypad) on top of the held modifiers. The held-modifier state used for mouse events is unchanged. Test: `PadKeyboardStateTests.testArrowsCarryTheFlagsMacShortcutsMatch` (passes on macOS 27.2.1). **Verified on a Mac** (November 14): a layer mapping a controller button to Left Control and the stick to the arrows now triggers ⌃↑ on the desktop. ⌃←/⌃→ (Spaces) and Ctrl+arrows reaching a stream host not yet checked. During a stream these keys go to the host instead, now with the held modifiers set; see [streams.md](streams.md).

## Editing a stick, gyro or pad inside a layer no longer changes the base layer (2026-11-14)

In the controller profile editor, a layer shows the base layer's stick, gyro and Steam trackpad settings until "Own … settings in <layer>" is turned on, and editing them with the toggle off wrote to the base layer, so every layer changed with it (reported: setting the left stick's keys in a "mac desktop" layer changed them in Base and the other layers too). Now a change made in a layer without its own settings gives that layer its own copy (base settings plus the change) and turns the toggle on; the base layer is left alone. Turning the toggle off still returns the layer to the base settings. Editor-only (`stickBinding`, `gyroBinding`, `steamTrackpadBinding`); no stored data changes and no migration. **Verified on a Mac** (November 14): editing the left stick's keys in "mac desktop" turned its toggle on and left Base unchanged.

Related, same change: switching a Steam trackpad to Four directions inside a layer seeded its starting keys into the base layer; they now go into the layer being edited. Trigger pull and the (non-Steam) touchpad are stored once per profile, not per layer, so their inspectors now say so when a layer is selected instead of silently changing every layer. The stick's four "Keys" pickers gained a Record button (the next key pressed, a modifier on its own included; Escape cancels), like button outputs already had. Builds and tests pass; the Record button and notes not yet checked on screen.

## Switching windows no longer buzzes the controller or drops a toggled layer (2026-11-14)

Reported: with a toggled layer on (a "mac desktop" layer on the Steam Controller), every window switch on the Mac made the controller vibrate, and sometimes the layer went back to Base. Two causes in the pad engine:

- **The buzz.** A window switch calls `pe_release_outputs`, which keeps toggled layers and the gyro toggle but released everything through `pe_release_all`, and that reported the momentary base layer to the sink before the toggles were restored and reported again. Two layer changes per switch, each firing the layer rumble and the HUD. `release_all` now takes `report`; `pe_release_outputs` reports once, after restoring, so an unchanged layer reports nothing.
- **Back to Base.** Losing the controller's input (`pe_release_main`/`pe_release_device` through `release_input_range`: a Steam Controller report gap, a wireless dropout, a reconnect) cleared toggled layers and the gyro toggle owned by its inputs. They are modes, not held outputs, so they now stay; held keys, mouse buttons, key/mouse toggles and pad buttons are still released as before.

Unchanged by design: switching to an app that uses a *different* profile (an app rule, a game, a stream) starts that profile at its base layer. Tests: `PadLayerKeptAcrossReleaseTests`. Not yet checked with the controller.

## Profile editor: layer colours, change dots, assign by pressing, copying between layers (2026-11-14)

Asked for while mapping a Steam Controller profile with several layers. Editor-only (`ControllerLayerTools.swift`, `ControllerPicture`, `ControllerProfileEditor`); no stored format changes and no migration.

- **Layer colours.** Every layer has a colour: its own `Layer.color` (the same field that sets the DualSense/DualShock 4 light) or, unset, a palette colour by position (Base blue, then orange, green, purple…). The layer tabs (now coloured buttons instead of a segmented control) and the picture's highlights use the colour of the layer being edited, and a swatch next to the tabs changes it. Choosing a colour also sets the controller light, as the Feedback section always did; layers left on the palette colour keep the controller's own light.
- **Layer switch buttons** on the picture show the colour of the layer they hold or toggle.
- **Change dots.** In a layer, a dot marks each button the layer changes and each stick or trackpad with its own settings or directions there.
- **Assign by pressing.** A switch above the picture: while on, pressing a controller button selects it and the next key, modifier, or right/middle/side mouse button pressed becomes what it does in the layer being edited (Escape or Cancel stops; "Left Click" assigns a left click, since clicking also operates the editor). Off, pressing buttons only tests them.
- **Copying.** The layer menu (…) has "Duplicate … as a New Layer" (a copy of Base gets the profile's stick, gyro and pad settings as its own). Button, stick, gyro and trackpad inspectors have "Copy from ▸ layer", which copies what it does in that layer (its own setting or what it inherits).

First test on the Mac: the layer colours and dots showed as intended, but assigning by pressing did nothing visible for X/Y/A/B in a layer that already mapped them to keys: the controller's mapping is live while the editor is open, so pressing X typed its key (R) at once and that synthetic key was taken as the answer. The recorders (assign by pressing, the stick keys' Record, the outputs' Record…) now ignore Nokcandu's own events (`PadEventSource.isOwn`). Fix not yet re-checked on screen.

Assign by pressing also takes stick directions: pushing a stick firmly one way (from near the middle) picks that direction, and the key pressed next becomes it. A stick on Keys gets that direction's key; on Four directions (or for a mouse button) the direction's binding is set; a stick doing something else switches to Keys. Through `stickBinding`, so in a layer it becomes the layer's own. On the Steam Controller only the joystick picks directions (its right "stick" is the trackpad). Not yet checked on screen.

### A stream's error window must keep its controller alive

November 14, 2026. When a stream ended with an error ("The connection to … was lost."), the overlay's **Close** button did nothing; only the title bar's close button (hidden in full screen) worked. `StreamWindowController.finish` calls `onEnd`, and `StreamsModel` drops its only strong reference there, so the controller was deallocated while its window stayed on screen showing the error. The button's action captured the controller weakly and found nothing to call. The same applied to **Cancel**/**Close** after a failed start. The controller now holds itself (`heldForError`) from the moment it ends with an error until `windowWillClose`. Scope: every stream, both window modes. No migration. Not yet checked on the Mac: the change was made without a build.

### Quick trackpad flicks veer; slow movement doesn't (Straight flicks)

November 14, 2026. Report: on the Steam Controller's right pad (trackball, pad angle −21.9°, Smoothing 0) "up and down is zig-zaggy, left/right feels ok", and a flick up or down "frequently goes off in a direction I didn't mean". Gyro off.

Evidence: a three-minute recording (`docs/investigations/data/steam-right-pad-vertical-2026-11-14.txt`, not in git; slow up/down, slow left/right, then 66 quick up/down flicks), replayed through `PadSteamTrackpad` with those settings.

- **Not the pad's noise and not the pipeline.** On this recording the pad is quiet (cross-track scatter 0.0001–0.0002 of the pad on slow movement) and the output follows the raw readings. Slow up/down passes were as straight as slow left/right ones (sideways jitter 0.5 px against 0.7 px a report; bow 12 px over 400 px against 10 px over 320 px). An earlier guess from the November 13 recording, that the vertical axis is coarser and noisier, does not hold for this one.
- **The pad angle is right on average.** Raw, the thumb's "up/down" runs 22–25° off the pad's vertical and its "left/right" the same off horizontal; with −21.9° both average within about 2° of straight.
- **The flicks themselves scatter.** At about 2 pad-widths a second the thumb's path is off vertical by 6° at the median, 13° at the 90th percentile, 23° at worst, to either side from one flick to the next, and curves by about 10° from start to end. The momentum follows the finger faithfully (within 3° at the median) and travels further than the flick did (400–700 px), so a 10° error lands 100 px to the side.

Fix: **Straight flicks** (`straighten`, degrees, per pad; off unless set). For a finger faster than 0.5 pad-widths a second (fully from 1.5), movement within half the angle of an axis loses its sideways part entirely, fading out by the full angle; the momentum is launched from the straightened movement. Only the sideways part of a report is scaled: the movement along the axis is identical on every report, so nothing is delayed (`testStraightFlicksStraightenQuickNearAxisSwipesOnly`). Offline on the recording, at 30°: the momentum's median error 5.8° → 0°, 90th percentile 12.9° → 0.7°; 3.7 % of the slow minutes' reports touched, 1 % of their sideways travel. Rejected: a hard axis lock at any speed (slow aiming needs small sideways corrections) and more smoothing (the sideways error is the thumb's real path, not noise, and smoothing delays).

Scope: both pads, Trackpad mouse and Trackball mouse, every profile; nothing changes until the slider is moved. No migration. Not yet confirmed on the controller.

### The pad's rest hold stopped the pointer at every slow-down (quiet pads)

November 14, 2026 (later the same evening). The Straight flicks answer above was to the wrong question: the complaint was about slow movement ("I want slow movements to feel like it's going where and when I tell it, not warbly/jaggedy"), and the user suspected the processing after the pad. A trace of the live path (`PadTrace`, see below; 31 s of ordinary movement on the desktop) showed it:

- **The rest hold.** `PadSteamTrackpad` held the pointer whenever the finger's average speed fell under 0.05 pad-widths a second for 80 ms, until the finger was 0.008 of the pad away, and dropped that movement. Those numbers came from a pad that wandered ±0.7 % under a still thumb (November 13). This pad's resting scatter is 0.0003–0.0008, and the hold fired ten times in 31 s, at slow-downs and changes of direction, for 30–136 ms each; a finger speeding up out of a rest also read as "noise" (scatter around a straight line), which raised the distance to its 0.03 cap. Finger movement dropped: 0.009–0.041 of the pad each time, 10–90 px at this profile's sensitivity.
- **The sensitivities.** The live profile has X ≈ 2,214 and Y ≈ 1,158 px per pad (fitted from the trace), not the 1,335/1,404 noted on November 13. With X nearly twice Y, any sideways wander in an up/down movement is drawn twice as large against its progress, and half as large in a left/right one: "up/down zig-zags, left/right is fine". That is the profile's own setting, left alone; reported to the user.
- Not the cause: posting to the pointer (of 3,099 consecutive moves the pointer was where Nokcandu had put it for all but 46, which were another source moving it), the real-mouse priority (no real-mouse events during the movement), the pad's noise filter, layers (base layer throughout).

Fix (`PadSteamTrackpad`): what counts as resting now follows the pad's own resting noise (`restNoise`, from each reading's distance to the midpoint of its neighbours, learned only while the finger is slow, kept between touches): rest below max(0.008, 12 × noise) pad-widths a second and moving again max(0.002, 5 × noise) away, both capped at the old values, which a noisy pad still reaches. The landing hold is unchanged. Coming out of a rest, the pointer continues from the reading it last followed, so nothing the finger did is dropped. Replay of the trace: 10 stalls → 2 (two reports each), finger movement during stalls 0.187 → 0.001 of the pad, and none of it lost. The November 13 noisy-pad recordings still hold still (`RecordedRestingThumbTests`, `TrackballRestTests`, `MovingThumbTests` unchanged and passing); new: `testASlowFingerOnAQuietPadKeepsThePointerMoving`.

Also: Straight flicks stopped the pointer on a sharp turn (its averaged direction trailed the finger, so the new direction was treated as the old one's sideways part). A report's own direction now has to agree before anything is removed.

`PadTrace`: with the file `~/Library/Logs/Nokcandu/pad-trace.on` present, the right pad's readings, the movement made from them and the route each movement took are written to `pad-trace.log` beside it (40,000 lines at most per run). Movement only. Use it before guessing where pointer movement goes wrong.

Not yet confirmed by the user on the controller.

### Match sideways sensitivity (different X and Y sensitivities)

November 15, 2026. Asked for after the trace above showed X ≈ 2,214 and Y ≈ 1,158 px per pad: the user wants X's full speed across, without X magnifying the sideways wander of up/down movement. `matchSideways` (per pad; on unless set to false since November 15, 2026, at the tester's request: it is a Steam Controller trackpad setting and changes nothing while X = Y; the switch, shown only while X ≠ Y, has an (i) explanation): the lower sensitivity stays as set, and the higher one is used in full only for movement straight along its own axis, coming down to the lower one's in proportion to the share of movement along its axis (cos² of the angle) by the direction averaged over about 25 ms (6 Hz). Only each report's size changes, never its timing (`testMatchSidewaysSensitivityFollowsTheDirection`: up/down steps identical report by report). Known cost: on a sharp turn from up/down to across, the higher sensitivity takes about 30 ms to come back. Not yet confirmed on the controller.

Later the same day it became **Directional sensitivity**, a choice, at the tester's request: the sensitivity of the direction of movement (Y's straight up or down, X's straight across, cos² in between) applied to **the higher axis** ("Highest toward lowest", the default and the earlier switch's behaviour: nothing moves faster than set), **X** ("Vary X toward Y"), **Y** ("Vary Y toward X"), **both** (paths keep their shape) or **Off**. The axis names were the user's ("targeting X and Y is easiest to understand"; "Low"/"Max" were considered and dropped). Stored as `directionalSensitivity`; the earlier `matchSideways` still reads (false: Off, true or unset: the default). Not yet confirmed on the controller.

## Steam Controller over Bluetooth (November 15, 2026)

Written from Valve's SDL driver without a Bluetooth controller, then confirmed on the first connection: report 3
in 20-byte segments, settings replies join, state packets carry only changed chunks (plus empty keep-alive
packets). Bluetooth reports can stall for a moment, so a 0.3 s silence must not trigger a new takeover: over
Bluetooth Nokcandu waits 1 s and then only lets go of held input. See docs/steam-controller-bluetooth.md.

## A reinstalled Sunshine or Apollo host (November 15, 2026)

A reinstall can bring a new certificate, a new host id and new app ids. The pinned certificate then fails as
"changed since you paired" (offer Pair, not just Offline); pairing again must replace the saved host
(`merge(placeholder:)`) so profiles carry over; a profile's app is found again by name.

## Unplugged HID devices lose their registry ID (November 18, 2026)

After a device is removed, `IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(d))` can return 0, most visibly
when several devices leave at once from a USB hub. Removal handlers that recomputed the ID missed the device, so held
buttons/sticks stayed pressed until restart, and several departed Steam receiver interfaces all keyed as 0, trapping
in `Dictionary(uniqueKeysWithValues:)` (`SteamControllerUSB.chooseController`). Every HID reader now uses
`HIDRegistryID.of(_:)`, which returns the live ID while the device exists and the remembered one after; the Steam
reader also falls back to matching the device object and tolerates duplicate keys. Needs a hub unplug/replug test
with a profile active (held input must release; no crash).

## Games on an unplugged drive stay in place (November 18, 2026)

Games that run inside Steam, Battle.net, EA or Ubisoft were shown as playable when that launcher's own app was on
the unplugged drive: `GameMover.offlineDrive` only looked at the game's files, which it couldn't read without the
launcher. It now checks the host app (or its link in the games folder) first. Game apps that are entirely on an
unplugged drive were listed in a separate "Drive not connected" section at the bottom; they now stay in their usual
section and position (Favorites, categories, Games or Launchers) as a greyed row. `LibraryOrganizer.remember` keeps
each scanned app's key and launcher flag by name, so order, favorite and category survive unplugging. A game that
has never been scanned with this build is matched to its saved key by name (`local.nokcandu.<name slug>-<4 hex>`), so it
keeps its place immediately. Each scanned game's icon is cached once (64 px PNG, one per game, in Application
Support/Nokcandu/Icons, rewritten only when the app changes) and shown greyed while its drive is unplugged; a game
never seen by this build shows the drive symbol until its drive is next connected.

## Absolute pad regions over 100% (November 18, 2026)

The original Steam Controller's pads are round, so an absolute region of 100% could not reach the screen corners.
Width and height now go to 200%: up to 100% they mean the same part of the surface as before; above it the pad is
stretched around the region's center and points past the surface stop at its edge (about 140% reaches the corners).
Existing settings are unchanged. Play is also disabled, with "Connect <drive> to play", for a game on an unplugged drive.

## Mouse-like stick pad mode (November 18, 2026)

A Steam Controller trackpad can drive its side's stick by finger speed instead of position (`PadVelocityStick`,
mode `velocityStick`): speed in pad widths a second over "Full tilt at" (default 1.5) sets the tilt, in the direction
of movement, and the stick returns to centre when the finger stops. Where the finger lands never moves the stick.
The speed reading is a 20 ms exponential average of report-to-report change (no added delay beyond that); the 4 ms
DesktopPad timer re-sends the axes between reports so a resting finger or a coast is reflected without new input.
Optional inertia keeps a flick going after lift, halving over the pad's momentum half-life; touching stops it. The
left pad shares the left stick with the joystick and the 2026 controller's real right stick still wins when pushed
further. Applies wherever the profile's axes go (Wine games, streams, Mac). Needs hands-on tuning with a real pad.

## Taking controllers from macOS for Mac games (November 26, 2026)

macOS has no way to hide a controller from other apps except opening it exclusively (`kIOHIDOptionsTypeSeizeDevice`), which also stops GameController's copy in Nokcandu itself, so a taken controller must be read from its raw reports. `ControllerTakeover` does that only while a Mac app has a profile whose output fully replaces the controller (mappings only, or the emulated controller), and never for Nokcandu's Windows games, whose Wine driver reads the controller. Decoders are checked against the virtual controller's own report builder (`virtualpad.c`), so the two directions can't drift. Hardware acceptance is pending: see [Controller capabilities](controller-capabilities.md#taking-controllers-from-macos-november-26-2026).

## Never close a HID device from inside its own callback (November 26, 2026)

A layer change caused by a button press runs inside that controller's input-report callback. Closing the controller there (`IOHIDManagerClose` / `IOHIDDeviceClose`) aborts the app in `-[IOHIDDeviceClass valueAvailableCallback:]` ("Unlock of an os_unfair_lock not owned by current thread"). Every path that closes controller devices in response to profile or layer state (`ControllerTakeover.apply`, `SteamControllerUSB.remove`) now does it on the next run-loop turn. New code that releases a device because of something a report caused must do the same.

## Motion axes between decoders and the pad engine (November 26, 2026)

Decoders that read reports themselves publish motion in Nokcandu's axes (the original Steam Controller's own: SDL's x, z, y). The pad engine and the overlay take SDL's axes (x pitch, y yaw, z roll). `MappedGamepads.publishMotion` converts once (`MotionAxes.sdl`) for every listener; before that, every report-read controller's gyro had yaw and roll swapped. The stream and the Mac virtual controller convert SDL's axes to GameController's. Nintendo controllers' face buttons are read by printed letter everywhere (macOS, Nokcandu's own readers, the editor and the overlay).

## Gyro quiet tracking and slow flat turns (November 26, 2026)

Quiet tracking (5 s whose half-second averages agree within 1.2 °/s, within 8 °/s of the current bias, gravity not tipped 2°) also passes a slow steady turn about the vertical axis, which doesn't move gravity in the controller's frame: it was learned as drift ("it recalibrates when it doesn't need to"). A correction of `QUIET_BIG` (0.75 °/s) or more now needs the next stretch, with no movement between, to agree within `QUIET_AGREE` (0.5 °/s). Tests: `GyroQuietCalibrationTests.testASlowSteadyFlatTurnIsNotTakenForDrift`. A taken-over Switch Pro applies its flash motion calibration (factory 0x6020, user 0x8026 behind B2 A1) so its bias matches macOS's reading.

## Untrusted input is fuzzed (November 26, 2026)

`UntrustedInputFuzzTests` runs random and truncated data through every controller report reader, both VDF readers, shared-profile parsing and links. It found unbounded recursion in both VDF parsers (a deeply nested file overflowed the stack); they now refuse nesting past 64 / 128 levels. Add new readers of outside data to that test.

## Telling identical controllers apart (November 27, 2026)

GameController has no public link to the HID device behind a controller, and identical controllers have identical names. Match by name when there's one; with twins, the HID device that sent a value within 80 ms of the GameController change is that controller. SDL (in Wine) names macOS HIDAPI devices `DevSrvsID:<IORegistry entry id>`, the same id `IORegistryEntryGetRegistryEntryID(IOHIDDeviceGetService(d))` gives Nokcandu, so a connection can be matched exactly across processes; serials need normalising (macOS "a4-ae-…", SDL "a4ae…") and some controllers report placeholders ("000000000001") that must not count as serials.

## A Wine program's arguments change after it starts (November 27, 2026)

Wine starts a program as `wine <program> …` and then rewrites the process arguments so the program is first (`ps` shows `C:\…\Broforce_beta.exe`). Code in the helper that reads `_NSGetArgv()` in its constructor sees the program as `argv[1]`; code that runs after Cocoa starts (the per-game controller map and keyboard routes, `install_pad_game` and `install_key_remap`) sees it as `argv[0]`, with `argc` 1 for a game Steam starts without options. Reading `argv[1]` there skipped `pad-map.tsv`/`key-remap.tsv` for every launcher game: Broforce under shared Steam reported "no profile" to Wine's controller driver every time it came to the front (`pad-active` rewritten to `0`), so its Xbox-presenting profile never ran in Wine; a profile used everywhere hid this, since it skips the lookup. `nokcandu_program_argument` takes the first argument when it names a Windows program, else the second (as the microphone policy already did). Test: `WindowsProcessRoleTests.testPerGameInputRoutingUsesExactPathAndUniqueFallback`.

## An attached disk image isn't a mounted volume (November 27, 2026)

After a restart the games volume's sparse bundle was attached (listed by `hdiutil info`, still held by `diskimages-helper`) but its APFS volume was unmounted: macOS mounted it after a 30-second check of a volume that hadn't been closed cleanly, then unmounted it again within milliseconds. Both login helpers skipped the image because it appeared in `hdiutil info`, and the app only attached images with no mount point, so games stayed "Connect … to play". `diskutil mount` on the volume brings it back and it stays. Check each volume's mount point (`system-entities` in `hdiutil info -plist`, or the device lines in plain `hdiutil info`), not just whether the image is attached; remount rather than attach again, and only attach on the first pass so an image the user ejected stays ejected.

## Two helpers opening the same games volume (November 27, 2026)

A test Mac had a second login item (not created by Nokcandu; set up by hand before games volumes were built in), that also ran `hdiutil attach` on the same sparse bundle at login and on every mount. Two attaches racing while macOS checked a volume that hadn't been closed cleanly is a likely way the volume ended up attached but unmounted (not proven: the log hides which client asked for the unmount). Nokcandu now looks for such login items (`AutoMount.conflicts()`: `~/Library/LaunchAgents`, `/Library/LaunchAgents`, `/Library/LaunchDaemons`; a plist whose arguments, or a small script they run, name a registered image), lists them in the activity log, the Games sidebar and Storage → External Drives, and can turn off the user's own ones (bootout plus a `.turned-off-by-nokcandu` rename, which renaming back undoes). It never changes them without asking.

## Screen layout check before install (November 27, 2026)

A sidebar footer row with a long label pushed the whole main window's layout past its edges (tabs, search and footer off screen), and nothing caught it: the unit tests cover NokcanduCore only. `Nokcandu --ui-check <report>` (Sources/Nokcandu/UICheck.swift) now builds the main window offscreen at its minimum size (860×680) and at 1400×900, in every sidebar tab, with an inert AppModel filled with worst cases (60 games, every third with a very long name, two long login-item warnings, a game selected), and fails if the sidebar's segmented tabs aren't inside the window's content area. `build-app.sh --test` runs it on the bare executable (its settings domain differs from the installed app's) and refuses to package or install on failure. Verified: with the long warning restored the check failed 4 of 16 layouts (tabs ~1,600 pt above the window); with the fix all 16 pass. `NSHostingController.sizeThatFits` did not report the overflow; checking a real NSView's position in a laid-out window did. Extend `UICheck.scenarios` and the sample state when adding sidebar or header content.

## A live profile's keys reached Nokcandu's own windows (November 27, 2026)

While testing a profile with Nokcandu in front, mapped letter keys triggered type-select in the sidebar List and Return/Space/arrows drove buttons and selection. `OwnPadKeys` drops key events carrying `PadEventSource.marker` in Nokcandu's own windows, except in an editable text view and the Controller Input Test window. Editor recorders already ignored these events; the Test area reads the controller (PadTester), not key events.

## Switch Pro Controller: lights, hand-back and two links at once (November 28, 2026)

Seen by the user over Bluetooth and USB; root causes from the controller log and the controller's protocol (as SDL's Switch driver uses it).

- **Sweeping player lights while taken over.** A Switch Pro's player lights sweep until a host sets them (subcommand 0x30). macOS sets them through `GCController.playerIndex` (Controllers panel), but once Nokcandu takes the controller nothing did. `ControllerTakeover` now sends the player after its set-up, and again when the player changes. Verified by the user? Not yet.
- **Random presses after hand-back over USB.** Nokcandu switches a taken Pro to full reports (0x30). Handed back over USB, macOS's controller support did not pick it up again, and anything reading it by its HID description (Nokcandu's own Input row included) read the full reports as random buttons. Now, 1.5 s after hand-back, a Pro macOS hasn't picked up goes back to simple reports (0x03 0x3F, as at power-on); one macOS has picked up is left as macOS set it. The Input row ignores raw reports from macOS's own controller kinds.
- **USB and Bluetooth fighting.** A Pro paired by Bluetooth and plugged in by USB showed up as both a USB and a Bluetooth HID device; Nokcandu took and set up both, and re-did the USB link handshake (0x80 0x02/0x03/0x02/0x04) on every retake (each layer or app switch that hands it back and takes it again). The controller hopped between links with a full disconnect each time (log: "USB taken", "Bluetooth taken", "disconnected" within a second). Now the USB start asks its status (0x80 0x01, whose reply carries its Bluetooth address, backwards), a Bluetooth connection whose serial is that address is left alone (no commands, reports ignored, shown as "Left alone: plugged in by USB too"), and a retake during the same USB connection skips the handshake. Hypothesis, awaiting the tester's confirmation: the handshake restarts were what let Bluetooth win.
- **USB connection dropping by itself while held.** Log, 18:05 and 18:25 UTC: a Pro taken by USB disconnected 9–19 s later, came back by Bluetooth, then USB again. Steam wasn't running; the repairs log ("motion/full reports switched off by another program") shows macOS's controller service (`gamecontrollerd`) still setting up the controller Nokcandu holds. Hypothesis: its set-up lets the controller time out to Bluetooth. Now a USB Pro gets "USB only, no timeout" (0x80 0x04) again every 2 s and before each repair. Awaiting the tester's confirmation. The tester then saw it drop right after switching apps: each hand-back gave it to macOS, which can't read a Switch Pro by USB (HIDDevices `gamepad` false after hand-back) but whose service set it up again. So `ControllerTakeover.apply` keeps the takeover open while only USB Switch Pros (and their Bluetooth twins) are held (`heldIdle`): read, not mapped. Anything else connecting meanwhile, or the cable pulled, closes it as before. Turning off taking controllers in Controller Settings still releases it.
- **Gyro calibration lost after takeovers.** Each takeover starts a new decoder with generic motion calibration until the controller's own (SPI 0x6020/0x8026) reply arrives; those first readings rest at a slightly different value, which the engine treats as drift and measures again. Motion is now held back until the calibration reply (`TakeoverPadDecoder.motionReady`, 1.5 s at most). Fewer takeovers (USB Switch Pro kept, app-switch grace) also mean fewer chances. Awaiting confirmation.
- **Home ring.** Subcommand 0x38 (SDL's SetHomeLED). Sent to Pros macOS reads as well as taken ones (a layer that passes the controller on hands it back, so a taken-only light never showed). Turned off when the option is turned off and when Nokcandu quits. One colour only: the ring has brightness, not colour. Confirmed working in testing.
- **Pause on every app switch.** The log showed "given back to macOS" and "Taking controllers" a second apart on each app switch (passing through Nokcandu itself, which never takes controllers, or an app without the profile). Each cycle paused input and, by USB, restarted the link. A hand-back caused by switching apps now waits 1.5 s (`ControllerTakeover.switchGrace`) and is cancelled if the controller is wanted again; layer changes still hand back at once.
- A taken controller still rumbling when handed back now gets its stop first (the timed stop found it gone).

Undo: turn off "Switch Pro Controller Home light" in the Controllers panel; turn off taking controllers in Controller Settings to leave every controller to macOS.

## Controller engine stress test (November 28, 2026)

`PadStuckOutputStressTests` plays seeded random sessions (presses, ticks, hold and toggle layers, tap/hold, double-tap, turbo, chords, simultaneous presses, live profile swaps by `pe_update_profile`/`pe_update_bindings` or full replacement, `pe_release_outputs`, `pe_release_all`, `pe_release_main`) and fails on any output pressed twice without a release, released without being pressed, or still held after the player lets go and time passes. Run against `padengine.c` with AddressSanitizer and UndefinedBehaviorSanitizer for 5,000 seeds × 1,500 steps: no failures. Keep toggles out of it (they stay on by design); add new binding kinds to its profiles when adding them to the engine.

## Made general after the Switch Pro fixes (November 28, 2026)

- Two links at once: `ControllerTakeover.markTwins` compares Bluetooth addresses for every kind it takes (a Bluetooth connection's serial; a USB controller's serial when it is a real address, or what it reports, as the Switch Pro's 0x81 0x01 reply does). The Bluetooth twin is left alone; `untwin` reads it again when the USB connection goes. Verified for the Switch Pro only by the protocol and log; DualSense/DualShock 4 depend on their USB serial being the address, unconfirmed.
- Hand-back: `TakeoverPadDecoder.handBack()` says how each kind goes back as it started when macOS doesn't pick it up (Switch Pro: simple reports; the others need nothing, Nokcandu doesn't change their report format).
- Log noise: `ControllerLog` counts any line repeated within a minute (`RepeatFilter`), for every controller, not only the Steam Controller's settings reads.
- App-switch grace (`ControllerTakeover.switchGrace`) covers every taken controller.
- Open: lights while a controller is taken. macOS sets light bars and player lights through GameController, which has no controller while Nokcandu holds it, so layer colours and player lights stop on a taken DualSense or DualShock 4 (the Switch Pro's are now sent directly). Needs output reports per SDL's PS4/PS5 drivers, tested on the hardware.


## Two polish findings (November 28, 2026)

- **"Application performed a reentrant operation in its NSTableView delegate."** Seen in the release check's screen test (12 per run) and in the app's own log (at launch and now and then). A breakpoint on NSLog shows it's raised entirely inside AppKit and SwiftUI: `OutlineListCoordinator.diffRows` → `-[NSTableView endUpdates]` → `NSTableRowHeightData _cacheRowSpansInRange:` re-entering itself while estimating row heights. No Nokcandu code is on the stack, so there is nothing of ours to change; it's SwiftUI's List on macOS (rows of differing heights). Recheck when AppKit turns it into an assertion.
- **Wireless Steam Controller "pauses".** The receiver sends nothing while the controller sits untouched, so the 0.3 s silence check fired thousands of times a day ("Wireless input paused — outputs released"). At rest there's nothing to let go of: such a pause is no longer logged. A pause while something is held is still released (the safeguard against stuck input when the radio drops) and is logged as "paused while held", so if one ever interrupts play the log shows it. Not changed: the release itself, since dropping it could leave input held when a controller vanishes without a disconnect event.

## Layers: the one turned on last is in front (November 28, 2026)

The engine used to resolve every button, and each layer's stick, gyro and routing, from the highest-numbered layer that was on. The user's "Base copy" (last in the list) toggled on, holding the grip for "layer 1" did nothing: Base copy had a binding for nearly every button, so it always won. `padengine.c` now keeps when each layer came on (`layer_seq`) and resolves through the layers that are on in that order (`layer_stack`), front first, then the base layer. Profiles whose layers are only ever stacked in list order behave exactly as before. The "No way out" warning (PadLayerReach.stuck) counts toggling any other layer as a way out, since that layer now comes to the front. Verified with the engine harness (hold layer 1 over toggled layer 5 → 1; release → 5) and the stress test (3,000 sessions, sanitizers).

## Layer map and the way-out check (November 28, 2026)

- `PadLayerReach.links` lists every way between two layers, one per direction (hold or toggle, and whether it also leads back: letting go of a hold, the layer turning itself off, or a way from the other end). A layer's buttons are read as the controller reads them with nothing else held: its own, else the base layer's. Back to the base layer is a way to the base layer.
- The editor's Layer map (off by default, `controllerLayerMap`) draws these as arcs above the layer tabs rather than a separate diagram, to take as little room as possible (the tester asked for it to respect space): each arc's ends are spread across the tab so arcs sharing a tab stay apart, nested by distance, solid for a toggle and dashed for a hold, coloured from one layer to the other with arrowheads where it leads.
- `PadLayerReach.stuck` follows held and toggled layers from a layer, as the engine looks buttons up while one is held over another, before warning that there's no way out. The first version only looked at the layer's own buttons and warned wrongly on the user's "Base copy", whose way out is holding "layer 2" and pressing Back to the base layer there.


## PSN sign-in, account IDs and a log that's safe to share (December 4, 2026)

- **A tester's sign-in stopped on Sony's own "Something went wrong" page** inside Nokcandu (0.16.0-beta.2). Sony's page, not Nokcandu's: the redirect never arrived. Changes (hypotheses, not confirmed with that account): `request_locale` is now `en_US` like Sony's app and chiaki-ng (it was the Mac's locale, which can be a pair Sony lacks, e.g. `en_DE` or `en_US@rg=…`); the web view says it's Safari (WKWebView's default user agent has no `Version/… Safari/…`); pop-up windows Sony opens are shown (they were silently dropped with no `WKUIDelegate`); a script reports Sony's error text (only its error code leaves the page). Passkeys/WebAuthn can't work in an embedded web view of an app without Apple's browser entitlement, so **Use Your Browser** (Sony's page in the default browser, paste the `remoteplay.dl.playstation.net/remoteplay/redirect?code=…` address back) is always offered.
- **Account IDs typed by hand**: the old box took only padded standard base64 of 8 bytes, so the Use button stayed grey for the forms people find (no `=`, URL-safe, spaces, Sony's numeric user ID) and for online IDs with no reason given. `PlayStationAccount.entry` takes all of them and explains the rest. An 11-character base64 string carries only 4 bits in its last character; names whose last character sets the low bits are rejected (most 11-letter online IDs).
- **Registration failures** now come from the console's `RP-Application-Reason` (chiaki-ng logs it; `PlayStationRegistrationHelp`): 0x80108b09 PIN, 0x80108b02 account not on the console, 0x80108b10 in use, plus "Link Device screen closed" and "didn't answer".
- **Console search noise**: chiaki-ng's discovery also broadcasts on every interface; on a Mac some refuse every time (`Host is down`, and now and then `No route to host`), every 0.5 s. That filled Streams.log (alternating lines beat the repeat counter) and made a first Local Network check fire falsely on a test Mac. Each distinct discovery line is now logged once per visit, and "Local Network blocked" needs the **main** broadcast (`failed to send ping for PS4/PS5`, not "extra") to fail with `No route to host`/`Operation not permitted`.
- **Streams.log is safe to post publicly** (`ShareableLog`, applied as each line is written and again on Copy Log): URL queries, `key=value` secrets, bearer/JWT tokens, base64-looking runs, long numbers, 12+ digit hex, MAC addresses, UUIDs, public IPv4/IPv6, PSN JSON bodies, the Mac user's names and home folder, the Mac's names, email addresses, and every saved or discovered host's name (except Sony's default `PS5-123`) are taken out. Kept: home-network addresses, models, codecs, error codes, HTTP statuses, page paths. Logs from before are removed once (`streamsLogCleanedV2`). Tests: `PSNSignInAndLogTests` (a list of real-looking secrets none of which may survive, and what must stay).


## Stream "Controller as it is": controllers arrived on the host but sent no input (December 17, 2026)

- **Symptom**: with no Nokcandu profile on a stream (Sunshine host), the host listed the controller, but no button or stick reached it. Choosing a profile that mapped every Xbox input made it work.
- **Cause**: GameController allows one `valueChangedHandler` per controller. `StreamGamepads.connect` installed the stream's handler, then the stream window became key and `DesktopPad.evaluate` (focus change) called `attach()`. That replaced the handler on every main controller with the profile runtime's. Without a profile the runtime has no engine, so input was dropped. The arrival event had already been sent, so the host still showed the controller. Only the "others as players" case (profile + Multiple controllers) handed controllers back.
- **Fix (shared, every stream)**: `StreamControllerRouting.profileReadsController(isPlayerOne:)` decides which controllers the profile runtime may read during a stream: none without a profile, only player one with Multiple controllers, and all otherwise. `DesktopPad.attach` skips the others and always calls `rearmOtherPlayers()`. `StreamGamepads.rearm` now restores motion and the touchpad as well as buttons, through the same `listen` used on connect. No settings or saved data change, so nothing needs migrating; the fix applies from the next stream. Undo: revert the change.
- **Evidence**: code path traced; `StreamControllerRoutingTests` cover the decision for no profile, profile with and without Multiple controllers, and Keys and mouse only. **Not yet verified on a live Sunshine stream.**

## Profile editor mapping views: compact and schematic (December 17, 2026)

- **Request**: GitHub issue 20, mappings around the controller with leader lines, and modifier symbols. Kept the compact view and added a schematic view beside it (toolbar toggle). See [controller-mapping-views.md](controller-mapping-views.md).
- **Compact captions** used to be fixed offsets per button, so they ran into each other and over buttons (R2/R2 full, □ over ✕, PS over Mute). They are now placed by `CompactCaptions`: try places and widths in order, never over a control or caption, bounded backtracking, and left out (tooltip only) rather than overlap. A greedy pass alone left captions out or overlapped them; the retry that puts a left-out caption first fixed every family at 524 pt.
- **Schematic routing** (`MappingSchematic`): lines leave straight or with one 45° step, then use 45° tracks beside the controller ordered so none cross. Three things were needed before every family passed at every width: (1) circles/capsules for sticks and buttons instead of their boxes (lines between a stick and a centre button were blocked by box corners); (2) testing a line from where it leaves its control's rim, not its centre (DualSense Options sits next to the touchpad, so every line from its centre "crossed" the touchpad); (3) re-routing a blocked line first (outer lines took the only gap an inner one could use). Measuring the columns' text instead of a fixed 24% of the width gave the picture most of its room back.
- **Check**: `Nokcandu --mapping-check <folder>`, run by `build-app.sh --test`, draws every family in both views and fails on any rule break. Unit tests: `MappingViewTests`.
- **Not yet verified**: dark mode, and a real profile with a live controller.

## Profile editor: header band and narrow windows (December 17, 2026)

Partly superseded December 18 (first entry): the header no longer wraps with `FlowRow`; it stays two lines and folds controls into menus. The `.frame(maxWidth: .infinity, alignment: .leading)` lesson stands.

- **Symptom**: on a narrow window the editor slid left (title and layer bar cut off at the left) and the slide-over settings stopped short of the right edge, leaving an empty strip; the settings panel looked detached because the top area had no edge.
- **Cause (verified)**: the header controls (`fixedSize` pickers, ~750 pt in one row) were wider than the detail pane, and `ViewThatFits` had no option narrower than one row. An oversized child makes its SwiftUI parent overflow on *both* sides (centred), so everything below shifted too.
- **Fix**: a third `ViewThatFits` option wraps the controls with `FlowRow`, and the editor ends with `.frame(maxWidth: .infinity, alignment: .leading)`, so anything that still can't shrink is cut off at the right only. The top area is a `HeaderBand` (tint, divider, soft shadow) with the panes starting at its edge. `--mapping-check` now also renders `editor-520-settings-panel.png`.
- **Scope**: the profile editor embedded in the Controls tab (`PadProfilePage`); the sheet editor (game Controls tab) keeps its 1020 pt minimum and plain header. Undo: revert the `HeaderBand`/`FlowRow` change in `ControllerProfileEditor.swift` and `ProfilesTab.swift`. Not yet checked on screen by the user.

## Stream presentation on 60 Hz and VRR displays (December 17, 2026)

- A 13-inch or 15-inch MacBook Air's built-in screen is a fixed 60 Hz panel: no ProMotion, no VRR. VRR only helps on a MacBook Pro or an external Adaptive-Sync display; on the Air the levers are V-sync off (lowest latency, recommended preset) or V-sync on with a stream at twice the display's rate.
- VRR presents with a minimum duration of the display's shortest refresh interval (moonlight-qt's macOS approach); V-sync on/off paths are unchanged. Unverified on VRR hardware.
- Porting moonlight-qt's "FSR Frame Smoothing" isn't worthwhile: it's AMD FSR 3 frame interpolation for D3D11/Vulkan only, needs VRR and adds a frame of latency; Apple's `VTLowLatencyFrameInterpolation` already covers frame generation. Its host-timestamp pacing needs Nonary's moonlight-common-c fork.
- Details and what's still to measure: docs/streams.md (Variable refresh section).

## Profile editor: the controller moved between layers (December 18, 2026)

- **Symptom**: switching layers, or editing mappings, moved the controller picture or changed its size.
- **Causes**: (1) the schematic's fallback search shrank the controller when a layer's longer mappings left no clean drawing, and its middle buttons' sides (so the canvas height) depended on how many touch zones the layer mapped; (2) the selected layer tab's semibold name widened the tab bar, which could make `ViewThatFits` wrap the layer tools onto a second row; (3) the "No way out" warning above the picture came and went with edits. The earlier mapping check compared only two layers and skipped the comparison when the second had layout problems, so it missed (1).
- **Fix**: `MappingSchematicView.plan` picks the controller size and canvas height from the structure (every group at its tallest, fixed column width), then fits the layer's columns around it; tabs reserve their semibold width; the warning is below the picture. `--mapping-check` now compares four layers (long, short, no and every-touch-zone mappings) and fails on any change of picture rect or canvas size.
- **Rule**: anything that sizes or places the controller, or sits above it, must not depend on the layer shown or its mappings. Undo: revert `MappingSchematicView.plan`, `layerTabs` and `stuckLayerWarning`. Saves nothing; no migration. Not yet checked on screen with a real profile.


## Profile editor: inherited mappings in the base layer's colour (December 18, 2026)

- **Request** (GitHub issue 20): in a layer, tell inherited mappings from the layer's own without losing track of which layer is being edited.
- **Change**: mappings a layer inherits from Base are drawn in Base's colour (`inheritedTint`); the layer's own in its colour. Selection outlines, the selected leader, change dots and an underline on the selected layer tab stay in the edited layer's colour, and a key below the picture names both colours.
- **Rule**: colour on the picture says where a mapping comes from; anything that says "you are editing this" (selection, change dots, tab underline) uses the edited layer's colour. New text in either colour still uses `.layerText`.
- **Scope**: profile editor only (compact and schematic views, every family); the in-game overlay is unchanged. Saves nothing; no migration. Undo: revert. Not yet checked on screen.

## Controllers: one controller typing another's profile (December 18, 2026)

- **Symptom** (GitHub issue 22): an 8BitDo in Switch mode on Player 2 typed the DualShock 4 profile's keys as well as its own, with or without "Each controller uses its own profile at the same time", and even with no profile of its own.
- **Cause (verified in code)**: input from a source not put down to a listed controller counts as player 1. The 8BitDo's GameController copy wasn't matched to its device (name-only matching, taken-over devices excluded), so it drove player 1's profile.
- **Fix**: `GameControllerMatch` matches by name, kind, then elimination and recognises a taken controller's copy (ignored); `UnidentifiedInput.holdsBack` keeps unknown input out of player 1's profile while another controller is kept apart and the controller in use has identified input. "Use on the Mac" is now a menu: the Mac's profile, or only on one named controller (its own profile).
- **Rule**: never route input Nokcandu can't identify into player 1's profile while another controller is meant to be separate. A profile action that only sets the Mac's profile must say which controllers keep their own.
- **Scope**: every controller kind, Mac and games; streams unchanged. No migration. Not yet confirmed on the reporter's hardware. Details, Undo: [investigation](investigations/controller-profile-crossover-2026-12-18.md).

## Trackpad zone labels use mapping colours, not a fixed orange (December 22)

Scope: trackpad and touchpad faces on the controller picture, all controller families. Fixed colours on mapping labels
read as layer colours (an orange layer looked like the trackpad zones' orange). Trackpad labels now take the picture's
`mappingTint` like every other mapping; structural lines are neutral. Lesson: in the profile editor, colour on a label
means "which layer this mapping comes from", so never give mapping text a fixed hue. Details: [controller mapping
views](controller-mapping-views.md). Nothing saved changes. Undo: revert the change. Status: tests and checks pass; not
yet checked by eye.

## Custom controller layouts (December 22, 2026)

Scope: the profile editor's controller picture (compact and schematic) for any controller; Settings › Controllers.
Shared drawing and layout code. Profiles gain an optional `controllerLayout`, which is not inherited. Existing
profiles decode unchanged and show the same pictures, because no layout exists until one is imported. GitHub issue 23
requested this. A layout is declarative JSON (an image and normalised control boxes, groups, panel offsets, button
style and labels), so it never runs third-party code. ControllerKeys files are read by converting their input names.
Decisions: a layout attaches to a controller by vendor:product ID, and a profile can override it in the Labels menu.
Panel offsets choose the column (`dx`) and the preferred height (`dy`, `MappingSchematic.Callout.preferredY`). Labels
keep their lines' order, so the schematic's guarantees still hold. Over a photo, regions are outlines in the mapping's
colour with a dark rim, and compact captions sit on a plate so they read on any image.
Lesson: arbitrary user geometry can box a control in. The first test variant (Share between Back, Start and the
touchpad) failed the schematic rules at 564 and 640 pt. The fix merges a control with no clear way out into the
nearest group's panel. That decision is made from the structure pass, never from a layer's mappings, so the
controller stays put across layers. Details, format and the AI prompt are in [custom controller layouts](custom-controller-layouts.md).
The ControllerKeys file attached to the request imports with no warnings and passes the mapping check;
`NOKCANDU_CHECK_LAYOUTS` adds any layout file to `--mapping-check`, so a new layout can be checked before import.
Undo: delete the layouts (Settings › Controllers › Layouts) or the `Layouts` folder; profiles fall back to the
built-in picture. Status: unit tests and the mapping check pass; not yet checked by eye in the running app or with a
layout made from a real photo.

Follow-up (December 23, 2026): Replace left the old picture on screen until a restart. Cause: `ControllerLayoutStore`
cached decoded images by layout id, and `reload()` kept entries whose id still existed. Fix: `ControllerLayoutImageCache`
(NokcanduCore) reuses an image only while the layout's Base64 image is the same, and drops entries for changed or
deleted layouts. The library also resolved two files with the same id by layout name, so a hand-copied older file
could win; `scan()` now prefers `<id>.nokcandu-layout`, and `save`/`delete` remove other files carrying that id.
Lesson: a cache keyed only by a stable identifier must also key on the content that a "replace" changes. Migration:
none needed; existing duplicate files are cleaned up the next time that layout is saved, and nothing else on disk
changes. Ships in 0.17.1 beta 1 (`release-notes/v0.17.1-beta.1.md`) and 0.17.1. Undo: install 0.17.0 beta 1. Status: unit tests pass; the reporter's confirmation is pending.

Follow-up (December 24, 2026): the `cross` panel arrangement drew the left and right controls side by side in one
row, each half the column wide and centred, so their mappings were cut short ("D-…") and nothing lined up with the
controller. Every custom panel is now a list like the built-in pictures' D-pad and face-button panels: clockwise
from the top, the controls' names lined up on the controller's side and the mappings beside them. `cross` still
decides the clockwise order, so existing files load unchanged. Lesson: in a column whose width is set by the widest
single row, never put two rows side by side. Scope: every custom layout with a `cross` group; built-in pictures are
unchanged. Ships in 0.17.1 (`release-notes/v0.17.1.md`). Migration: none (nothing saved
changes). Undo: install 0.17.1 beta 1. Status: 845 unit tests, the UI check
and the mapping check pass (`custom-example-schematic-*.png` reviewed by eye); not yet checked in the running app
with the 8BitDo layout.

Follow-up (December 24, 2026): Edit Layout. An imported layout placed Home and Capture the wrong way round, and the
only remedy was editing the JSON. The profile editor now corrects a custom layout in place: say which control a region
is (choosing one already placed swaps the two), press it on the controller, rename, change the outline, drag to move
or resize, add and remove regions. The edits are pure functions on `ControllerLayout` (`ControllerLayoutEditing.swift`,
NokcanduCore), each returning a layout that `parse` reads back unchanged, so an edited layout behaves like an
imported one. The editor works on a draft and writes only on Save, through the same library `save` (same id, so the
image cache stays valid and every user of the layout gets it). Decisions: a swap changes only which control each
region reads; place, outline, label and panel order stay with the region, because they describe the physical button.
Labels are stored as typed (only blank means none), so a space can be typed between words. Layout files are user data:
Save keeps the replaced file in `Layouts/Previous/`, which `scan()` does not read as a layout, and Restore Previous
Version swaps it back. Scope: every custom layout; built-in pictures have no Edit Layout. Migration: none (nothing
changes until a layout is saved). Ships in 0.17.1. Undo: Restore Previous Version for one layout, or install
0.17.1 beta 1 (edited files stay valid for it). Status: unit tests, the UI check and the mapping check pass, and the
mapping check's Edit Layout picture was reviewed; not yet used in the running app with a controller.

### Release gate refuses untracked source files

December 23, 2026. The first 0.17.0 commit (c45fbed) held only the version, notes and docs. The removal of the Windows game code was staged, edited or untracked but left out of it, so CI on main built the old workflow against a half-changed tree and failed at Test. Locally everything passed, because the build reads the working tree. `Tools/release/release-check.sh` only refused tracked changes. It now also fails on untracked files under `Sources`, `Tests`, `Resources`, `.github`, `Tools` and the build scripts. Verified by building, testing (835 tests), packaging and screen-checking a copy exported from the index (`git checkout-index -a --prefix=<dir>/`), which is what CI sees. Scope: release tooling only; no app change. Undo: revert the check in `release-check.sh`.


### Release cancelled before it started: no free xcode-27 runner

December 23, 2026. The `v0.17.0-beta.1` release run ended as failed/cancelled after 15 minutes with no step run, no log and the annotation "The job was not acquired by Runner of type hosted even after multiple attempts". GitHub drops a job when no hosted runner for its label (`xcode-27`, GitHub's Xcode 27 image) becomes free in that time. The build itself did not fail. The Homebrew workflow was then skipped because it only follows a successful Release. The account's other `xcode-27` jobs compete for the same runners: Nokcandu CI and, since its publication that day, Nokcandu-Launcher's CI. A manual re-run made while both CI jobs were running was dropped again. The next re-run, with one other job running, started within 30 seconds. To avoid this, push a release tag when no other `xcode-27` run is queued; otherwise a re-run is enough. The new `Runner retry` workflow (`.github/workflows/runner-retry.yml`) does this automatically: when a CI or Release run fails and every failed job carries that annotation, it re-runs the failed jobs, up to attempt 3. Runs that failed in their steps are not retried. Since December 24, 2026 it also follows the Homebrew workflow: the `v0.17.2` cask test (`macos-15`) was dropped the same way, which showed that the drop is not limited to `xcode-27`. Since a retried cask run can finish late, the Homebrew workflow now writes to the tap after a release only if that release is still the latest. The same release also verified the automatic retry: its Release run was dropped once, re-run by `Runner retry`, and succeeded. The detection was checked against the dropped release run (matches) and the CI test failure from earlier the same day (does not match). `macos-26` is not a fallback: it has no Xcode 27, and `scripts/check-xcode-toolchain.sh` requires 27.2 (27B52). Not verified: the billing view (this was not readable with the available token), so an Actions spending limit was not ruled out by direct inspection; the CI runs that day did start, and the release started once fewer jobs were competing, which points to runner capacity instead. Scope: CI workflows only; no app change. Undo: delete `runner-retry.yml` (or drop `Homebrew` from its list). Details: [investigation](investigations/release-runner-not-acquired-2026-12-23.md).

### Homebrew cask audit: GitHub API rate limit on hosted runners

December 24, 2026 (evening). The `v0.17.2` cask test, once it got a `macos-15` runner, failed at `brew audit --cask --online --strict` with "GitHub API Error: API rate limit exceeded for <runner IP> … (60 limit)". The online audit queries the GitHub API about the cask's repository and release. Without a token those requests are anonymous and share the 60-an-hour limit of the runner's public IP address with every other job on that address, so the failure depends on other users' traffic, not on the cask. `brew style` had passed. Fix: the test step sets `HOMEBREW_GITHUB_API_TOKEN` to the workflow's own `github.token` (read-only, `contents: read`), which raises the limit to the repository's authenticated quota. The same change is in Nokcandu-Launcher's Homebrew workflow. `Runner retry` does not cover this failure, since the job ran its steps. A re-run of an existing run uses that run's original workflow file, so a release whose run failed before this fix is tested again with `gh workflow run homebrew.yml -f version=<version> -f publish=true`. Not yet verified in a run at the time of writing. Scope: the Homebrew workflow only; no app or cask change. Undo: remove the variable from the step.

### Live test timeline: record in the tester, publish from a separate object

December 23, 2026 (GitHub issue 24). The profile editor's Test strip now keeps the last four seconds of inputs and outputs on a two-lane timeline. The events are recorded where the tester already sees them (`pressed`, `sticks`, device inputs, `out()`, `move()`, radial menus) into `PadTestTimeline` in NokcanduCore, and published from a separate `PadTestTimelineModel` at most 30 times a second. Publishing them on `PadTester` itself would redraw everything that observes the tester at the rate events arrive. Mouse movement and axes arrive hundreds of times a second, so they extend one combined entry while they continue (gap 0.3 s) instead of adding entries. The engine's sink does not say which input produced an output, so the lanes are aligned by time only. Verified: unit tests (`PadTestTimelineTests`) and the mapping check's `test-timeline-*.png` pictures. Not verified: the running app with a controller. Scope: the editor's live test only; nothing saved, no migration. Undo: revert the change. Details: [Controller mapping views](controller-mapping-views.md#test-timeline-github-issue-24-december-23-2026).

### Closing the window: keep running, reopen from the Dock

December 24, 2026 (GitHub issue 25; the same code in Nokcandu-Launcher). Two faults. With the menu bar icon on, closing the window left the Dock icon showing, and clicking it, or opening the app again from Spotlight, did nothing; only the menu bar's Open command brought the window back. With the menu bar icon off, closing the window quit the app (`applicationShouldTerminateAfterLastWindowClosed` returned `!MenuBarSetting.on`), which also stopped desktop profiles and routines.

Fix (`MainWindow.swift`, app target): `applicationShouldTerminateAfterLastWindowClosed` returns `false`, and `applicationShouldHandleReopen` calls `MainWindow.reopen()`. When no window is on screen (all closed, or only minimized), it unhides the app if needed and brings the main window back, un-minimizing it or opening a new one. Otherwise it only activates the app, as other Mac apps do. The delegate does not rely on the `hasVisibleWindows` flag. SwiftUI's own reopen handling did not open a window either. The window is opened with SwiftUI's `OpenWindowAction`. The App struct hands over its own action in `body` (`let _ = MainWindow.remember(openWindow)`), so reopening works even if the window was never shown at launch, and the action still works after any view has gone. `RememberOpenWindow` on the window and the menu bar icon is a second source. If no action is available, the delegate returns `true` and leaves the reopen to AppKit. The menu bar's Open command, Settings › Open Controller Settings and notification clicks all use `MainWindow.show()`. In menu-bar mode the activation policy follows the windows. It becomes `.accessory` (no Dock icon) only when a window closes, or the setting is turned on, and no window still counts. It becomes `.regular` when a window becomes key or main, or changes occlusion, when the app becomes active with a window, or when the setting is turned off. The icon is never removed when the app becomes active, because SwiftUI may not have put a new window on screen by then, and removing it would make it flicker. A window counts when it is visible or minimized, can become main and is not an `NSPanel`. That leaves out the status bar windows, menus and floating notes (HUD, overlays, routine recorder), and includes the stream, profile editor, input test and Settings windows. The menu bar's Open command uses the same `MainWindow.show()`.

Evidence: a small test app with the same scenes (a `library` WindowGroup, a MenuBarExtra and a borderless `NSPanel`) using this file. With the menu bar on, closing the window switched the policy to `.accessory`. Opening the app again (`open` on the bundle, which sends the reopen event) called the delegate with `hasVisibleWindows` false, reopened `library-AppWindow-1` and switched back to `.regular`. With the menu bar off, the app kept running in the Dock after the window closed, and opening it again reopened the window. The SwiftUI window identifier is `library-AppWindow-<n>`. A second run with only the App-level action (no view capture) reopened a closed window, and opening the app with the window minimized un-minimized it. Builds, unit tests and the UI check pass in both apps. Not yet tried in the installed app (a running Nokcandu is not quit for testing). Known limits, not verified: the controller overlay's window is removed with `orderOut`, so in menu-bar mode the Dock icon can stay after it until the next window closes. When a window from another path (for example a stream started from the menu bar) turns the Dock icon back on after the app is already active, macOS can keep showing the previous app's menus until the next app switch.

Scope: Nokcandu and Nokcandu-Launcher, every user. Migration: none, as only the window behaviour changes and the setting is kept. Undo: install the previous release. With the menu bar icon off, Quit (⌘Q or the Dock menu) now ends the app; closing the window no longer does.

### On-screen notes: one frame function for the window and the stream

December 24, 2026 (GitHub issue 26). Notes appear in two ways: a borderless panel (AppKit coordinates, origin at the bottom left, placed in the screen's visible frame) and, over a full-screen stream, a picture drawn into the stream's frames (points from the top left of the whole screen). Each used to compute "centred, 90 points from the bottom" separately. The new note position is computed once in `PadNotePosition.frame` (NokcanduCore); the stream uses `streamFrame`, which calls it with the whole screen and flips the result, so the two cannot drift apart. The stream is placed within the stream window's frame, not the screen's: in macOS full screen on a notched Mac the window, and so the drawable, already starts below the notch, and measuring from the screen would count the notch twice (an earlier draft did; the old fixed bottom position was off by the notch height for the same reason). The top is clipped to `safeAreaInsets.top` only where the window reaches it (the covering window for notch-area resolutions). The layer colour shown on screen (overlay layer dot and layer note) now comes from `LayerLightColour.marker` instead of two copies in `ControllerOverlay`. The per-profile `showLayerNote` gates only layer notes, and extra Mac controller seats read their own profile, not the main one. Scope: every user's notes; the default position is unchanged. Migration: none. Undo: see [Controller overlay](controller-overlay.md#on-screen-notes-position-layer-colour-and-per-profile-layer-notes). Status: unit tests pass; not yet tried in the installed app over a game or stream.

December 30, 2026 (GitHub issue 26). The gyro on/off note is now per profile like the layer note: `Profile.showGyroNote` (nil = shown, inherited through `PadProfiles.top`), read in `DesktopPad` only (seats show no gyro notes). The two note toggles first moved from the Rumble section into an "On-Screen Notes" section; superseded below by the Notifications panel. Scope: all profiles; unset means shown, so nothing migrates. Undo: see [Controller overlay](controller-overlay.md#on-screen-notes-position-layer-colour-and-per-profile-layer-notes). Status: unit test passes; not tried in the installed app.

### Streams optional: decide "fresh install" from the completed welcome, never from the absent preference alone

December 30, 2026 (0.17.3). Fresh installations now start with the remapper only (`AppFeatures.freshInstall =
[.profiles]`). The saved feature list (`enabledFeatures.v1`) is absent both on a fresh installation and on an older
installation whose owner never changed features, so its absence alone can't choose the new default: that would have
hidden Streams from existing streamers on update. `AppFeatures(defaults:)` reads `welcomeDone` instead: absent list +
welcome completed keeps every feature, absent list + no welcome gives the remapper only. `welcomeDone` alone is not
enough either: before 0.14.5 the welcome appeared only for an empty library, so saved streaming hosts
(`streams.json`) also count as an existing installation. Reading never writes the
list. The one-time "Streams is now optional" notice uses the same test and is chained after What's New and the Games
notice (the Games notice itself now waits for What's New), since two SwiftUI sheets set at once on the same view
show only one. The sheet's "shown" flag is not written under the inert layout-check model. Scope: every installation; existing
choices unchanged; no data touched. Evidence and Undo: [Optional features](optional-features.md#streams-became-optional-0173).
Status: unit tests and UI check pass; not tried in the installed app.

## The game launcher is now Nokcandu-Launcher (December 30, 2026)

Nokcanlaunch was renamed Nokcandu-Launcher (repository `seastwood/Nokcandu-Launcher`). Its bundle identifier stays
`io.github.seastwood.nokcanlaunch`, so `CompanionLauncher` and Settings › Addons find installed copies of either name, and the
launcher connection is unchanged. Only names and links changed here. What was kept and why is recorded in the launcher's
`docs/rename-to-nokcandu-launcher.md`.

## Remapping can no longer be turned off (December 30, 2026)

Remapping is Nokcandu's core, so the Settings › General switch is gone and the welcome offers only Streams. The rule
lives in the shared model (`AppFeatures` always contains `.profiles`, also for choices saved by earlier versions, including an empty
list), so no view or service can end up with Remapping hidden. Scope: every installation; saved profiles and
choices are not rewritten. Verified: full unit suite (866, 1 skipped) including a test that a saved list without
`profiles` still reads as Remapping on. Not yet tried in the installed app. Details and Undo:
[Optional features](optional-features.md#behavior-and-preservation).

## Profile editor: the schematic keeps a 700 pt picture when the settings float (December 30, 2026)

The schematic draws cleanly only from 564 pt (mapping check at 400–540 pt: lines to the middle buttons find no clear
way across a small controller body; PlayStation's Guide line fails first, at 540 pt). The picture pane's minimum
under floating settings was 540 pt for both views, so the schematic, now the default, was drawn at 522 pt in common
window sizes. The minimum is now per view: 700 pt for the schematic, 540 pt for the compact picture. Below a 564 pt
drawing (an editor narrower than about 600 pt) the compact picture is shown without changing the saved choice. The
mapping check covers 564 and 682 pt. A routing change for 540 pt was not attempted: it would not be reached. Scope:
every installation; nothing saved is rewritten. Verified: unit suite (866, 1 skipped), UI check and mapping check
pass. Details and Undo: [Controller mapping views](controller-mapping-views.md).

## Appearance: System, Light or Dark in Settings (December 30, 2026)

Nokcandu already followed the Mac's Light or Dark appearance: only the stream stats forced a scheme, and app
surfaces use semantic colours. Settings › General › Appearance now offers System (default), Light and Dark, applied once
through `NSApp.appearance` so every window follows it without a restart. Surfaces over games and streams (stream
status, controller overlay, on-screen notes, menus and keyboard) keep explicit dark colours in every choice; the stream window's
`appearance` is now `.darkAqua`. Fixed for Light: unlit stick and touchpad labels on the controller pictures had
dark text on translucent black (mid grey in Light, about 1.5:1) and now use a chip that is white in Light; the
Controller Input Test area re-resolves its layer colours on an appearance change; the Routines capsule's
white-only stroke uses `separatorColor`. Scope: every installation; an unset key
means System, so existing installs see no change. Verified: unit suite (869, 1 skipped, including
`AppAppearanceTests`), UI check and mapping check pass; light pictures checked by eye. Not checked: the running
app switched between choices by hand. Details and Undo: [Appearance](appearance.md).

## Streams as an addon bundle: SwiftPM links same-package libraries statically (December 30, 2026)

Streams is now built as `Contents/PlugIns/Streams.nokaddon` and loaded only when it's turned on (phase 1b of
[Addons, connectors and plugins](plugin-architecture.md#6-addons-streams)). Two findings worth keeping:

- **Shared code must be another package's dynamic product.** In SwiftPM (verified with Swift 6.4 on a test package),
  a `.library(type: .dynamic)` product is still linked statically into other products of the same package, so the
  app and the addon would each have carried a private `NokcanduCore` with its own singletons. The shared library
  is therefore the dynamic product of the local package `Packages/NokcanduShared` (symbolic links to the existing
  `Sources` folders); the test package showed one `ObjectIdentifier` for a singleton seen from the app and from a
  loaded bundle only in that layout.
- **`nokcandu-settings` must stay self-contained.** The updater copies it out of the app as `replace-helper`, and
  recovery copies keep it as `restore-helper`; linked against `@rpath/libNokcanduCore.dylib` it wouldn't start there.
  It links the static product `NokcanduCoreStatic`, and `build-app.sh` stops if it ever depends on the dynamic
  library. Any other executable copied out of the bundle needs the same treatment.

Also: `build-app.sh` removes SwiftPM's absolute build-folder search path from the binaries (it named the build
machine's home folder). Scope: every installation of the next release; saved Streams data is read unchanged by the
same code, now in the addon. Verified: unit suite (872, 1 skipped), UI check (it loads the addon and fails without
it) and mapping check; on a copy of the built app, the addon loads from `Contents/PlugIns`, and is refused with a
changed build number or an Info.plist altered after signing. Not yet verified: a stream started from the installed
app built this way, and turning Streams on and off in the running app. Undo: install the previous release.

December 30, 2026 (GitHub issue 26, follow-up). The per-profile note switches were not found: they sat in the Rumble inspector, reachable only through a small picture button. Added a global "Per-profile notification settings" switch (Controller Settings › Gyro and notes; key `padNotesPerProfile`); off, every profile follows the global note settings and the profile toggles show disabled with an explanation; on, they apply. The group was also shown in the Gyro inspector (superseded: it is now the bell-button Notifications panel). Migration: unset counts as on only if a saved profile already has its own note switch. Known limits (unverified fixes): an open profile editor does not refresh until reopened after the switch changes; deleting the last override while the key is unset flips the default to off. Undo: turn the switch off. See [Controller overlay](controller-overlay.md).

December 30, 2026 (follow-up to issue 26): the per-profile note toggles moved again, from the Gyro and Rumble panels to their own **Notifications** panel behind a bell button in the layer tool strip (`Part.notifications`). Lesson: a setting that applies to several features belongs in its own place, not inside one of them. Scope: all profiles; no data change. Undo: none needed (the saved keys are unchanged). Status: builds; not tried with a controller.

## App Store sandbox: what a sandboxed remapper can reach (December 30, 2026)

A sandboxed test app (`Tools/sandbox-probe`, never part of Nokcandu) measured what an App Store edition could do on
macOS 27.3. Verified: `IOHIDDeviceOpen` needs `com.apple.security.device.usb`/`.bluetooth` (without them the sandbox
denies `IOHIDLibUserClient` for every device) and then succeeds for non-keyboard devices. Connecting to a unix socket
in `/tmp/nokcandu-<uid>/` is denied (`network-outbound`) even with a read-write absolute-path exception and
`network.client`. A Mach-service XPC lookup needs a temporary exception. A unix socket served from the app's own
container accepts unsandboxed peers without a prompt, and `getpeereid`/`LOCAL_PEERPID` work. Reading the peer's code
signature works only when its bundle is readable to the sandbox (`/Applications` yes, `/tmp` build folders no; the
error is `100001`, i.e. `EPERM`). Lesson: a sandboxed Nokcandu's link protocol has to serve from its container, and
its trust check needs a fallback for connector hosts outside `/Applications`. Not verified yet: `CGEventPost` keys,
held keys and relative mouse movement under the post-event permission, real controller input, app groups. Scope:
design only; no shipped behaviour changed, nothing to migrate. Details:
[investigation](investigations/app-store-sandbox-probe-2026-12-30.md). Undo: not applicable.

## Streams downloaded on install: pin the addon's checksum in the app (December 31, 2026)

Phase 1c of [Addons, connectors and plugins](plugin-architecture.md#phase-1c-as-built): Streams is no longer inside
the app but downloaded from the release (`Nokcandu-Streams-<version>.zip`) into
`~/Library/Application Support/Nokcandu/Addons/Streams/<version>-<build>/`. Findings worth keeping:

- **Pin the download in the app, not in the release.** `build-app.sh` writes the zip's SHA-256 into the app's
  Info.plist before signing the app, so the signed app names the one file it accepts. The download source then
  needs no trust (no GitHub API call, no digest lookup), and a development folder can stand in for the release
  (`NokcanduAddonSource`). The manifest and signer checks still run before every load.
- **The previous version's updater can't install the next version's addon.** The replacement helper is the running
  (old) app's `nokcandu-settings`, so "install before the first launch" only holds for updates made by 1c or later.
  For the move to 1c, DMG installs and Homebrew, the first launch with Streams on installs the addon itself.
- **One folder per version and build.** The updater installs the next addon while the current one is loaded, and
  going back one version finds its addon still there; everything older is pruned after a successful load.
- **Deleting a loaded bundle is safe; unloading Swift code isn't.** Remove deletes the files and the mapped code
  stays usable until the app quits.

Scope: every installation of 0.17.3 and later. Migration: with Streams on, the first launch downloads it; nothing is
removed or rewritten. Verified: unit suite (881, 1 skipped) with `AddonStoreTests`, UI and mapping checks, and the
bundled app loading the release-built addon from Application Support. Not yet verified: a real GitHub release
download, an update from 1c through the updater, Developer ID (hardened runtime). Undo: Settings › Addons › Remove,
or install 0.17.2.

## Tsuki connector: a macOS Tsuki loads it, a notarized one wouldn't (December 31, 2026)

- **Scope:** the link protocol (`nokcandu_link.h`, `LinkServer`, `LinkConnectors`) and the Tsuki connector in its
  own repository. Shared: any future connector uses the same server, route and C client.
- **Verified:** Tsuki built from source on macOS loads the connector from `core-plugins/` (`tsuki plugins
  check-media` accepts both tables). A host with the hardened runtime refuses a library signed by another team, and
  also one signed by the same team-less identity; `com.apple.security.cs.disable-library-validation` lifts it. So a
  notarized macOS Tsuki needs that entitlement for any third-party native plugin. Use `tests/load_host.c` in the
  connector repository to repeat the check without Tsuki's Homebrew dependencies.
- **Routing:** `DesktopPad` keeps `streamWindow` and `link` apart and resolves `stream` to the one in front, so the
  existing stream paths serve both. Keep `AppRemapperServices.streamRoute` pointing at `streamWindow`: Streams
  compares it with itself to clear its route. A route that can't take keys (`sendsKeysAndMouse == false`) leaves
  them to ordinary Mac posting.
- **Keys must not be lossy:** they travel on the stream socket with a bounded backlog (a stalled connector is
  dropped at 256 KB); only continuous state uses datagrams. A desktop-input mapper that claims nothing still gets
  focused polls whose reports Tsuki forwards, so the user's own keyboard stays with Tsuki.
- **Focus changes:** the link route counts as in front only once `DesktopPad.evaluate` has seen its app's
  process (`runtimePID`), so releases for the previous app still go to the Mac whichever activation observer runs
  first. Leaving the app sends release-all and neutral pads but keeps the roster: an empty roster would unplug every
  controller in the game on each switch.
- **Socket details:** a stream-socket reader must carry a partial message over to the next read (server control
  reader), and a descriptor passed with `SCM_RIGHTS` arrives with the first bytes of its message, so the client
  keeps it until that message is complete. Read a peer's signer through `LOCAL_PEERTOKEN`, not its process ID.
  The signer is displayed, not enforced, in version 1.
- **Unverified:** a real stream through Tsuki, the app routing with Tsuki in front, motion axes and rumble feel.
- **Fresh install and migration:** nothing to migrate; the server only listens. A second Nokcandu doesn't take a
  socket another copy serves. **Undo:** remove the connector from Tsuki (`scripts/install.sh --remove`).
  Details: [Link protocol](link-protocol.md), [investigation](investigations/tsuki-connector-2026-12-31.md).
