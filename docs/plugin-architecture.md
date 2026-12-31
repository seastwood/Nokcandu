# Addons, connectors and plugins

Written December 30, 2026; updated December 31, 2026. Status: **design, accepted as the direction; phases 1a, 1b
and 1c implemented** (1a in 0.17.3: Streams off on fresh installations, Settings › Addons, the notice for existing
users; see [Optional features](optional-features.md#streams-became-optional-0173). 1b: Streams built as the bundle
`Streams.nokaddon` and loaded only when turned on. 1c: the bundle is no longer inside the app but downloaded from the
release when Streams is installed; see section 6, "Phase 1c, as built"). Phase 2 (the link protocol and the Tsuki
connector, sections 5 and 7) is implemented as a preview; see [Link protocol](link-protocol.md) and the
[Tsuki connector investigation](investigations/tsuki-connector-2026-12-31.md). This document
settles the vocabulary, the boundaries and the repository layout for optional parts of Nokcandu. The work that
makes Streams optional and builds the Tsuki connector follows it and should not re-decide these points. Where this
document and [Optional features](optional-features.md) disagree ("not downloadable plugins"), this document
describes the plan and that one describes 0.17's shipped behaviour until the implementation updates it.

Claims marked **verified** were checked in this repository's source or in the Tsuki and Streaming-SDK documents and
headers on December 30, 2026. Claims marked **hypothesis** still need a test build or a reading of a file not yet read.

## 1. Summary

| Question | Answer |
| --- | --- |
| Should optional parts be supported at all? | Yes, in two narrow shapes (below). Not as a general plugin SDK that loads other people's code into Nokcandu. |
| Streaming: addon or plugin? | **Addon**: first-party, built from this repository in the same release, signed with the same identity, installed and removed in Settings › Addons. |
| The launcher? | A **companion app** (Nokcandu-Launcher, to be renamed Nokcandu-Launcher) listed and installable from the same Addons page, connected through the existing [launcher connection](launcher-connection.md). It stays a separate app, not code loaded into Nokcandu. |
| Tsuki? | A **connector**: a small library Tsuki loads (it implements Tsuki's `controller-source/1` and `desktop-input/1`) that talks to the running Nokcandu over a local, versioned protocol. Nokcandu does the remapping; Tsuki gets finished controller states. |
| Is Tsuki an output plugin? | Yes, from Nokcandu's side it is an **output**: remapped controllers go to it. It is also a **feedback source**: rumble and trigger effects from the game come back through it to the real controller. |
| What would an input plugin be? | Anything that delivers controller state *into* Nokcandu's remapper that Nokcandu does not read itself: controllers of remote players arriving at a game host on this Mac (Sunshine), a phone used as a controller or motion source. |
| Sunshine-style virtual controllers? | Two parts. The virtual controller itself is an **output** Nokcandu already has (CoreHID, `MacVirtualController.swift`). Letting a host such as Sunshine hand its remote players' controllers to Nokcandu is an **input connector** over the same protocol. Together, Nokcandu would become the controller back end for a game host on a Mac. |
| Can all of this be done? | Yes, except two parts that depend on others: drawing the 3D overlay into Tsuki's frames (Tsuki's macOS drawing hooks don't support it yet) and virtual controllers in release builds (Apple's entitlement). See section 8. |
| App Store? | A remapper-only App Store edition is possible in principle, but whether it is worth doing depends on a one-day sandbox test (section 9). The design keeps that option open: once Streams moves out, the remapper core holds no GPL code from other projects (one LGPL file still to check), and the downloadable addons can simply be left out of such an edition. |

## 2. Vocabulary

These terms are used in code, settings and docs from now on.

| Term | Meaning | Examples |
| --- | --- | --- |
| **Remapper** (core) | What every installation has: controller drivers, profiles, the pad engine, keyboard/mouse output, the overlay and notes, routines | `NokcanduPadEngine`, `NokcanduCore` (minus Streams), the Controls tab |
| **Addon** | Optional *first-party* code built from this repository, version-locked to the app, loaded into Nokcandu's process after the user installs it | Streams (Moonlight-based streaming and PlayStation Remote Play) |
| **Companion app** | A separate first-party app that works with Nokcandu through a published protocol; installed and opened from the Addons page | Nokcandu-Launcher / Nokcandu-Launcher |
| **Connector** | An integration with *other* software through a published local protocol: the link protocol of section 5 for new ones. The other side is a separate process, or a library loaded by the other app, never by Nokcandu | Tsuki connector, a Sunshine input connector; the launcher connection is the existing, older example |
| **Input** (source) | Something that delivers controller, motion or touch state to the remapper | Built-in HID drivers, GameController, the Steam direct reader, a connector's remote players |
| **Output** (sink) | Something that receives the remapper's results | Keyboard/mouse events, a virtual controller, the launcher socket, Streams, the Tsuki connector, the DSU motion server |
| **Feedback** | What flows back from an output to the physical controller | Rumble, adaptive triggers, lightbar, player lights |
| **Plugin** | Reserved for *other* apps' extension systems (a "Tsuki plugin"). Nokcandu itself has no plugin loader | — |

Direction is always named from Nokcandu's side. Tsuki calls the connector its "controller source"; to Nokcandu the
same thing is an output.

## 3. What exists today (verified)

Nokcandu already has several integration points. None of them is called a plugin, but they are the same shapes:

| Existing part | Direction | Mechanism | Where |
| --- | --- | --- | --- |
| Launcher connection | Output (profiles, players, keys/mouse and the `pad-feed` controller to Wine games), feedback (`controller-rumble.sock`) | Files and Unix datagram sockets in a 0700 per-user folder | `LauncherConnection.swift`, [launcher connection](launcher-connection.md) |
| Virtual controller for Mac games | Output | CoreHID `HIDVirtualDevice` (macOS 15+), needs Apple's `com.apple.developer.hid.virtual.device` entitlement; report formats in `NokcanduPadEngine/virtualpad.c` (Xbox, DualShock 4, Switch Pro) | `MacVirtualController.swift` |
| DSU (cemuhook) server | Output (motion) | UDP, port 26760 | `DSUServer.swift` |
| DSX bridge | Input (trigger effects from game mods) | JSON over UDP, 127.0.0.1:6969 | `PadAdaptiveTriggers.swift` |
| Streams | Output, feedback | An addon bundle loaded into the app when turned on (phase 1b) | `Sources/NokcanduStreams`, `Sources/NokcanduAddonKit` |
| Pad engine | Core | Plain C, no system dependencies: `pe_button`/`pe_axis`/`pe_gyro`/`pe_touch`/`pe_dev_*` in, a `pe_sink` of callbacks out | `padengine.h` |

The pad engine's C interface is already the natural shape of the boundary: inputs are button, axis, motion and touch
calls per device slot; outputs are a sink of pad, key, mouse, text and state callbacks. The link protocol in
section 5 carries the same data across a process boundary.

## 4. Why two shapes, and no in-process plugin loader

A general plugin system (third-party `.dylib`s loaded into Nokcandu) was considered and rejected:

- **Permissions.** Nokcandu holds Input Monitoring and Accessibility. Any code loaded into it inherits both and could
  read every keystroke or post input to any app. A connector in another process holds none of them.
- **Signing.** Developer ID builds use the hardened runtime (`NOKCANDU_HARDENED=1` in `build-app.sh`). With it,
  loading a library signed by another team needs the `disable-library-validation` entitlement, which weakens the
  app for everyone and counts against App Store review. Builds without the hardened runtime have no library
  validation at all, so Nokcandu would have to check every loaded library itself.
- **Stability.** The remapper holds controllers exclusively and has held outputs (keys, mouse buttons) to release.
  A crash in loaded code would leave keys held or controllers unavailable. A connector that crashes only drops its
  connection; Nokcandu releases what it was holding (as it already does for the launcher's sockets).
- **ABI.** Swift has no stable plugin ABI between compiler versions for non-library-evolution code. A published C ABI
  for third parties would be a second interface to maintain beside the protocol.

First-party addons don't have these problems: they are signed with the app's identity, built by the same compiler
from the same commit, and refused if their version doesn't match.

## 5. The link protocol (connectors)

One local protocol for every connector, input or output, so Tsuki, Sunshine and future integrations use the same
code in Nokcandu.

- **Transport.** Unix domain sockets in the existing private folder `/tmp/nokcandu-<uid>/` (a real 0700 directory
  owned by the user; Nokcandu already refuses any other). A stream socket for control messages and a datagram socket
  for state, both non-blocking on Nokcandu's side (a full buffer drops the update; the next state replaces it), so a
  stalled connector never blocks the remapper. Each connection gets its own state socket, created for it after the
  handshake on the stream socket, so state can't arrive outside a checked session. On connect Nokcandu checks the
  peer's uid (`getpeereid`) and reads its process (`LOCAL_PEERPID`, then its code signature).
- **Versioning.** Every message starts with a fixed header: magic, protocol major and minor, message type, length.
  The connection opens with `hello` (role: input, output or both; capabilities; the connector's name and version)
  and Nokcandu's reply (accepted major version and capabilities). Unknown message types and trailing fields are
  ignored, as the [launcher connection](launcher-connection.md#changing-the-protocol) already does. A new major
  version gets a new socket name, so old connectors keep working.
- **Messages, first version.**
  - Device arrived/left: slot (0–15), family (Xbox, PlayStation, Nintendo, Steam, other), vendor/product, capability
    bits (motors, triggers, touch surfaces, accelerometer, gyro, battery).
  - Pad state, per slot: button mask, four stick axes, two triggers, accelerometer and gyro (units stated in the
    header: m/s² and degrees per second, the same as Tsuki's), up to two touch contacts per surface, battery.
  - Keyboard and mouse events (key down/up with a layout-independent code, buttons, relative and absolute motion,
    wheel).
  - Feedback, per slot: rumble (low/high, duration), trigger effect, lightbar colour, player light, and a reset.
  - Profile state for display: active profile and layer, so a connector can show it.
- **Rate.** State is sent when it changes and at least as often as the source produces it; the receiver keeps only
  the newest state per slot. No queueing of stale frames.
- **Trust.** A connector that sends *input* to Nokcandu can type and click through it. The first connection from a
  new connector asks the user (Settings › Addons shows it with Allow/Block). The allowed list is keyed by the
  connecting process's code-signing identity (team and identifier, or the executable's hash when unsigned), never
  by the name it reports in `hello`, which any process could copy. Output-only connectors (Tsuki) are allowed
  without a prompt but listed; they only receive what the user's profiles produce.
- **Code location.** The protocol header (`nokcandu_link.h`, plain C, no dependencies) and a small C client live in
  this repository and are licensed so that other projects can include them. Connectors copy a pinned version.

**As built (version 1, December 31, 2026):** as described above, with one change: keys and mouse travel on the
stream socket, not the datagram socket, so a dropped key-up can't leave a key held. Input connectors are refused
until the Allow prompt exists. Details: [Link protocol](link-protocol.md).

The protocol also gives Nokcandu-Launcher a path forward: the launcher connection can move onto it in a later version
while the current files and sockets stay for game apps made by Nokcandu 0.16 and earlier.

## 6. Addons (Streams)

### Shape

Implemented in phase 1b (verified in the build and the checks listed under "Phase 1b, as built" below).

- Streams is its own build product, the dynamic library `NokcanduStreams` (target `Sources/NokcanduStreams`: `Core/`
  was `Sources/NokcanduCore/Streams`, `App/` was `Sources/Nokcandu/Streams`), linking `NokcanduStreamCore`,
  `NokcanduMbedTLS`, `NokcanduOpus` and `NokcanduRemotePlay`. `build-app.sh` wraps it as the bundle
  `Contents/PlugIns/Streams.nokaddon` (executable `Streams`, principal class `NokcanduStreamsAddon`). It stays in
  **this repository**.
- The app and the addon both use the remapper's types. If each linked `NokcanduCore` statically, each would have its
  own copy of every singleton (for example `MacVirtualControllers.shared`), which breaks quietly. So
  `NokcanduPadEngine`, `NokcanduCore` and `NokcanduAddonKit` form one dynamic library, `libNokcanduCore.dylib` in
  `Contents/Frameworks`, shared by the app and the addon.
- **SwiftPM detail (verified with a test package, Swift 6.4).** A product with `type: .dynamic` is still linked
  *statically* into other products of the same package that depend on its targets. Only a dynamic product of
  *another* package is linked dynamically. The shared library is therefore declared in a small local package,
  `Packages/NokcanduShared`, whose `Sources` entries are symbolic links to the repository's `Sources/NokcanduPadEngine`,
  `Sources/NokcanduCore` and `Sources/NokcanduAddonKit`, so the sources stay where they were. The root package depends
  on it with `.package(path:)`.
- `nokcandu-settings` is the exception: the updater copies it out of the app and runs it as `replace-helper`, and each
  recovery copy keeps it as `restore-helper`, away from `Contents/Frameworks`. It links its own copy through the
  shared package's static product `NokcanduCoreStatic`; `build-app.sh` stops if it ever needs `libNokcanduCore.dylib`.
- `NokcanduAddonKit` holds the boundary: the `NokcanduAddon` protocol (start, stop, quit) and `StreamsAddon` (its
  sidebar, detail page, menu bar section and Stream menu, show/end the stream, end it before quitting, a stream
  profile's controller profile, the stream log, the UI-check pages); `Addons.shared` (the loaded addon and the
  running stream, published for the app's views); `RemapperServices`, which the app implements
  (`AppRemapperServices`) and the addon calls for profiles, the controllers Nokcandu reads, rumble, lights, trigger
  effects, controller takeover and what's drawn over a stream; `StreamPadRoute` and `StreamFrameOverlays`, through
  which the remapper sends a profile's output to the stream window and the overlay and notes draw into its frames.
  The settings layout views (`SettingRow` and the rest), `SettledSlider`, `AlignedIconLabelStyle`, `FocusWhilePlaying`
  and the overlay shader moved there too, because both sides use them. The app no longer names any Streams type,
  and the addon no longer names any app type.
- `NokcanduCore` no longer depends on `NokcanduStreamCore`: the app executable and the shared library link no
  streaming code (verified: none of the Moonlight, chiaki-ng or Mbed TLS symbols in either).
- One type moved the other way: the adaptive-trigger effect, used by the core's DSX bridge
  (`PadAdaptiveTriggers.swift`) and `TakeoverPads.swift`, stays in the core as `AdaptiveTriggerEffect` (formerly
  `StreamAdaptiveTrigger`), and the addon uses it from there.

### Phase 1b, as built

- **Loading.** `AddonLoader` loads the bundle the first time Streams is on (at launch from `AppModel.init`, or when it's turned on in
  Settings › Addons or the welcome screen); with Streams off nothing is loaded. Turning it off calls `stop()` (stops
  looking for hosts); a running stream keeps running until it's ended, as before. Swift code can't be unloaded
  safely, so the bundle stays mapped until the app quits. In a development run (`swift run`, the UI and mapping
  checks on the bare executable, never an app bundle) the loader opens `libNokcanduStreams.dylib` from the build
  folder instead, and refuses it when it is older than `libNokcanduCore.dylib` (built against another core).
- **Checks before loading** (independent of where the bundle came from, so phase 1c reuses them): the bundle's
  `NokcanduAppVersion` and `NokcanduAppBuild` must equal the app's `CFBundleShortVersionString` and
  `CFBundleVersion` (`AddonManifest`), and `AppSigner.checkAddon` requires an intact signature from the app's own
  signer: the app's Developer ID team (`NokcanduTrustedTeamID`) or, failing that, the same leaf certificate. An
  ad-hoc development build accepts any intact signature, as the updater does. A refused addon shows its reason in
  Settings › Addons and on the Streams page.
- **Verified** on a copy of the built app with its own bundle ID: the UI check loads Streams from
  `Contents/PlugIns` and passes; with the addon's build number changed it reports "made for Nokcandu 0.17.2 (1), not
  0.17.2 (514)"; with its Info.plist changed after signing it reports the broken signature. Unit tests cover the
  manifest comparison, the signer check (intact, altered, ad-hoc against a signed app) and the entry point's name.
- **Saved data.** File locations and formats are unchanged: `streams.json`, the pairing identity, PlayStation
  registrations and keys, stream profiles and key layouts are read by the same code, now in the addon. The one-time
  clean-up in `StreamsModel`'s start-up (PlayStations kept at home, the old PSN sign-in forgotten) used to run at
  every launch; it now runs the first time Streams is loaded, so for someone with Streams off it waits until they
  turn it on. Nothing is removed.
- **Sizes** (release build, December 30, 2026): app 36 MB; executable 17 MB (was 30 MB);
  `libNokcanduCore.dylib` 5.5 MB; `Streams.nokaddon` 7.6 MB; `nokcandu-settings` 5.2 MB with its own core.
- **Fresh install and migration.** Nothing to migrate: the update replaces the whole app, and the Streams switch
  (`AppFeatures`) keeps its meaning. Undo: install the previous release, which contains Streams in its single
  executable and reads the same files.
- **Superseded by phase 1c.** The bundle no longer ships in `Contents/PlugIns`; see below. The loader still accepts
  one there for a build without a download pin (none is produced any more).

### Phase 1c, as built

December 31, 2026. Verified items are marked; the rest is stated as designed.

- **Release asset.** `build-app.sh` stages the signed bundle in `build/addon-stage`, zips it with
  `ditto -c -k --keepParent` as `build/Nokcandu-Streams-<version>.zip` (+ `.sha256`), and writes the zip's SHA-256
  and byte size into the app's Info.plist (`NokcanduStreamsSHA256`, `NokcanduStreamsSize`) before signing the app.
  The app therefore pins the exact file built with it. `release.yml` publishes the zip next to the DMG in the same
  `gh release create`; `make-dmg.sh` submits it to notarization when Apple credentials exist (a zip can't be
  stapled, and the checksum doesn't change). Verified: a local build makes a 2.4 MB zip (the bundle unpacked is
  7.6 MB) and the app no longer has `Contents/PlugIns`.
- **Download and checks** (`AddonStore`, in `NokcanduCore` so the updater can use it). The URL is
  `https://github.com/seastwood/Nokcandu/releases/download/v<version>/Nokcandu-Streams-<version>.zip`, with no API
  call. The download must match the pinned SHA-256, then is unpacked with `ditto -x -k` into a hidden work folder,
  and the bundle must carry the manifest of this version and build (`AddonManifest`) and pass
  `AppSigner.checkAddon` before it's moved into place. Because the checksum is pinned in the signed app, where the
  zip came from doesn't matter; GitHub's own asset digest isn't needed. The loader repeats the manifest and signer
  checks before every load, and an installed copy that fails them is downloaded again once.
- **Where.** `~/Library/Application Support/Nokcandu/Addons/Streams/<version>-<build>/Streams.nokaddon`. After a
  successful load the current version and the newest other one (the one to go back to) are kept; older versions
  and interrupted downloads are removed.
- **Turning it on.** `AddonLoader.setStreams(on:)` installs the addon first when it isn't there for this version
  and build, showing the progress in Settings › Addons and on the Streams page, then loads and starts it if Streams
  is still on. A failure shows its reason with Try Again.
- **App updates.** `AppUpdate.install`, after the new app's signer check and before anything is replaced, installs
  the new version's addon (verified against the new app's pin, signed like the new app) when Streams is on or any
  version of it is installed. If that fails the update stops and nothing changes. Installing a version without a
  pin (0.17.2 and earlier) skips this: those carry Streams inside.
- **Before the first launch, and the migration.** An update performed by 0.17.2 or earlier, a DMG drag-and-drop and
  a Homebrew upgrade can't run the new code before the new app opens. So the first launch with Streams on and no
  matching addon installs it automatically (the Streams tab shows the download). Nothing is written to the
  preference; `enabledFeatures.v1` keeps its meaning ("Streams wanted"). Offline at that first launch, Streams is
  unavailable until the download succeeds (Try Again, or the next launch). From 1c onwards updates bring the addon
  before restarting.
- **Settings › Addons.** Install (shows the download size) or Remove… (shows the size installed) replaces the
  switch. Remove asks first; **Also remove its data** is off by default and moves `streams.json`, `Streams/`
  (pairing identity, PlayStation registrations and keys) and `Stream Icons/` to the Trash and forgets the
  PlayStation account ID. Controller profiles, including stream profiles' controller profiles, stay. Remove is
  disabled while a stream runs. The removed code stays mapped until the app quits.
- **Development builds** have no release. `build-app.sh --install` and `Tools/dev/install-when-quit.sh` set the
  app's `NokcanduAddonSource` default to the build folder, and `AddonStore` copies the zip from there; the pinned
  checksum and the signer check still apply. A later build overwrites the zip, so an installed development build
  older than the build folder's zip can't install Streams again (checksum mismatch) until the new build is
  installed. `swift run` and the UI and mapping checks still load `libNokcanduStreams.dylib` from the build folder.
- **Verified** (December 31, 2026): unit suite 881 (1 skipped), including `AddonStoreTests`: the pin, the release
  URL, install from a folder, refusal of a wrong checksum and of an addon for another build, replacement of a
  damaged install, pruning, and data removal that keeps controller profiles. UI and mapping checks pass. The built
  app, run from its bundle, loads the release-built addon from Application Support, and without it reports "Streams
  isn't installed".
- **Not verified yet:** a download from a real GitHub release (none exists for 1c yet), an update from 1c to a later
  version through the updater, a Developer ID build (hardened runtime: library validation should accept the
  same-team addon), and the first-launch migration on a Mac other than the development Mac.
- **Undo:** Settings › Addons › Remove (data kept unless chosen), or install 0.17.2, which carries Streams in its
  executable and reads the same files.

### Loading, version and trust

- Installed in `~/Library/Application Support/Nokcandu/Addons/`. Loaded only when installed *and* turned on.
- The bundle's manifest records the app version and build it was made with; the app refuses any other and offers
  the matching download. App updates download the matching addon versions before restarting, so an update never
  leaves an installed addon unusable.
- Before loading, the app checks the bundle's code signature (`SecStaticCodeCheckValidity`) against a requirement
  on the app's own signer: the same Team ID for Developer ID builds, the same signing certificate's leaf hash
  otherwise. Not the app's designated requirement, which names the app's own identifier. It also checks a SHA-256
  listed in the release. For builds without the hardened runtime this check is the only protection, since macOS
  then applies no library validation.
- Downloads come from the same GitHub release as the app (`Nokcandu-Streams-<version>.zip`).

### Settings › Addons

One page lists Streams, the launcher (companion app) and connectors (Tsuki, later others), each with its state
(installed, version, size), Install/Remove, and for connectors Allow/Block. It replaces the Streaming switch in
Settings › General › Features. Removing an addon removes its code only. Paired hosts, PlayStation registrations,
stream profiles and keys stay unless "Also remove its data" is chosen.

### Fresh install and migration

- Fresh install: remapper only; Streams, the launcher and connectors are offered on the welcome screen and in
  Settings › Addons.
- Existing users: the update that introduces addons installs Streams for anyone who has Streaming turned on or has
  saved hosts (`streams.json`), before the first launch of the new version, and shows a one-time notice that
  streaming can now be removed in Settings › Addons. Nothing is removed automatically.
- Undo: Settings › Addons › Install Streams, or install the previous release (its single binary still contains
  Streams and reads the same saved files).

### What the split saves (measured and estimated)

The installed app is 37 MB with a 30 MB executable. The streaming C libraries are about 2.4 MB of object code
(release objects, December 30, 2026: Mbed TLS 1.1 MB, chiaki-ng 0.6 MB, Opus 0.4 MB, the Moonlight core 0.4 MB);
streaming is 11,100 of 47,400 lines of the app's Swift. **Estimate**: a quarter to a third of the executable. The larger
gains are not size: no streaming code, network discovery or background host watching for people who only remap, a
smaller attack surface, and a remapper free of other projects' GPL and AGPL streaming code (section 9). `Info.plist`
entries such as the local network description stay in the app; macOS only asks when the network is used.

A cheaper intermediate step, if the addon download takes longer than planned: build Streams as the same bundle but
ship it inside the app (`Contents/PlugIns`) and load it only when turned on (done as phase 1b). That brings the stability, memory and
boundary benefits without the downloader.

## 7. Connectors

### Tsuki (output, with feedback)

Facts from Tsuki's `docs/core-plugins.md`, `docs/sdk-extensions.md` and the Streaming-SDK headers
`media_provider.h` and `provider_extensions.h` (verified by reading, December 30, 2026):

- A native plugin is a library in Tsuki's `core-plugins/` folder with a JSON binding beside it (for an extra
  controller source: `controller-source.<name>.json` and `core.controller-source.<name>.dylib`). One library can serve
  several contracts through `streaming_get_provider_v1(const char *contract)`. The table's `version` must be
  `STREAMING_MEDIA_ABI` (1).
- `controller-source/1` is exclusive (one runs; a remapper replaces the default rather than stacking). It offers a
  *snapshot* model (Tsuki owns the devices and asks the plugin to map them) and a *source* model,
  `StreamingPadSourceV2` (the plugin owns the devices): primary pad details, extra pads at indices 1–15 kept
  stable, motion in m/s² and degrees per second, two touch surfaces, battery, and `feedback` with rumble, trigger
  motors, waveforms and device reports.
- `desktop-input/1` stacks, claims `input.keys`/`input.mouse`/`input.touch` or single keys, and returns up to 16 reports
  per event (including pad buttons driven from keys).
- On macOS plugins run in Tsuki's own process ("native mode"); the sandbox exists only on Linux and Windows. A
  crash in the plugin ends the viewer.
- Tsuki and the SDK are GPL-3.0-only, compatible with Nokcandu's GPL-3.0.

Design:

- The connector uses the **source model**, not the snapshot model: Nokcandu already owns the controllers (its own
  drivers for Steam, Switch 2, GameCube adapters and others that SDL doesn't read the same way), and Tsuki reading
  them as well would fight over exclusive access.
- The library Tsuki loads stays small: it opens the link to Nokcandu, mirrors slots and states into Tsuki's tables
  and passes feedback back. No pad engine, no profiles inside Tsuki's process, so a fault in Nokcandu cannot crash
  Tsuki and the in-process part has little that can fail. If Nokcandu isn't running, the connector reports no
  controllers and Tsuki shows the plugin's message; it does not silently fall back.
- Profiles, layers, profile switching, multiple players and seats stay entirely in Nokcandu, exactly as for its own
  Streams. The connector receives finished states.
- Repository: **Nokcandu-Tsuki-Plugin**, separate. It builds against Tsuki's SDK headers, installs into Tsuki's
  folder and follows Tsuki's ABI revisions. It copies a pinned `nokcandu_link.h`. Settings › Addons offers to install
  it into a Tsuki installation it finds.

The first checks, done December 31, 2026 ([investigation](investigations/tsuki-connector-2026-12-31.md)):

- **Verified:** a macOS build of Tsuki (built from source; Tsuki publishes Windows builds only) loads the connector
  from `core-plugins/`: `tsuki plugins check-media` loads the library and accepts both tables.
- **Verified:** with the hardened runtime, macOS refuses a library signed by another team ("different Team IDs"),
  even when both are signed by the same identity without a team. A notarized macOS Tsuki would need
  `com.apple.security.cs.disable-library-validation`. Today's locally built Tsuki has no hardened runtime and loads
  it whatever signs it.
- `desktop_provider.h` read: a mapper that claims nothing still gets focused polls and Tsuki forwards their
  reports, so the connector injects Nokcandu's keys without taking the user's own keyboard.
- Built: the connector serves both contracts from one library; players two and up are routed with `attached`;
  feedback reaches Nokcandu for player one (Tsuki addresses feedback, motion and touch details to the primary
  controller only).

### Game hosts such as Sunshine (input)

Sunshine on Windows and Linux creates virtual controllers for remote players with system drivers. A game host on a
Mac has no equivalent driver. With the link protocol, such a host would send each remote player's controller to
Nokcandu as an input; Nokcandu applies that player's profile and presents a virtual controller (and keys/mouse) to
the game. This needs support in the host (a change offered to that project, or a small patch), and Apple's virtual
controller entitlement in Nokcandu's release build (section 8). It is a later step, after Tsuki.

### Other inputs worth the same protocol

A phone as a controller or motion source (today head motion arrives over the network separately). None is planned
yet. (The launcher's `pad-feed` is an output: Nokcandu sends a profile's controller to the game through it.)

## 8. Limits that depend on others

| Wanted | Status | What would unblock it |
| --- | --- | --- |
| Draw the 3D overlay into Tsuki's frames (no extra compositing) | Not possible today: `video-draw/1` requires DXGI, SDL OpenGL or Vulkan; the SDK lists SDL and OpenGL drawing for macOS; Metal isn't mentioned (verified in the docs) | A macOS draw hook in Tsuki, requested in [Nonary/Tsuki#2](https://github.com/Nonary/Tsuki/issues/2). Until then, Nokcandu's overlay window above Tsuki's window |
| Warn when the overlay is on and Metal is off | Not meaningful yet: Tsuki on macOS has no Metal renderer to detect, so the warning would always show | The same draw hook; the warning is defined once Tsuki's macOS renderers are known |
| Virtual controllers in release builds | Code exists; macOS allows it only for apps Apple grants `com.apple.developer.hid.virtual.device` (verified in `MacVirtualController.swift` and `build-app.sh`) | Apple's approval of the entitlement request |
| More virtual controller types (DualSense, Switch 2 and others) | Report formats exist for Xbox, DualShock 4 and Switch Pro (`virtualpad.c`) | Work in `virtualpad.c`; no dependency |
| Lightbar and adaptive-trigger effects from a Tsuki stream | Not named in Tsuki's feedback kinds; may arrive as device reports (**hypothesis**). The connector forwards device reports; Nokcandu doesn't apply them yet | Check against a real stream, then request it from Tsuki's developer |
| Rumble, motion and touch for Tsuki players two and up | `StreamingPadSourceV2` addresses feedback and details to the primary controller only (verified in the header and loader) | Indexed callbacks in Tsuki's SDK ([Nonary/Tsuki#2](https://github.com/Nonary/Tsuki/issues/2)) |
| A notarized macOS Tsuki loading the connector | Hardened runtime library validation refuses other teams' libraries (verified) | `disable-library-validation` in Tsuki's macOS entitlements ([Nonary/Tsuki#2](https://github.com/Nonary/Tsuki/issues/2)) |

## 9. App Store

Reported here because it constrains the shape, not decided.

- **Licences.** Streams contains Moonlight's core (GPL-3.0) and chiaki-ng (AGPL-3.0), which can't be distributed
  through the App Store, so Streams is never part of an App Store build. The remapper is mostly the project's own
  code under GPL-3.0 (with data such as SDL's controller database under zlib), so its copyright holder could publish
  it under other terms. One exception to check: `NokcanduPadEngine/virtualpad.c` (virtual controller reports) is
  marked LGPL-2.1-or-later because it is also built into the Wine controller driver; whether any of it came from
  Wine decides whether it can be relicensed or must stay out of an App Store build. Have this checked once by a
  lawyer before relying on it.
- **Sandbox (partly tested, [sandbox probe](investigations/app-store-sandbox-probe-2026-12-30.md)).** App Store
  apps must be sandboxed. Verified: with the USB and Bluetooth device entitlements a sandboxed app opens HID devices
  (without them every open is refused); the `/tmp/nokcandu-<uid>/` sockets can't be reached, not even with a file
  exception; XPC to a connector's Mach service needs a temporary exception. What does work: the sandboxed app
  listens on a unix socket inside its own container and unsandboxed connectors connect to it, with no prompt and
  with the uid and pid checks; the peer's code signature can be read only when its app is somewhere the sandbox can
  read, such as `/Applications`. A sandboxed Nokcandu's link protocol would therefore serve from its container
  rather than `/tmp`. Still open: posting keyboard and mouse events through `CGEventPost` under the post-event
  permission (`CGRequestPostEventAccess`; needs a person to allow it), input from a real controller, app-group
  containers (needs a team-signed build) and whether App Review accepts it. The launcher connection, installing a
  connector into another app's folder, and the virtual controller (unless Apple grants that entitlement) would be
  lost in a sandbox.
- **Addons.** App Review does not allow downloading code that adds features. An App Store edition could only offer
  what's in its bundle, so it would be remapper-only; Streams and the launcher stay on the direct download.
- **Recommendation.** The sandboxed test app exists (`Tools/sandbox-probe`). Opening HID devices and the connector
  transport passed; input from a real controller and posting keys, held keys and relative mouse movement are the
  remaining checks. If it works, an App
  Store remapper (controllers to keys, mouse and the overlay; no Streams, launcher or connectors from `/tmp`) is
  worth considering; if not, it isn't. The architecture above doesn't stand in the way: after the split the core
  links no GPL code from other projects, and the downloadable addons are simply absent from such an edition.

## 10. Repository layout

| Repository | Holds | Decision |
| --- | --- | --- |
| Nokcandu | Remapper, Streams addon (separate product), link protocol header and client, Settings › Addons | Keep Streams here. It changes with the remapper (takeover, overlay, notes, triggers, seats), and the addon is version-locked to the app, so two repositories would need paired commits for most changes and could drift |
| Nokcandu-Tsuki-Plugin | The Tsuki connector library and its binding JSON | Use it: separate build against Tsuki's SDK, installed into Tsuki, on Tsuki's ABI schedule |
| Nokcandu-Stream | Nothing yet | **Not recommended** for now, for the reason in the first row. Reconsider only if Streams later becomes a separate app |
| Nokcandu-Launcher (to become Nokcandu-Launcher) | The launcher companion app | Unchanged; the rename and its links are planned with the Streams work |

## 11. Phases

| Phase | Content | Status |
| --- | --- | --- |
| 1a | Fresh installations start with the remapper only; Settings › Addons (Streams switch, Nokcandu-Launcher, Tsuki listed as in development); one-time notice for existing streamers; nothing removed automatically | Done in 0.17.3 |
| 1b | Streams as a bundle in `Contents/PlugIns`, loaded only when turned on: `NokcanduCore`/`NokcanduPadEngine` as shared dynamic libraries, the `NokcanduAddon` protocol replacing the direct calls listed in section 6, the adaptive-trigger type staying in the core | Done (after 0.17.2; section 6, "Phase 1b, as built") |
| 1c | Streams downloaded on turning it on: release asset, signer pinning and SHA-256 check, matching version on app updates, migration that installs it for anyone with Streams on before the first launch | Done (section 6, "Phase 1c, as built"; the migration runs at the first launch when the previous version's updater couldn't) |
| 2 | Link protocol (`nokcandu_link.h`), then the Tsuki connector in Nokcandu-Tsuki-Plugin; first verify that a macOS Tsuki build loads native plugins | Preview built December 31, 2026: loading verified on a macOS Tsuki build, protocol and connector tested; a real stream is untested ([Link protocol](link-protocol.md)) |

## 12. Is it worth doing?

Yes, in this order, because each step is useful on its own:

1. **Streams as an addon** (bundled first if needed, downloadable next): a lighter remapper for most users, no
   network code for people who don't stream, and the boundary every later step needs.
2. **Link protocol, then the Tsuki connector**: Tsuki needs it anyway, and the same code serves the launcher and any
   game host later.
3. **Virtual controllers in release builds**: apply for Apple's entitlement now, since it takes time.
4. **Game-host input connector**: after 2 and 3.

Not worth doing: a third-party plugin SDK loaded into Nokcandu, or a plugin marketplace. The cost (security review,
ABI support, crash reports from other people's code) is high, and the connector protocol covers the integrations
asked for so far.
