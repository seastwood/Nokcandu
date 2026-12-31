# Optional features and update notifications

November 18, 2026; updated December 23, 2026 for 0.17. Remapping and Streaming are built-in features selected
on the welcome screen or in Settings → General → Features. These are visibility and service policies, not
downloadable plugins. The app and shared input infrastructure still ship together. The planned change to installable addons is described in
[Addons, connectors and plugins](plugin-architecture.md).

Until 0.16 there was a third feature, Games (Windows games through Wine). It moved to Nokcanlaunch in 0.17; see
[Windows games moved to Nokcanlaunch](windows-games-moved.md). The Games-related statements in earlier
revisions of this document are superseded.

## Behavior and preservation

- Fresh and existing installations default to all features visible. Saved tab selection is retained when
  visible; hiding the selected tab moves to the first remaining feature. A single feature has no segmented tab
  picker. All hidden is supported, with a permanent route back to General settings.
- Hiding Streaming removes its navigation and stops host watching/discovery. It neither unpairs hosts
  nor ends an ongoing stream. Active stream controls remain available until it ends.
- Hiding Remapping hides the Controls workspace and menu entries and pauses desktop/app profiles. It
  removes the Steam direct reader's background lifetime listener without changing the user's exclusive
  access preference or resetting capture held by a stream reader. Profiles of ongoing streams continue
  working. This is intentionally different from turning all profiles off.
- Paired PCs, stream profiles, controller profiles, keyboard layouts and routines are not removed or rewritten
  by a feature switch. Turning a feature on restores its saved content. Existing auxiliary windows aren't
  forcibly closed.

Preferences use `enabledFeatures.v1` in app defaults. The legacy `sidebarTab` values are unchanged
(`profiles` still names Controls). Unknown feature IDs, including `games` saved by 0.16 and earlier, are skipped
and don't produce invalid navigation. A saved list containing only unknown IDs (someone who showed only Games)
shows every feature rather than an empty window. An explicitly empty list still means all hidden.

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
