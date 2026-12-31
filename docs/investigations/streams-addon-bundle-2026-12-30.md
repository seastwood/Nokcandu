# Streams as an addon bundle (December 30, 2026)

Phase 1b of [Addons, connectors and plugins](../plugin-architecture.md#6-addons-streams): Streams built as
`Contents/PlugIns/Streams.nokaddon` and loaded only when turned on. This records the order of the work, what was
tried and what was measured. The current design is in that document; where they differ, it wins.

## Linking: what was tried

1. **Dynamic products in the root package** (test package with `Core`, `Addon`, `App`; Swift 6.4). `Core` declared
   `.library(type: .dynamic)`. Result: `libCore.dylib` was built, but `App` and `libAddon.dylib` each contained
   `Core`'s symbols and neither linked `libCore.dylib`. Each would have had its own singletons. Rejected.
2. **`Core` in a local package** (`.package(path:)`, product `.dynamic`). Result: both link `@rpath/libCore.dylib`;
   a bundle wrapping `libAddon.dylib` loaded with `Bundle.load()` saw the same singleton (`ObjectIdentifier`
   identical, a counter set by the app and incremented by the addon read back as expected). Kept.
3. **Sources through symbolic links** in that local package (`Packages/NokcanduShared/Sources/X -> ../../../Sources/X`).
   Result: builds the same, and keeps every source path, the docs and history unchanged. Kept.
4. **Several targets in one dynamic product** (`NokcanduPadEngine`, `NokcanduCore`, `NokcanduAddonKit`): each is
   importable by the app and the addon, one dylib. Two separate dynamic products in the same shared package would
   repeat problem 1 between them (`NokcanduCore` would carry `NokcanduPadEngine`'s C globals a second time).

## Found during the work

- `nokcandu-settings` linked dynamically would break updates and recovery: `AppRollback.launch` copies it to
  `Application Support/Nokcandu/Work/app-replacement-*/replace-helper` and `archive` copies it as `restore-helper`,
  where `@executable_path/../Frameworks` doesn't exist. It now links a static product of the same package; checked by
  running a copy from a temporary folder (it starts and prints its usage, exit 64).
- SwiftPM adds the build folder's absolute path to each binary's search paths (`LC_RPATH`), which put the build
  machine's home folder into the release; `build-app.sh` deletes rpaths under the repository folder.
- `StreamsModel`'s start-up clean-up (PlayStations kept at home, the old PSN sign-in forgotten) used to run at every
  launch because the app observed `StreamsModel.shared` from its top-level view; it now runs when Streams is first
  loaded.
- First version missed loading at launch: the loader was only called from `AppModel.setFeatures`, which runs from
  the welcome and the Streams switch, not on a normal launch, so after a restart the Streams page would have stayed
  "not available". Found in review before release; `AppModel.init` now loads Streams when it's on. The UI check did not
  catch it, because it loads the addon itself.
- The development fallback (a loose `libNokcanduStreams.dylib`) is now used only by the bare executable, never by an
  app bundle, and is refused when it is older than `libNokcanduCore.dylib` (a stale library built against another
  core would crash rather than fail cleanly).
- `nokcandu-settings` and the app share no singletons at runtime (separate processes), so its static copy is safe.

## Moved across the boundary

- Into `NokcanduAddonKit` (both sides use them): the settings layout views (`SettingsUI.swift`), `SettledSlider`,
  `AlignedIconLabelStyle`, `FocusWhilePlaying`, the overlay shader (`OverlayShader`), the `padProfilesChanged`
  notification name, `StreamPadRoute`.
- Into the addon: `StreamQuietNotice`, `StreamWiFiNotice` and `WiFiPath` (only Streams shows them).
- Into the app: player one's controller (`AppRemapperServices.playerOne`, formerly `StreamGamepads.profileController`)
  and the list of what the remapper draws over a stream (`pictureExtras`).
- Into the core: `AdaptiveTriggerEffect` (formerly `StreamAdaptiveTrigger`).

## Measured

Release build: app 36 MB, executable 17 MB (30 MB before), `libNokcanduCore.dylib` 5.5 MB, `Streams.nokaddon`
7.6 MB, `nokcandu-settings` 5.2 MB. No Moonlight, chiaki-ng or Mbed TLS symbols in the executable.

## Verified, and not yet

- Verified: unit suite (872, 1 skipped); UI check (loads the addon, 17 layouts) and mapping check;
  `codesign --verify --deep --strict` on the built app; on a copy with its own bundle ID, loading from
  `Contents/PlugIns`, refusal with a changed `NokcanduAppBuild`, refusal with an Info.plist altered after signing.
- Not yet: a stream from the installed app; turning Streams off and on in the running app; a Developer ID build
  (the team requirement path of `AppSigner.checkAddon`); an update from 0.17.2 to this build through the updater.
