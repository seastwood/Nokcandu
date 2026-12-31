# Sandbox probe (App Store feasibility)

A throwaway pair of apps that answers whether a sandboxed (App Store) edition of the remapper can do its job. It is
built outside the repository into `/tmp/nokcandu-sandbox-probe/build`, never installed, and never part of Nokcandu.
Results and their interpretation are in
[the investigation](../../docs/investigations/app-store-sandbox-probe-2026-12-30.md).

- `Probe.swift`: the sandboxed app, built in three entitlement variants with their own bundle IDs and containers:
  - `bare`: App Sandbox only.
  - `full`: plus `device.usb` and `device.bluetooth` (and an app group when the signing certificate has a team ID).
    This is what an App Store remapper would ship with.
  - `exception`: `full` plus temporary exceptions (Mach lookup of the peer's service, read-write on
    `/private/tmp/nokcandu-<uid>/`) and `network.client`, to measure what only an exception would allow.
- `Target.swift`: the unsandboxed peer, standing in for a game or a connector host such as Tsuki. It records the
  key and mouse events it receives, serves a socket in `/tmp/nokcandu-<uid>/`, connects to the socket the probe
  serves in its container, and in `--xpc-agent` mode runs as a launchd agent with a Mach service.
- `build.sh`: builds all of them. Signs with `PROBE_SIGN_ID` (an identity hash), else the identity `build-app.sh`
  uses, else ad-hoc.
- `run.sh [bare|full|exception] [--request-post] [--hid-seconds N]`: runs one variant against the target and prints
  the probe's results (one JSON line per test), what the target received, and the sandbox's denials. Copies are
  kept as `report-<variant>.jsonl` and `target-<variant>.json` in `/tmp/nokcandu-sandbox-probe`.

## Running the input tests

Posting events needs the user's permission, which only a person can give:

1. `Tools/sandbox-probe/run.sh full --request-post`. macOS asks whether `Probe-full` may control the computer;
   allow it in System Settings › Privacy & Security › Accessibility.
2. Connect a controller (USB, then Bluetooth if possible) and run `Tools/sandbox-probe/run.sh full --hid-seconds 8`.
   Press buttons and move a stick when the probe's `hid-waiting` line would appear (right after the target window
   opens). Don't touch the keyboard or mouse otherwise: the probe types into the target and moves the pointer
   (about 200 × 100 points, then the same distance as relative movement with the cursor captured).
3. Remove `Probe-full` from the Accessibility list afterwards.

What to read in the output:

| Line | Works when |
| --- | --- |
| `hid` | `controllers` lists the pad with `open` `0x00000000` and `inputValues` > 0 |
| `post-access` | `after` is `true` |
| target `keys` | `11` (B, posted to the target's process), `0` (A), `1` (S, held with repeats), `2` (D, held 1 s without repeats) and `3` (F, with `shift`) each have a down and an up; S has repeats; D's `heldSeconds` is about 1 |
| target `mouseFree` / `mouseCaptured` | about (200, 100) and (−150, 250), 50 events each |

The target swallows the keys it receives. The probe types only while the target is in front and stops if another app takes the front; the cursor-capture keys go straight to the target's process. It quits after 90 seconds at the latest,
and `run.sh` stops it and the launchd agent when it ends.
