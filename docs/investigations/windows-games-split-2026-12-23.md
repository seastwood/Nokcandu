# Windows games split into Nokcanlaunch (2026-12-23)

## Scope

Nokcandu 0.17 is a controller remapper and streaming client. Everything that installed, ran, fixed, updated or
moved Windows games left the app and continues as a separate project, Nokcanlaunch. User-facing behaviour and the
migration are described in [Windows games moved to Nokcanlaunch](../windows-games-moved.md); the remaining
integration point is the [launcher connection](../launcher-connection.md).

## What was removed

- **App and core sources:** the Games tab, installer, game detail and settings pages, store integrations (Steam,
  GOG, Epic, Amazon, EA, Ubisoft, Battle.net), Wine engine downloads and external engines, compatibility and
  program fixes, restore points and the change history, storage and moving, game crash reports, Discord presence,
  cloud saves, IPX networking and the game microphone (about 63 app files and 125 core files changed or removed).
- **Engine and helpers:** `Engine/winemac`, `Engine/controller-hid`, `Engine/wpcap`, `Resources/rawmouse`,
  `Resources/borderless`, `Resources/native-ipx`, and the game-only tools under `Tools/` (IPX, audio guard,
  socket events, presentation, profile and program-fix probes).
- **CI:** the `winemac` and `engine-watch` workflows; `ci.yml`, `release.yml`, `build-app.sh`, `make-dmg.sh` and
  the Homebrew formula no longer build or ship engine artefacts.
- **Tests:** game, store, engine and build-script tests went with their code.
- **Docs:** game, Wine, store and storage investigations and `compatibility-fixes.md` are referenced in the
  Nokcanlaunch repository; `engineering-learnings.md` keeps the summaries with links there.

## What stays

- Controller profiles, keyboard layouts (for streams), routines, streaming, updates and rollback.
- The reading side of the launcher connection (`LauncherConnection.swift`): game apps made by Nokcandu 0.16 and
  earlier carry their own helper, keep running as Mac apps, and still receive profiles. The protocol is unchanged.

## Migration

- Nothing on disk is deleted, moved or rewritten: game apps, saves, `~/Library/Application Support/Nokcandu` game
  records and runtimes stay where they are.
- A saved feature list containing `games` drops that value; a list that held only `games` shows every remaining
  feature (`AppFeatures.init(defaults:)`, tested in `AppFeaturesTests`).
- Ignored update notices for engines, fixes and store games are skipped; ignored app versions are kept.
- `GamesMovedNotice` shows one notice to installations that had Games turned on or have game apps or game records.

## Verification

- `swift build` and `swift test`: 835 tests, 1 skipped, 0 failures (down from 1242 before the split; the difference
  is the removed game tests).
- `./build-app.sh --test`: UI check passed (13 layouts), mapping check passed, signed app built (36 MB).
- No Wine, store or recipe references remain in `Sources`, `Package.swift`, `build-app.sh` or the workflows.

## Unresolved

- Not yet verified by hand in the running app on a Mac with existing game apps (notice, menu bar, profiles reaching
  a 0.16 game app).
- Nokcanlaunch has no release yet. Its repository is published (see "Follow-up: Nokcanlaunch published" below),
  but no signed Nokcanlaunch build has been produced by its release workflow or tried next to Nokcandu 0.17.

## Undo

Install Nokcandu 0.16.x from the releases page or use Settings › Updates › Restore Previous Version. No game data
needs restoring.

## Follow-up: incomplete first commit

The first commit of this change (c45fbed) contained 33 files: version, release notes, docs and a few edits. The
source removals, the new `ControllerProfileWindow.swift`, `StreamKeyLayout.swift` and `AppUpdateTests.swift`, and the
workflow edits were not in it. CI run 51276933164 failed at the Test step as a result. The rest of the change is in
the follow-up commit, which was verified from an export of the index: `swift build`, 835 tests, the build-script tests,
`build-app.sh` and the UI check all passed. The release gate now refuses untracked source files (see
engineering-learnings.md).

## Follow-up: Nokcanlaunch published

- The launcher repository (github.com/seastwood/Nokcanlaunch) now holds the Nokcandu history up to 0.16.12-beta.1
  plus one commit that reduces it to the launcher: app name Nokcanlaunch, bundle identifier
  `io.github.seastwood.nokcanlaunch` (installs next to Nokcandu), remapping and streaming removed, the helper side of
  [launcher-connection.md](../launcher-connection.md) unchanged.
- Verified before publishing: `swift build` succeeds and 574 tests pass (22 skipped) in the launcher repository.
  Every `github.com/seastwood/Nokcanlaunch/blob/main/…` link in Nokcandu's docs points at a file that exists there.
- The first push was rejected by GitHub's email-privacy protection because the new commit carried a private author
  address. Commits must use the account's `users.noreply.github.com` address; the launcher repository's local git
  configuration now sets it, as Nokcandu's does.
- The hourly "Profiles mirror" workflow was removed from the launcher repository. It serves the catalog for old
  Nokcandu releases from Nokcandu's own Pages site and stays in Nokcandu only.
