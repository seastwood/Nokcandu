# Routines

Controls → **Routines** (December 9, 2026): timed keyboard, mouse and controller actions that Nokcandu plays back once,
a number of times or until stopped. A utility kept apart from controller profiles: a routine is started from its page,
the menu bar, a key of its own, or a controller button set to **Routine** (`Output.routine(id)`, token
`routine:<id>`). A profile only starts and stops a routine; what the routine does stays in the routine. The compiled
profile numbers its routines (`PadProfiles.routineIDs`: every routine id in the profile's stack, sorted, at most 32),
the engine reports a press as `sink.menu(PE_ROUTINE_MENU + n)`, and `DesktopPad` looks the id up again from the same
list. A press starts the routine, or stops whichever routine is running. From a controller nothing is modal: until the
warning has been accepted once on the routine's page, the button only says so. A deleted routine's button does
nothing.

Routine files (`RoutineFiles`): `.nokroutine.json`, `{"nokroutine": 1, "routines": [...]}`, one or several routines.
Export from a routine's context menu or **New Routine → Export All Routines…**; import with **Import from File…** or
by dropping the file on the window. Files over 32 MB, newer formats and empty files are refused; every value is
capped (`Routine.sanitized`). Imported routines get new ids, unused names and no start/stop key another routine
already uses; one identical to a routine here isn't added again. Before adding, a review lists every text the
routines type, whether they work in any app, and whether they repeat until stopped. Tests: `RoutineFilesTests`,
`RoutineButtonTests`.

## Steps

Press, hold or let go of a key, mouse button or controller button (triggers as buttons pulled all the way); click;
move the mouse by a number of pixels, spread over a time in about 8 ms steps; scroll; push a stick in one of eight
directions at a strength for a time; type text; wait. `Routine.timeline` turns the steps into timed actions; a pass
never repeats faster than 50 ms. At most 100 routines of 1,000 steps each, stored in `routines.json` in Application
Support.

## Running

Outputs go through `DesktopPad` (`routineKey`, `routineMouse`, `routineMove`, `routineWheel`, `routinePad`), the same
path a profile uses: the stream in front, a Windows game's controller (PadFeed), or macOS. A start delay (0–10 s,
3 by default) leaves time to switch to the game. Escape always stops a running routine; so do its own key, the Stop
button in the bar at the top of the screen (a non-activating panel, so clicking it doesn't take focus from the game),
the menu bar and its page. Keys Nokcandu sent itself are ignored by the stop and start keys (`PadEventSource`
marker). Everything a routine holds is let go at the end of each pass and when it stops. Running needs Accessibility
permission, like profiles on the Mac.

Repeat: once, a number of times, or until stopped, optionally stopping by itself after a number of minutes.

**Works in**: any app (the default: whatever is in front, as a controller profile) or one app, stored by bundle
identifier and location (`Routine.worksIn`). With one app, a pass starts only while it's in front; if it goes to the
back mid-pass, everything held is let go and that pass plays again from its start once the app is back. The routine's
start and stop key works only in that app. A Windows game's own program inside its Nokcandu app counts as that app
(matched by path). "Nokcandu (streams)" targets Nokcandu's stream windows.

## Pointer position

**Move the mouse to a spot** places the pointer at screen points from the main display's top left
(`DesktopPad.routineMoveTo`: warps it and continues relative movement from there). In a stream in front, the host's
pointer goes to the same spot of the picture instead (`StreamPadRoute.pictureFraction`, sent as an absolute
position, which works while the stream holds the mouse too); recording that starts over a stream first puts the
host's pointer at the Mac pointer's spot, so playback starts from the same place. In a game Nokcandu holds the mouse
for (`PadCapture`), only relative movement applies. A
recording with any mouse action starts with this step at where the pointer was when recording began, so each pass
starts from the same spot and the recorded movement replays from it pixel for pixel.

## Recording

After the start delay, records keys, mouse buttons, movement and scrolling through a listen-only event tap
(event monitors missed trackpad movement and clicks), until Escape or Finish. Clicks on the recording bar are left out
(clicks on Nokcandu's own windows and menus are recorded like any other app's); trackpad movement is kept to fractions of a pixel until it adds up; continuous scrolling is converted to
lines. What Nokcandu itself sends (a controller profile's keys, mouse and buttons) is recorded where it's sent
(`Routines.recordOutput`), and left out of the tap so it isn't recorded twice. `Routine.steps(from:)` inserts waits
(5 ms or more), joins a press and release of the same key or button into one press held that long, and gathers
each continuous movement (no pause over 0.15 s) into one path step with its exact timing. **Join Movements into
Paths** turns older recordings' movement and short-wait steps into path steps that play the same. The step list
shows 50 steps a page, first or last step first, with its controls above the list. Controller steps are added by hand.

Privacy: a recording keeps every key typed while it runs, as plain steps in `routines.json`. macOS keeps password
fields out (Secure Event Input stops key events reaching event taps), and the recording bar says that anything
else typed is recorded. Routines are stored in Nokcandu's Application Support folder only and are never added to
problem reports or diagnostics; nothing about a routine's keys is logged.

## Terms of service

Many online games ban automation, auto clickers and unattended play. The warning is shown at the top of every
routine's page and must be accepted once before the first run (`routinesWarningAccepted`). Nokcandu does not add
anything meant to hide automation (no randomised timing or "humanising").

## Not yet verified

Playback into a Wine game's controller and into a stream; recording inside a game that captures the mouse. Tests:
`RoutinesTests` (timeline, movement spreading, controller actions, recording cleanup, limits, storage).
