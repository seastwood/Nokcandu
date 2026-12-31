# Optional features and update notifications

November 18, 2026; updated December 23, 2026 for 0.17 and December 30, 2026 for 0.17.3. Remapping is the core of
Nokcandu and is always on: since 0.17.3 there is no switch to hide it. Streams is an optional addon, turned on or off in
Settings › Addons (new in 0.17.3) or on the welcome screen. Streams' code is a separate download since 0.17.3: the
release's `Nokcandu-Streams-<version>.zip`, installed into Application Support when Streams is installed and
loaded only while it's on (phases 1b and 1c of
[Addons, connectors and plugins](plugin-architecture.md#phase-1c-as-built); removing it deletes its code, which
stays loaded until the app quits). The statement in earlier revisions that features are "not downloadable plugins"
describes 0.17.0–0.17.2 and is superseded.

Until 0.16 there was a third feature, Games (Windows games through Wine). It moved to Nokcandu-Launcher in 0.17; see
[Windows games moved to Nokcandu-Launcher](windows-games-moved.md). The Games-related statements in earlier
revisions of this document are superseded.

## Behavior and preservation

- Since 0.17.3 a fresh installation (welcome not completed) starts with Remapping only; the welcome offers Streams
  as optional. An existing installation keeps exactly what it showed: an explicitly saved choice is read as before,
  and an installation that completed the welcome or has saved streaming hosts (`streams.json`; versions before
  0.14.5 showed the welcome only to an empty library) but never saved a choice still shows every feature. Nothing is
  written to the preference by reading it. Saved tab selection is retained when
  visible; hiding the selected tab moves to the first remaining feature. A single feature has no segmented tab
  picker. With Streams hidden, Remapping remains.
- Hiding Streaming removes its navigation and stops host watching/discovery. It neither unpairs hosts
  nor ends an ongoing stream. Active stream controls remain available until it ends.
- Remapping can't be turned off (0.17.3). `AppFeatures` always includes it: a saved choice from an earlier version
  that left it out (including an empty list) is read as Remapping plus whatever else was saved, and nothing is
  rewritten by reading it. Settings › General › Features shows it as always on, and the welcome offers only Streams.
  Profiles, the Controls tab, background controller ownership and the menu entries therefore never depend on a
  switch. This supersedes the earlier "Hiding Remapping" behaviour. Undo: none needed; installing 0.17.2 again
  restores the old switch, and data was never touched.
- Paired PCs, stream profiles, controller profiles, keyboard layouts and routines are not removed or rewritten
  by a feature switch. Turning a feature on restores its saved content. Existing auxiliary windows aren't
  forcibly closed.

Preferences use `enabledFeatures.v1` in app defaults. The legacy `sidebarTab` values are unchanged
(`profiles` still names Controls). Unknown feature IDs, including `games` saved by 0.16 and earlier, are skipped
and don't produce invalid navigation. A saved list containing only unknown IDs (someone who showed only Games)
shows every feature rather than an empty window. An explicitly empty list means Streams hidden; Remapping always stays.

## Streams became optional (0.17.3)

- **Settings › Addons** lists Streams (Install or Remove… with its size since phase 1c; earlier an on/off switch), the companion app
  Nokcandu-Launcher (Open when installed, found by its bundle identifier; otherwise a link to its page) and the Tsuki
  connector (in development, no action yet; since phase 2 a preview with a link to the connector and the connectors
  currently connected, see [Link protocol](link-protocol.md)). General › Features now shows only Remapping, with a button to Addons.
- **Notice for existing users.** Once, an installation that completed the welcome and shows Streams sees "Streams is
  now optional": nothing changed for them, they may remove Streams in Settings › Addons with their data kept, and
  Streams, now a separate download, is installed for them automatically. It offers Open Addons and Keep
  Streams; neither changes the choice. The launch sheets are chained so only one shows at a time: What's New, then
  the Games notice, then this one, each after the previous closes. Key: `streamsOptionalNoticeShown.v1`. Completing the welcome marks it shown,
  since the welcome already presents Streams as optional.
- **Never automatic.** Streams is not turned off or removed for anyone who had it; with Streams on, the first launch
  of 0.17.3 downloads it (phase 1c). Paired PCs, PlayStation registrations and stream profiles are only removed
  when someone chooses Remove… with "Also remove its data" (off by default; the files go to the Trash).
- Evidence: `AppFeaturesTests` (fresh default, explicit choices in both directions, the notice's conditions, the
  0.16 `games` value with and without a completed welcome, saved hosts without a welcome), the full suite (866
  tests, 1 skipped) and the UI check
  (Settings › Addons and the notice at 600 and 1100 points wide). Not yet tried in the installed app.
- Undo: Install Streams in Settings › Addons. Installing 0.17.2 again shows every feature for an installation that
  never saved a choice, and reads an explicitly saved choice unchanged.

## Update notifications

The settings gear shows red for an available, unignored Nokcandu version. Engine, fix and store-game notices
(orange in 0.16) no longer exist.

Updates offers **Ignore This Version**, **Notify Again** and **Restore Ignored Notifications**. App update
ignores apply only to that Nokcandu version; a newer version can notify again.

Ignored notices use `ignoredUpdateNotices.v1`. Entries of kinds 0.17 doesn't have (engine, cinematic, store)
are skipped one by one when read, so the ignored app versions among them are kept. The successful app check's
available release and check date are cached separately (`availableAppUpdate.v1`, `lastAppUpdateCheck`), so the
app badge survives restarts. Installed/newer app versions discard obsolete cached releases. A failed network
check preserves the last successful result.

## Validation

November 18 release acceptance: the tester tested hiding features and confirmed that it works.

Automated checks (`AppFeaturesTests`, `UpdateNoticesTests`) cover every feature combination, preference round
trips and existing-user defaults, hidden-tab fallback, preserved unrelated settings, background ownership, the
saved `games` value from 0.16, per-version ignores, restore, lenient decoding of 0.16 ignore lists, and app-check
persistence.

## Undo

Turn the features back on under General settings and restore ignored notifications under Updates. An older
build reading these keys shows its original features again. 0.17 leaves the saved `games` value in place until the
feature choice is changed; after that, going back to 0.16 needs Games turned on again in its Settings → General.
