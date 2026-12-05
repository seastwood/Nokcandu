# PlayStation Remote Play in Streams (PS5 and PS4) — plan

Started December 4, 2026, for after 0.15.10 (first pre-release: 0.16.0-beta.1). Status: **stages 1–5 built (stage 5, Remote Play over the internet, on December 4); not yet verified with a console** (see Verification).

## Sony's terms and the risk to users (December 5, 2026)

Reviewed after the Xbox work was scrapped over Microsoft's terms (docs/xbox-cloud-gaming.md, section 11). Sony has no public programme for third-party Remote Play clients, and its terms don't mention them. But:

- The PS5 System Software License Agreement forbids using "unauthorized … software with System Software" and tools that get around its authentication, and forbids reverse engineering the system software.
- The PSN Terms of Service (§10.3, §10.6) forbid reverse engineering Content and circumventing encryption or security, and §12.2 lets Sony restrict, suspend or terminate an account *and the console*, with or without notice, on a reasonable belief of a violation.
- PSN sign-in and Remote Play over the internet use Sony's servers with **Sony's own PS Remote Play app client ID and secret** (`PlayStationAccount.clientID`/`clientSecret`), as chiaki-ng does. That identity can't be replaced without Sony's approval; it's the riskiest part.
- Home-network streaming with a typed account ID never contacts Sony's servers. It's still a reimplemented protocol, so it isn't clearly within the licence either, but it's the lowest-risk way to use the feature.

Decision (Seth, December 5): keep PlayStation streams, with clear warnings. Nokcandu shows a one-time notice (`PlayStationRisk`, acknowledged in the `playstationRiskAcknowledged` default) before the first console is added, and on a console's page for anyone who added one before the notice existed. Every place that talks to Sony's servers (sign-in, Add from PlayStation Network, Over the internet) carries a short note. Revisit if Sony publishes terms for third-party clients or starts acting against them.

## Goal

A PS5 (or PS4) as a stream host beside Sunshine hosts, with everything Sony's Remote Play protocol can carry, and Nokcandu's controller profiles working in full. Because Nokcandu sends the controller state over the network itself, profiles, layers, gyro to stick and every controller Nokcandu reads (Steam Controller, Switch Pro, DS4, Xbox…) reach the console as a DualSense. No macOS virtual controller is involved, so Apple's virtual-device entitlement isn't needed.

## Approach

The protocol comes from **chiaki-ng**'s C library (`lib/`), vendored like moonlight-common-c, with mbedTLS (already in Nokcandu) instead of OpenSSL and Nokcandu's own Opus. Pinned at chiaki-ng `43728af` (November 3, 2026, after v1.10.1). Licence: AGPL-3.0-only with an OpenSSL exception (`LicenseRef-AGPL-3.0-only-OpenSSL`); Nokcandu is GPL-3.0, which allows combining with AGPL-3.0 code (GPL-3.0 §13). The About window and README credit the chiaki and chiaki-ng developers; the vendored folder keeps their licence files. Not endorsed by Sony; a console firmware update can break the protocol until chiaki-ng adapts, so updating the vendored copy is part of upkeep.

Only the library is used, not chiaki-ng's app (Qt, SDL, FFmpeg, libplacebo). Video, audio, input, the window and statistics are Nokcandu's existing stream pipeline.

## What the protocol carries, and what Nokcandu does with it

| Area | What Remote Play allows | Nokcandu |
|---|---|---|
| Consoles | PS5 and PS4 | Both (same library) |
| Finding consoles | Discovery on the local network; standby/awake state | Listed in Streams like Sunshine hosts, with state |
| Wake / rest | Wake from rest with the registration key; put the console to rest | Wake on connect; "Put to Rest" action and an optional on-disconnect choice |
| Registration | Once per console: Remote Play PIN from the console + PSN account ID; automatic (no PIN) registration for discovered consoles signed in to PSN | Sign in to PSN once (to get the account ID and, for the internet, tokens) or paste the account ID; PIN entry; automatic registration where it works |
| Login passcode | Console asks for the user's passcode when set | Asked in the stream window when the console requests it, with a retry on a wrong one |
| Picture | 360p, 540p, 720p, 1080p; 30 or 60 fps; bitrate; H.264, HEVC, HEVC HDR (PS5) | All of them, per stream profile; defaults 1080p60 HEVC on a home network; HDR where the Mac's display supports it |
| Picture quality on bad networks | Forward error correction, request a new key frame when it fails, tolerated loss, automatic downgrade | All exposed; FEC failures and loss in the statistics |
| Rendering | — | Existing Metal renderer, V-sync off, newest-frame drawing, VRR, overlay, statistics |
| Sound | Stereo Opus from the console | Existing stream audio, output device and volume |
| Microphone | Mac → console voice (party chat, game chat), mute | The Mac's microphone or a USB DualSense's own microphone; mute from the DualSense's mute button (its light follows), a shortcut or the window; Apple voice processing for echo and noise |
| Controller | One DualSense-shaped controller: 16 buttons incl. PS and touchpad click, analog L2/R2, two sticks, two touchpad touches, gyro, accelerometer, orientation | The controller profile's output: any controller, layers, gyro modes, Steam Controller pads, trackpad-as-touchpad, touch from a DS4/DualSense touchpad, motion with reset when the console asks |
| Rumble | Rumble events (left/right) | To every controller Nokcandu can rumble, including Steam Controller pads, with the profile's game-rumble strength |
| DualSense haptics | Haptic audio stream | DualSense over USB: played on its haptic channels. Other controllers (and DualSense by Bluetooth): turned into rumble. Bluetooth DualSense haptics: research item |
| Adaptive triggers | Raw trigger effects, intensity setting | Written to the DualSense directly (Nokcandu already reads it itself), so every effect the console sends applies, not only those Apple's framework has modes for |
| Lights | Lightbar colour, player number | Lightbar and player LEDs on the DualSense/DS4 |
| On-screen keyboard | Console keyboard open/close, text, accept/reject | Type and paste with the Mac keyboard while it's open |
| Console buttons | PS (home), Create/Share, Options | Mapped like any button; PS also from a shortcut |
| Internet | Through PSN (hole punching, no port forwarding) | Built: a profile's Connection "Over the internet (PSN)", or Automatic when the console isn't on this network; consoles linked from the account's list or added from PSN only |
| Multiplayer | Online play and voice chat work over Remote Play; **one controller per Remote Play session** (the protocol and Sony's own app carry one) | Online and party chat fully; local co-op needs the other players' controllers connected to the console itself. Said in the app, not hidden |

Limits that come from Sony, not Nokcandu: at most 1080p and 60 fps; one controller; Remote Play availability per game is up to the game (a few block it).

## Stages

1. **Library**: vendored `lib/` + nanopb + Jerasure/gf-complete as a SwiftPM C target with mbedTLS and Opus; find which of curl/json-c/miniupnpc/libevent a home-network session needs and keep the internet ones for stage 5; chiaki-ng's own library tests (crypto, registration, Takion, FEC) ported to run in Nokcandu's test suite.
2. **Consoles**: discovery, registration (PIN, PSN account ID, PSN sign-in), wake, rest, login passcode; PlayStation hosts in the Streams list.
3. **Session**: video into the Metal pipeline (H.264/HEVC/HDR), audio, controller profiles to the controller state, rumble, on-screen keyboard, statistics, settings that apply live vs next stream (as for Sunshine streams).
4. **DualSense and voice**: adaptive triggers, USB haptics, haptics as rumble for other controllers, lights, microphone (Mac or DualSense) with mute.
5. **Internet** through PSN.
6. **Research**: DualSense haptics over Bluetooth.

Each stage is tested on the real PS5 with a DualSense, USB and Bluetooth, before the next.

## Open questions

- Which PSN sign-in flow to use for the account ID and tokens (chiaki-ng opens Sony's sign-in page and reads the redirect); a pasted account ID must stay possible.
- Whether the DualSense's USB audio device can be driven while Nokcandu has seized its HID interface (they are separate interfaces; to be confirmed).
- HDR: how the console's HEVC HDR metadata arrives compared with Sunshine's.

## Built (December 4, 2026)

| Part | Where |
|---|---|
| Library | `Sources/NokcanduRemotePlay/` (see its `NOKCANDU-CHANGES.md`): chiaki-ng `lib/` with Mbed TLS 3.6 and Nokcandu's Opus; `nk/nk_ps.c` is the only API Swift sees (`include/NokcanduRemotePlay.h`): discovery, wake, registration, sessions, controller state with orientation, microphone, keyboard, self tests. `nk/nk_ps_offline.c` stands in for internet sessions. |
| Models | `NokcanduCore/Streams/PlayStationStreams.swift`: `PlayStationConsole` on `StreamHost.playstation`; `PlayStationKeys` (registration key, Chiaki's "morning" key, PSN account ID) in `Streams/playstation.json`, mode 600, written owner-only from the start; `PlayStationAccount` (Sony's sign-in, account ID from the user ID, base64 entry); `PlayStationVideo` (Sony's sizes, 30/60 fps, bitrates, codec); a first profile tuned for lowest latency. |
| Finding and registering | `Nokcandu/Streams/PlayStationConsoles.swift`: broadcast discovery plus each saved console's own address, every 0.5 s while Streams is shown and never during a stream; status written where every Streams view reads it (online, resting, the game being played); registration; Wake Up. |
| Session | `Nokcandu/Streams/PlayStationSession.swift`: frames split into parameter sets and picture data pointing into the console's buffer (no copy) and given to the same `StreamVideoDecoder`; Opus to `StreamAudioPlayer`; events to the window's delegate (rumble, lights, adaptive triggers in DualSense's own format, login passcode, on-screen keyboard, blocked content); haptics to a USB DualSense's actuator channels (3 kHz → 48 kHz), or as rumble on anything else; microphone as 10 ms 48 kHz stereo chunks. `StreamConnection` wakes a resting console first and waits until it's awake. |
| Controllers | `StreamGamepads.playstation`: every player's controller (the profile's mapped output, others as themselves) merged into the one DualSense the console accepts; GameStream flags → DualSense buttons; stick y flipped to Sony's; touchpads (DS4/DualSense) → the console's touchpad with DualSense-style touch IDs; motion in SDL's axes (rad/s, g) with the orientation worked out in C (chiaki-ng's tracker). Sent the moment something changes; chiaki-ng's sender wakes on each change (its 8 ms minimum isn't enforced), so nothing is batched. |
| UI | Streams sidebar: **Add PlayStation…** under Connect to Host…, consoles found listed under On This Network ("Set up Remote Play"); the empty page offers both. Add sheet: pick a console (or type its address), sign in with PSN (Sony's page in a web view with no saved data; only the code is read) or paste an account ID, type the 8-digit Link Device PIN (and the console passcode if set), Register; a Home profile is made and selected. Console page: state, Wake Up, Register Again, Remove, the console settings Remote Play needs. Profile editor: Picture (Sony's sizes, 30/60 fps, HEVC/H.264, HDR, bitrate, renderer/V-sync/pacing, Use Lowest Latency), Controller and Sound as for any stream, Microphone. Streams menu: microphone mute, PlayStation Home Screen (⌃⌥⇧H), Put the Console to Rest. |
| Releases | A version with a suffix (0.16.0-beta.1) is published as a GitHub pre-release; the app's updater asks for the latest release, which excludes pre-releases, so it's never offered automatically. |

## Verification

- chiaki-ng's own 106 library tests pass with Nokcandu's Mbed TLS 3.6 changes (Linux, December 4); the rewritten key exchange matches an independent secp256k1 implementation (`RemotePlayLibraryTests`, run on the Mac in every test run).
- Discovery start/stop, a session to an address with no console (fails cleanly, frees everything), and the wrapper's lifecycle ran under AddressSanitizer and UndefinedBehaviorSanitizer with no errors or leaks (Linux).
- `PlayStationStreamsTests`: keys owner-only and round-tripped, account ID conversion, the sign-in redirect, Sony's sizes/rates/bitrates/codecs, adding a console once with a low-latency profile, old streams.json files still reading.
- Internet sessions (December 4): `RemotePlayLibraryTests` on the Mac: curl reports `ws`/`wss` and Mbed TLS, the Mac's roots load, json-c pointers and the poll event loop work (`nk_ps_selftest_psn`); a real HTTPS request to Sony's sign-in server (`auth.api.sonyentertainmentnetwork.com`) is trusted through the Mac's roots and a self-signed server is refused (`nk_ps_selftest_https`); a bad token fails cleanly; a cancelled connection and a session given an unopened connection free everything. On Linux (VM): the whole PSN path built with `-Werror=implicit-function-declaration`, 24 concurrent HTTPS requests through the Mbed TLS curl from 8 threads, and the cancel/refuse paths under AddressSanitizer with no leaks (after fixing upstream's `chiaki_holepunch_session_fini` leak). `PlayStationStreamsTests`: the PSN sign-in kept owner-only with this Mac's device ID (kept across sign-out), token expiry, the sign-in URL's `duid`, linking adds one Away profile, consoles added from PSN only.
- **Not verified yet (needs a PS5/PS4 and a PSN account)**: the PSN sign-in's token working for internet sessions (it now asks with `duid`), the account's console list, hole punching through real routers, the PSN registration each internet session makes, latency over the internet. Also: registration, waking, the stream itself (picture, sound, HDR), controller input (buttons, sticks, touchpad, motion), rumble, adaptive triggers, USB DualSense haptics, microphone, the on-screen keyboard, the login passcode prompt, latency. These are the pre-release's checklist.

## Setup and troubleshooting (0.16.0-beta.3)

- Sign-in: Sony's page in Nokcandu (Safari user agent, `en_US`, Sony's pop-ups shown, its error page noticed) or **Use Your Browser** (paste the redirect address back; Nokcandu continues on paste). Typed account IDs in any common form, with a reason when it isn't one.
- Registration failures say why (the console's reason code). A Local Network warning with a button to the setting when macOS blocks the console search.
- **Copy Log** (Add PlayStation, console page, sign-in errors) and Stream › Copy Stream Log: Streams.log cleaned so it can be posted publicly; see engineering-learnings (December 4, 2026).

## Not built yet

- DualSense haptics over Bluetooth (played as rumble for now).
- Adaptive-trigger effects on a DualSense that Nokcandu reads itself (Controller takeover): they go through Apple's GameController framework, as for Sunshine streams.
- Sound and Controller sections still show a few Sunshine-only choices (surround, play on host, send as) that a console ignores.

## Remote Play over the internet (built December 4)

How it works: PlayStation Network introduces this Mac and the console (its push-notification WebSocket and Remote Play session service), each side gathers its addresses (local, public through STUN, and a UPnP port mapping where the router allows), and both open a UDP path through their routers (hole punching) — first for control, then for the stream. The console registers this Mac through PSN in every internet session, so no home registration or keys are needed; only the PSN sign-in, the account ID and the console's PSN device ID. No port forwarding.

| Part | Where |
|---|---|
| curl | `Sources/NokcanduCurl`: curl `75a2079` (8.11.1-DEV, chiaki-ng's pin), HTTP only with WS/WSS, Mbed TLS (Nokcandu's 3.6), hand-written `curl_config.h`. Every handle chiaki-ng makes gets the Mac's trusted roots (`SecTrustCopyAnchorCertificates` → PEM → `CURLOPT_CAINFO_BLOB`) and TLS 1.2 (`nk/nk_curl.c`, hooked in by `nk_curl_hook.h`). TLS 1.2 because Nokcandu's Mbed TLS is built without `MBEDTLS_THREADING_C` and TLS 1.3 goes through its shared PSA key store; enabling threading would add locks to the Moonlight streams' crypto. macOS's own libcurl (8.7.1, SecureTransport) wasn't used: WebSockets were experimental there and may be stubs. |
| json-c, miniupnpc | `Sources/NokcanduJSONC` (0.17, MIT), `Sources/NokcanduMiniUPnPc` (2.2.8, BSD-3; `-UDEBUG` so SwiftPM's debug builds don't make it print its traffic). |
| libevent | Not vendored: `NokcanduRemotePlay/nk/nk_event.c` provides the seven calls `holepunch.c` uses on `poll(2)`. Difference from libevent: each dispatch's timed exit is used up when it returns (libevent keeps an earlier one pending, which could end the next wait early). |
| Wrapper | `nk/nk_ps_psn.c`: `nk_ps_psn_devices` (the account's PS5s/PS4s), `nk_ps_psn_open` / `_connect` (chiaki-ng's steps: UPnP, create, offer, start, punch the control hole) / `_cancel` / `_free`, `nk_ps_psn_client_duid`, self tests. `nk_ps_connect.psn` hands it to the session, which owns it from then on (also when it fails); an unopened one is refused. `NK_PS_EVENT_HOLEPUNCH` reports the stream's own hole. |
| Sign-in | `PlayStationPSN` (`Streams/psn.json`, owner-only): this Mac's PSN device ID (made once, kept across sign-out), access and refresh tokens, expiry, account ID. Sony's sign-in is now asked with `duid=` (PSN only accepts a token for internet sessions from the device it was made for). `PlayStationAccount.freshAccessToken` renews it a minute before expiry (`grant_type=refresh_token`). |
| Choosing the way | `StreamConnection.startPlayStation`: Over the internet → PSN; Automatic → this network if the console answers at its address, otherwise PSN when linked; This network → as before. Closing the window while PSN connects cancels it. |
| UI | Console page: Over the internet section (signed-in state, Sign Out, Set Up / Link Again / Unlink). PSN console list sheet (PS5s from PSN; a "PS4 on this account" entry since PSN doesn't list PS4s — 32 'A's, as chiaki-ng sends). Add PlayStation: Add from PlayStation Network… (a console known only through PSN, with an Away profile). Profile editor: Connection (Automatic / This network / Over the internet (PSN)). Linking adds an Away profile (Home's picture, route remote) once. |

### Failing safe, and security (December 4, second pass)

- **Routers that change ports**: when PSN and the console answered but no path opened (`nk_ps_psn_connect` returns -2), the stream tries once more with a fresh PSN session and chiaki-ng's port guessing on (`nk_ps_psn_set_port_guessing`; chiaki-ng only offers it as a setting). The stream window says so.
- **Check Connection…** (console page, Over the internet): the sign-in (renewed if needed), a verified TLS connection to Sony, the linked console on the account with Remote Play on, and this Mac's router (`nk_ps_psn_check_network`: a PSN session is made, STUN and UPnP are tried, then everything is undone) — each with a plain-language result, and **Copy Results** for reports (no addresses, IDs or account details). The result also goes to Streams.log.
- **Stopping**: the window closing while a session is being set up can no longer leave a session running (the session is adopted, and checked after starting, under the same lock `stop()` takes).
- **One token renewal at a time** (`PlayStationTokenGate`): Sony may rotate the refresh token, so two renewals at once could leave a used one saved.
- **Logs**: every Remote Play log line goes through `PlayStationLogPrivacy.redact`: public IPv4/IPv6 addresses, PSN's JSON bodies (account and online IDs), device and session IDs are removed; home-network addresses stay. Tokens are never logged by chiaki-ng's code.
- **TLS**: curl handles allow only `https` and `wss` (also for redirects), always verify the certificate and host name against the Mac's trusted roots, and cap answers at 16 MB. Verified on the Mac: Sony's server is trusted, a self-signed one refused.
- **Sign-in page**: the code is taken only from exactly `https://remoteplay.dl.playstation.net/remoteplay/redirect` (scheme, host and path), and the web view refuses unencrypted pages; it keeps no cookies or data.
- **Stored sign-in**: `Streams/psn.json`, owner-only (mode 600, written that way from the start), like the Remote Play keys. Not the Keychain: Nokcandu's builds are ad-hoc signed, so the Keychain would ask again after every update.
- **UPnP**: the router mapping now has a one-day lease (see NOKCANDU-CHANGES.md); it's removed when the stream ends.
- STUN servers: chiaki-ng fetches its list of public STUN servers from the always-online-stun project on GitHub (over HTTPS). A STUN server sees this Mac's public address, as with any such connection.
- Adding a console from PSN that's already in Streams from home links that one instead of adding it twice.
- The sidebar shows "Via PSN" for a linked console that isn't on this network, and its right-click menu registers and wakes a console through Remote Play (it offered Sunshine's pairing and Wake-on-LAN before).

Known limits: networks that don't let UDP through or rewrite ports unpredictably (strict NAT, many mobile hotspots, some workplaces) may fail to punch; chiaki-ng's port-guessing options aren't exposed yet (chiaki-ng offers them as advanced settings). A VPN to home with This network is the fallback. Certificate-chain repair (`aia.c`'s OpenSSL part) isn't available with Mbed TLS; Sony's servers send full chains today.

To test without a console: `RemotePlayLibraryTests` covers the libraries and TLS. With a PSN account and a PS5: sign in from a console's page, check the console list, then stream over a phone hotspot or another network.

## DualSense haptics over Bluetooth

Not built, on purpose. Over USB the DualSense is a sound device and haptics are sound (what's built). Over Bluetooth there is no sound device; haptics would have to go inside the controller's Bluetooth output reports in a format Sony doesn't document and chiaki-ng doesn't implement (it plays them as rumble over Bluetooth too, as Nokcandu does). Writing undocumented reports to a controller Nokcandu has taken over, with no way to try it, risks breaking rumble, triggers or lights mid-game. Revisit with a DualSense on Bluetooth to test against.
