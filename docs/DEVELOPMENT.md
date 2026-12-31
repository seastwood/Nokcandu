# Development

For current troubleshooting conclusions and implementation knowledge, start with the [documentation index](index.md).

Nokcandu is a controller remapper and streaming client for Apple silicon Macs. It began as a Windows game launcher
built on Wine; that part moved to [Nokcandu-Launcher](https://github.com/seastwood/Nokcandu-Launcher) in 0.17, together with
its milestone history (see [Windows games moved to Nokcandu-Launcher](windows-games-moved.md)).

## Build

```
./build-app.sh --test --install     # tests, build, copy to ~/Applications/Nokcandu.app
```

Needs Xcode or the Command Line Tools (Swift 5.9+), macOS 14+.

## Layout

- `Sources/NokcanduPadEngine` — the C mapping engine (`padengine.c`) and the emulated-controller core (`virtualpad.c`)
- `Sources/NokcanduCore` — controller drivers and profiles, keyboard layouts, routines, updates, the launcher connection
- `Sources/NokcanduStreamCore`, `NokcanduRemotePlay`, `NokcanduMbedTLS`, `NokcanduOpus` — the Moonlight and chiaki-ng streaming cores
- `Sources/Nokcandu` — the SwiftUI app
- `Sources/NokcanduSettings` — `nokcandu-settings`, the helper that installs, replaces and restores the app
- `Resources` — app and menu-bar icons
- `Tests/NokcanduCoreTests` — unit tests (`swift test`); `Tests/BuildScripts` — signing and entitlement script tests

`./build-app.sh --test` also runs two screen checks with the bare executable: `Nokcandu --ui-check <log>` (the main
window at its smallest size with worst-case content) and `Nokcandu --mapping-check <folder>` (the profile editor's
pictures for every controller family).

## Releasing

Run `Tools/release/release-check.sh` before tagging. It refuses (exit 1) unless VERSION has release notes, the tree is clean and pushed to origin/main, no other commit holds the tag, and every unit test, the build-script tests, a release build and the screen check (`Nokcandu --ui-check`) pass. On success it prints the `git tag` and `git push` commands; it never tags or pushes itself. The release workflow then builds and publishes from the tag.

## Notarized releases (optional)

Releases are built by GitHub Actions. Without Apple credentials they're signed with the self-made
"Nokcandu Signing" identity (or ad hoc) and macOS asks people to approve the first open. With an Apple
Developer account, add these repository secrets and the release workflow signs with Developer ID,
enables the hardened runtime, notarizes and staples the DMG:

| Secret | What |
| --- | --- |
| `DEVELOPER_ID_P12` | Developer ID Application certificate + key, exported as .p12, base64-encoded |
| `DEVELOPER_ID_PASSWORD` | The .p12's password |
| `NOTARY_APPLE_ID` | Apple ID email of the developer account |
| `NOTARY_TEAM_ID` | 10-character Team ID |
| `NOTARY_PASSWORD` | An app-specific password for that Apple ID |

Switching identities changes the app's signature once, so macOS asks again for permissions such as
Input Monitoring after that update.
