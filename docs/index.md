# Nokcandu documentation

The [README](../README.md) introduces the app. This folder holds design notes, implementation references and the engineering record behind them.

## Start here

| Document | Contents |
| --- | --- |
| [Development](DEVELOPMENT.md) | Building, testing and releasing; historical milestones |
| [Engineering learnings](engineering-learnings.md) | Confirmed lessons, the scope of each fix, evidence and open issues. Read this before changing shared behaviour |
| [Windows games moved to Nokcandu-Launcher](windows-games-moved.md) | Why the game launcher left Nokcandu in 0.17, what happens to existing games and settings, and how to undo it |
| [Launcher connection](launcher-connection.md) | The files and sockets through which Nokcandu's profiles reach games run by a game launcher such as Nokcandu-Launcher |

## Features and design

| Document | Contents |
| --- | --- |
| [Streams](streams.md) | The game-streaming client ported from Moonlight: layout, pairing and stream flow, profile passthrough, verified and pending work |
| [PlayStation Remote Play](playstation-remote-play.md) | PS5 and PS4 as stream hosts through chiaki-ng: protocol coverage, Sony's limits, stages and open questions |
| [Controller overlay](controller-overlay.md) | The 3D controller overlay for streaming: where it shows, settings, the model, gyro motion, profile buttons, saved styles and efficiency; on-screen notes (position, layer colour, per-profile layer notes) |
| [DualSense effects](dualsense-effects.md) | Adaptive triggers in profiles and layers, the DSX bridge for game mods, and who controls the triggers when |
| [Routines](routines.md) | Timed keyboard, mouse and controller playback: steps, running and stopping, recording, terms-of-service warning |
| [Advanced controller remapping](advanced-controller-remapping.md) | Absolute pad regions, drawn gestures, trigger arbitration, alternate menus, local DSU motion, compatibility and acceptance limits |
| [Appearance](appearance.md) | Settings › General › Appearance (System, Light, Dark), how it is applied, and the surfaces that stay dark on purpose |
| [Controller mapping views](controller-mapping-views.md) | The profile editor's compact and schematic pictures: labels and modifier symbols, caption fitting, schematic routing rules, the mapping check and the live test's timeline |
| [Custom controller layouts](custom-controller-layouts.md) | Pictures of your own for any controller (GitHub issue 23): the `.nokcandu-layout` format and [JSON Schema](controller-layout.schema.json), ControllerKeys import, which picture a profile shows, correcting a layout in the app (Edit Layout), Settings › Controllers › Layouts, and instructions for AI coding agents |
| [Controller capabilities](controller-capabilities.md) | Connection-specific evidence, unsupported outputs and hardware validation gates |
| [More controllers](more-controllers.md) | Controllers read with Nokcandu's own drivers, following SDL's HIDAPI drivers |
| [Steam Controller (2026)](steam-controller-2026.md) | Steam Controller (2026) support and mappings |
| [Steam Controller over Bluetooth](steam-controller-bluetooth.md) | The original Steam Controller over Bluetooth |
| [Nintendo Switch 2 controllers](switch-2-controllers.md) | Switch 2 Pro Controller and GameCube controller over USB |
| [Link protocol](link-protocol.md) | How connectors such as the Tsuki connector connect to Nokcandu: sockets, messages, roles and trust, routing while the connector's app is in front, limits |
| [Optional features and update notifications](optional-features.md) | Welcome/General feature choices, Settings › Addons and Streams off on fresh installations (0.17.3), preserved data and running sessions, feature-scoped services, version ignores, badge priority and Undo |

## Plans and proposals

| Document | Status |
| --- | --- |
| [Xbox Cloud Gaming](xbox-cloud-gaming.md) | Scrapped; dropped completely December 18, 2026. Specification and terms-of-service review, kept for reference |
| [Addons, connectors and plugins](plugin-architecture.md) | Design (December 30, 2026) and phases 1b–1c as built: Streams as a first-party addon downloaded from the release (pinned SHA-256, signer check) and loaded only when on, the launcher as a companion app, a local link protocol for connectors such as Tsuki (output) and game hosts (input), limits that depend on others, App Store constraints, repository layout |
| [Overlay cosmetic packs](cosmetic-asset-packs.md) | Proposal: paid overlay looks as separately licensed data packs, manifest format, GPL boundary, sourcing rules and stages |

## Testing and release

| Document | Contents |
| --- | --- |
| [Controller release checklist](controller-release-checklist.md) | What to try on each controller and connection before a release: connect, hand-off, layers, lights, rumble, quit |
| [Controller overhaul testing](controller-overhaul-testing.md) | Staged app, in-app input test, feature checklist, game/hardware procedures and Undo |
| [Hands-on checks, December 3, 2026](testing/hands-on-2026-12-03.md) | Features added in 0.15.9 that need manual verification |
| [Release notes](../release-notes/) | User-facing changes by version |

## Engineering record

Dated investigations and handoff notes. Each is a point-in-time snapshot: where it conflicts with the current source or with [engineering learnings](engineering-learnings.md), the newer source wins.

### Handoffs

| Date | Document |
| --- | --- |
| 2026-11-16 | [Handoff: new controller support (for review and release)](handoffs/controller-support-handoff-2026-11-16.md) |

### Investigations

Investigations into running Windows games (Wine, game stores, launchers, game fixes, storage, IPX networking and the game microphone) moved to the [Nokcandu-Launcher repository](https://github.com/seastwood/Nokcandu-Launcher/tree/main/docs/investigations) with the game launcher.

| Date | Investigation | Summary |
| --- | --- | --- |
| 2026-12-31 | [Tsuki connector on macOS (phase 2)](investigations/tsuki-connector-2026-12-31.md) | A macOS Tsuki build loads the connector; hardened-runtime library validation refuses other teams' libraries; protocol and connector tests; Tsuki issue filed as Nonary/Tsuki#2 |
| 2026-12-31 | [Streams as a download (phase 1c)](investigations/streams-addon-download-2026-12-31.md) | The addon zip pinned by SHA-256 in the app, the versioned install folder, first-launch install for streamers, updates bringing the matching addon, what is still unverified |
| 2026-12-30 | [App Store feasibility: sandbox probe](investigations/app-store-sandbox-probe-2026-12-30.md) | Sandboxed test app: HID needs the USB/Bluetooth entitlements and then opens, `/tmp` sockets and Mach lookups are refused, a socket in the app's own container works for unsandboxed connectors; posting events still needs a person to allow it |
| 2026-12-30 | [Streams as an addon bundle](investigations/streams-addon-bundle-2026-12-30.md) | Phase 1b: why the shared library is another package's dynamic product, the update helper kept self-contained, what moved across the boundary, sizes and what is still unverified |
| 2026-12-23 | [Release run dropped before it started](investigations/release-runner-not-acquired-2026-12-23.md) | No free `xcode-27` runner within GitHub's wait; evidence, automatic re-run of such runs, alternatives ruled out |
| 2026-12-23 | [Windows games split into Nokcandu-Launcher](investigations/windows-games-split-2026-12-23.md) | What was removed, what stays (the launcher connection), migration of settings and saved data, verification and open follow-ups |
| 2026-12-18 | [One controller typing another's profile; Use on the Mac](investigations/controller-profile-crossover-2026-12-18.md) | GitHub issue 22: unknown and taken-copy controller input kept out of player 1's profile, kind/elimination matching, per-controller Use on the Mac |
| 2026-11-19 | [Moonlight PC 6.2.0 review](investigations/moonlight-qt-6.2.0-review-2026-11-19.md) | Upstream core loss-recovery fixes, extended keys, HDR metadata, full-range default, DualSense adaptive triggers, client ID, ⌃⌥⇧K, what was left out and why |
| 2026-11-19 | [Metal renderer and latency](investigations/metal-renderer-2026-11-19.md) | Why Metal, what was ported from Moonlight, V-sync off, newest-frame drawing, fallback, decode-to-screen measurement and how to compare renderers |
| 2026-11-18 | [sc-controller remapping comparison](investigations/sc-controller-comparison-2026-11-18.md) | Verified feature candidates, Nokcandu overlap, recommended priorities and platform limits |
| 2026-11-17 | [Streaming stalls and statistics](investigations/stream-stalls-and-statistics-2026-11-17.md) | VoidLink Integration comparison, controller-independent activity protection, richer statistics, separate compact graphs and pending no-controller acceptance |
| 2026-11-17 | [Receiver stalls and report rates](investigations/controller-receiver-stalls-and-rates-2026-11-17.md) | Receiver capture retention, missing-feature-reply recovery, callback-rate diagnostics, delivery audit and hardware validation limits |
| 2026-11-17 | [Controller ownership, 2026 diagram and pad angle](investigations/controller-ownership-and-picture-2026-11-17.md) | Steam direct-reader exclusivity, annotation geometry, all-behavior pad angles, hardware limits and Undo |
| 2026-11-14 | [Handoff — November 14](investigations/handoff-2026-11-14.md) | State after 0.13.2: what is released, confirmed, shipped but unconfirmed and open; install and confirmation cautions |
| 2026-11-13 | [Steam pad jitter while moving](investigations/steam-pad-moving-jitter-2026-11-13.md) | Haptics ruled out from the recording, filters compared (low-pass, line prediction, One Euro), the noise-proportional filter built, measured jitter and lag (confirmed in testing); then the Mac pointer's choppiness traced to two sources overwriting each other's moves (`PadPointerContinuity`), also confirmed |
| 2026-11-13 | [Handoff — November 13](investigations/handoff-2026-11-13.md) | The open Steam Controller trackpad jitter while moving (data, recorder, leads, constraints) and everything done since 0.12.18: streams, VBAN, emulated controllers, fed controllers, rumble, profile recovery, memory fix, verification status |
| 2026-11-13 | [Gyro quiet calibration](investigations/gyro-quiet-calibration-2026-11-13.md) | Hand-held gyro recording, why the quick automatic measurement replaced good calibrations, the 5-second quiet rule and its trials, silent corrections, carry-over across engine rebuilds; awaiting confirmation |
| 2026-11-11 | [Steam Controller wireless profile source](investigations/steam-wireless-profiles-2026-11-11.md) | Receiver slots, verified mode exchange and input receipt, connection safety, testing and Undo |
| 2026-11-11 | [Wired Steam Controller and general headphone mappings](investigations/steam-wired-head-mappings-2026-11-11.md) | Wired original Steam Controller in Wine, and headphone motion mappings |
| 2026-11-11 | [Settings alignment and per-profile controller labels](investigations/settings-profile-labels-2026-11-11.md) | Shared control alignment, label persistence, migration and installed verification |
| 2026-11-11 | [Afternoon controller priorities](investigations/controller-priorities-2026-11-11.md) | Priority list, routing investigation and deferred BF2 handoff |
| 2026-11-11 | [Mouse/gyro radial menus](investigations/controller-mouse-menus-2026-11-11.md) | Directional selection, action titles and cancellation/compatibility checks |
| 2026-11-11 | [Controller handoff — November 11](investigations/controller-handoff-2026-11-11.md) | Verified controller routing/takeover, independent trackball behavior, installation evidence and remaining priorities |
| 2026-11-11 | [November 11 field-test report](investigations/controller-field-tests-2026-11-11.md) | Screenshot-backed regression checklist and follow-up validation |
| 2026-11-11 | [Controller click jump, Steam pad feel and library/editor polish](investigations/controller-click-jump-and-polish-2026-11-11.md) | Why clicks moved the cursor (three causes), the Steam Controller's built-in button actions, the stale-pointer driver fix, pad smoothing/angle, categories and the responsive editor |
| 2026-11-10 | [Original Steam Controller receiver and Wine research](investigations/steam-controller-2015-2026-11-10.md) | Receiver-off inventory, opt-in native vendor HID feasibility, profile-mapping gaps and controller-on acceptance gates |
| 2026-11-10 | [Signing, motion pause, routing and sidebar follow-up](investigations/signing-routing-sidebar-drives-2026-11-10.md) | Permission identity, profile headphone sources, held-output tester, shared motion-off behavior, real Wine routing/enumeration fixes, layout issues and duplicate external-drive investigation |
| 2026-11-10 | [Controller overhaul implementation and progress](investigations/controller-overhaul-2026-11-10.md) | Architecture, capability boundaries, incremental changes, test evidence, remaining hardware gates, migration and Undo |
| 2026-11-10 | [Controller field-test follow-up](investigations/controller-field-tests-2026-11-10.md) | Headphone hold/layer activation, Overwatch coordinate validation, BF1942 capture routing and reproduced Pro Controller false button transitions |
| 2026-11-03 | [Nokcandu app-version rollback](investigations/app-version-rollback-2026-11-03.md) | Verified local/remote app replacement, independent recovery, preserved user data and failure safety |

## Recording new findings

Update these documents in the same change as the implementation:

1. State the symptom, affected versions and hardware, and how it was reproduced.
2. Separate a confirmed cause from a hypothesis or a correlated log message.
3. Record the change that worked **and** unsuccessful comparisons worth avoiding.
4. Identify the scope: shared infrastructure, one controller family or connection, streams, or one verified binary build.
5. Link the implementation and tests, and say what verification covered (startup, menus, gameplay, sound, input, restart or update recovery).
6. Describe fresh-install behaviour, migration, backup and Undo, and remaining limits.
7. Update the current status when new evidence supersedes a result; keep dated investigations as historical snapshots.

Keep credentials, account identifiers, personal names and paths, raw session logs, copyrighted game or runtime binaries, and machine-specific backups out of the repository. Use portable paths (`~/…`) and record checked hashes instead.
