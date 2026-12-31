# Optional features and update notifications

November 18, 2026; updated December 23, 2026 for 0.17 and December 30, 2026 for 0.17.3. Remapping is the core of
Nokcandu and is always on: since 0.17.3 there is no switch to hide it. Streams is an optional addon, turned on or off in
Settings › Addons (new in 0.17.3) or on the welcome screen. Streams' code ships inside the app as the bundle
`Contents/PlugIns/Streams.nokaddon`, loaded only while Streams is on (phase 1b of
[Addons, connectors and plugins](plugin-architecture.md#phase-1b-as-built); turning it off stops it, and its code
stays loaded until the app quits). Downloading it separately is the next phase; the statement in earlier revisions that features are
"not downloadable plugins" describes 0.17.0–0.17.2 and is superseded by that plan.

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

- **Settings › Addons** lists Streams (an on/off switch with what turning it off does and keeps), the companion app
  Nokcandu-Launcher (Open when installed, found by its bundle identifier; otherwise a link to its page) and the Tsuki
  connector (in development, no action yet). General › Features now shows only Remapping, with a button to Addons.
- **Notice for existing users.** Once, an installation that completed the welcome and shows Streams sees "Streams is
  now optional": nothing changed for them, they may turn Streams off in Settings › Addons with their data kept, and
  a coming version installs Streams separately (installing it for them if it's on). It offers Open Addons and Keep
  Streams; neither changes the choice. The launch sheets are chained so only one shows at a time: What's New, then
  the Games notice, then this one, each after the previous closes. Key: `streamsOptionalNoticeShown.v1`. Completing the welcome marks it shown,
  since the welcome already presents Streams as optional.
- **Never automatic.** Streams is not turned off or removed for anyone who had it. Paired PCs, PlayStation
  registrations and stream profiles are never touched by the switch.
- Evidence: `AppFeaturesTests` (fresh default, explicit choices in both directions, the notice's conditions, the
  0.16 `games` value with and without a completed welcome, saved hosts without a welcome), the full suite (866
  tests, 1 skipped) and the UI check
  (Settings › Addons and the notice at 600 and 1100 points wide). Not yet tried in the installed app.
- Undo: turn Streams on in Settings › Addons. Installing 0.17.2 again shows every feature for an installation that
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
