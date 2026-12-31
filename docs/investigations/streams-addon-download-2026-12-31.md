# Streams as a download (phase 1c)

December 31, 2026. Follows [Streams as an addon bundle](streams-addon-bundle-2026-12-30.md). Design and the
behaviour as built: [Addons, connectors and plugins](../plugin-architecture.md#phase-1c-as-built).

## What changed

- `build-app.sh` no longer puts `Streams.nokaddon` in `Contents/PlugIns`. It signs the bundle in `build/addon-stage`,
  zips it as `build/Nokcandu-Streams-<version>.zip` (+ `.sha256`) and records the zip's SHA-256 and size in the
  app's Info.plist (`NokcanduStreamsSHA256`, `NokcanduStreamsSize`).
- `release.yml` publishes the zip with the DMG; `make-dmg.sh` notarizes it when Apple credentials exist.
- `AddonStore` (NokcanduCore) downloads, verifies (pinned SHA-256, manifest, signer), installs, prunes and removes.
- `AddonLoader` installs before loading when the addon for this version and build is missing, and repairs a damaged
  install once. `AppUpdate.install` installs the next version's addon before replacing the app.
- Settings › Addons: Install / Remove… with sizes; the removal sheet's "Also remove its data" is off by default.

## Options considered

| Option | Outcome |
| --- | --- |
| Check GitHub's asset digest (as the DMG download does) | Not needed once the checksum is pinned in the signed app; it would also need an API call per install and fail for a development folder. |
| Install the addon from the replacement helper during an update from 0.17.2 | Impossible: the helper is the old app's `nokcandu-settings`, which has no addon code. The first launch installs it instead. |
| Keep the addon inside the app for one more release | Rejected: it defeats the size and attack-surface goal, and the first-launch install covers the transition. |
| One `Addons/Streams/Streams.nokaddon` folder | Rejected: the updater must install the next version while the current one is loaded, and going back a version would lose its addon. |

## Evidence

- Local build (build 519): app without `Contents/PlugIns`; zip 2,401,238 bytes; Info.plist carries the pin.
- Unit suite: 881 tests, 1 skipped, 0 failures (`AddonStoreTests`: 8 tests).
- UI check (bare executable, development library) and mapping check pass.
- `build/Nokcandu.app/Contents/MacOS/Nokcandu --ui-check` with the zip unpacked into
  `~/Library/Application Support/Nokcandu/Addons/Streams/0.17.2-519/`: passes (the addon loads with the manifest and
  signer checks). Without it: `FAIL Streams addon: Streams isn't installed. Install it in Settings › Addons.`

## Unresolved

- A download from a published GitHub release, an update from 1c to a later 1c version, Developer ID with the
  hardened runtime, and the first-launch migration on a second Mac are untested.
- Offline at the first launch after updating, a streamer has no Streams until the download succeeds.
