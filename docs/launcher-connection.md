# Launcher connection

Nokcandu is a controller remapper and streaming client. It doesn't install, launch or change Windows games. Since
0.17 that is done by [Nokcandu-Launcher](https://github.com/seastwood/Nokcandu-Launcher), a separate app (see
[Windows games moved to Nokcandu-Launcher](windows-games-moved.md)). This document describes the small, optional
protocol through which Nokcandu's controller profiles still reach games such a launcher runs, so that people who
want both can use them together.

The protocol is the one game apps made by Nokcandu 0.16 and earlier already speak, unchanged. Those game apps
carry their own copy of the helper, so they keep working with Nokcandu 0.17 and need no update. Nokcandu-Launcher keeps
the helper side; Nokcandu keeps only the reading side, in `Sources/NokcanduCore/LauncherConnection.swift`, with
tests in `Tests/NokcanduCoreTests/LauncherConnectionTests.swift`.

## Scope and guarantees

- Everything here is optional. With no launcher game on the Mac, none of it runs and Nokcandu behaves as for any Mac
  app.
- Nokcandu only reads a launcher game's files and sends datagrams to sockets the game's helper created. It never
  writes into a game app, its Windows environment or its saves. A test checks that recognising a game leaves the
  game app's files unchanged.
- The launcher owns everything inside the game: its Wine engine, its controller driver and its settings.

## Recognising a launcher game

When an app comes to the front, Nokcandu checks whether it is a launcher game: the app (or, for a program inside
a game app, the enclosing `…/<Game>.app/Contents/SharedSupport/GameApp/<Program>.app` wrapper) contains
`Contents/SharedSupport/nokcandu/nokcandu-rawmouse.dylib`. That is a single file-existence check per app switch.
Nokcandu's own process is never treated as a game.

## What Nokcandu publishes

In `~/Library/Application Support/Nokcandu/`, for every helper to read:

| File | Meaning |
| --- | --- |
| `controller-profiles-off` | Present while all controller profiles are off |
| `controller-profiles-everywhere` | The id of the profile set to apply everywhere, if any |
| `controller-profiles-everywhere.map` | That profile compiled to the pad engine's text format |
| `controller-calibrate` | Touched to ask for a gyro calibration |
| `controller-players` | Which player each connected controller is (`nokplayers 1`, then one `c …` line per controller; see `ControllerRoster.playersText`) |

Nokcandu also listens on `controller-rumble.sock` (Unix datagram) in the same folder for rumble a game asks for on
a controller only Nokcandu can rumble (`nokcandu-rumble 1 <vendor hex> <product hex> <low> <high> <ms> <name>`,
`ControllerRumble.Request.parse`).

## What the helper offers

In the game app's `Contents/SharedSupport/nokcandu/` folder:

| File | Meaning |
| --- | --- |
| `pad-active` | The process id of a game process running a profile of its own. While it matches the game in front, Nokcandu leaves the controller to the game and its menu shows "*Game*: its launcher's profile" |
| `pad-players-seen` | `pid <n>`, then `<controller key> <player>` lines: the player each controller became in the game. Ignored once that process has exited |
| `pad-feed` | The path of a datagram socket for a controller Nokcandu reads itself (the original Steam Controller). Messages are 4 bytes: kind (1 button, 2 axis), code, and a signed 16-bit value |

In Nokcandu's private socket folder `/tmp/nokcandu-<uid>/` (a real directory owned by the user with mode 0700;
Nokcandu refuses any other):

| Socket | Meaning |
| --- | --- |
| `nokcandu-pad-<uid>-<pid>.sock` | Keys, mouse buttons and relative mouse movement for the game process `<pid>` while it is in front. Messages are 12 bytes: kind, down, a 16-bit code, and 32-bit dx and dy |
| `nokcandu-pad-<uid>-<pid>.sock.buttons` | Present when the helper accepts mouse buttons through the socket |

Nokcandu removes leftover sockets whose process has exited (`PadSocketLeftovers`). For games started before
November 14, 2026, it also looks in `/tmp` itself.

## Changing the protocol

The two sides now ship separately, so a change must keep working with the other side's older versions:

- Add new files or message kinds rather than changing the meaning of existing ones, and ignore unknown ones.
- Keep the file names and formats above stable. Game apps made by Nokcandu 0.16 and earlier will never be updated by
  Nokcandu.
- Record any change here and in Nokcandu-Launcher's copy of this document in the same release.
