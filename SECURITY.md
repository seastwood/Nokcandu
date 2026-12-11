# Security Policy

## Supported versions

Security fixes go into the newest release. Nokcandu updates itself, so please update to the latest version before
reporting, and check whether the problem still happens there.

| Version | Supported |
|---|---|
| Latest release | Yes |
| Pre-releases | Best effort; fixes land in the next release |
| Older releases | No |

## Reporting a vulnerability

Please report security problems privately, not in a public issue, discussion or chat:

1. Open the repository's **Security** tab and choose **Report a vulnerability** (GitHub private vulnerability
   reporting).
2. Describe what is affected, how to reproduce it, the Nokcandu and macOS versions, and the impact you expect.

Please don't include passwords, account tokens, PlayStation or Steam credentials, or unredacted personal data in a
report. Nokcandu's own logs and Diagnostics reports are written to be safe to share; if anything sensitive appears in
one, that is itself worth reporting.

You can expect an acknowledgement within 7 days. Confirmed problems are fixed in a release as soon as practical, and
the advisory is published once a fixed version is available. Reporters are credited in the advisory unless they ask
not to be.

## Scope

In scope:

- The Nokcandu app, its helpers and login items, its self-updater and the release DMG
- How Nokcandu stores and handles credentials and pairing keys (stream hosts, PlayStation Remote Play)
- Controller and keyboard input Nokcandu sends to the Mac (for example, input reaching an app it shouldn't)
- Files Nokcandu generates in Windows environments, launchers and game folders
- Game and controller profiles imported from files, shared text or the profiles repository

Out of scope:

- Bugs in Wine, game engines, games, Steam or other third-party software (report those to their projects), unless
  Nokcandu makes them exploitable
- Problems that need an already compromised Mac or administrator access
- Games' own anti-cheat or terms of service

## Data and privacy

Nokcandu has no telemetry, analytics or accounts of its own, and sends nothing about you or your Mac to its
developers. It contacts other services only for what you use: GitHub for updates, engines and profiles, game stores
and launchers you add, and stream hosts or consoles you pair with. Diagnostics reports stay on your Mac until you
choose to share one.
