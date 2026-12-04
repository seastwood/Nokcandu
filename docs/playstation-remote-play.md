# PlayStation Remote Play in Streams (PS5 and PS4) — plan

Started December 4, 2026, for after 0.15.10 (first pre-release: 0.16.0-beta.1). Status: **stages 1–4 built; not yet verified with a console** (see Verification).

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
| Internet | Through PSN (hole punching, no port forwarding) | Stage 5 |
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
- **Not verified yet (needs a PS5/PS4)**: registration, waking, the stream itself (picture, sound, HDR), controller input (buttons, sticks, touchpad, motion), rumble, adaptive triggers, USB DualSense haptics, microphone, the on-screen keyboard, the login passcode prompt, latency. These are the pre-release's checklist.

## Not built yet

- Internet sessions through PSN (needs libcurl with WebSockets, json-c, miniupnpc and libevent built in, and PSN token refresh).
- DualSense haptics over Bluetooth (played as rumble for now).
- Adaptive-trigger effects on a DualSense that Nokcandu reads itself (Controller takeover): they go through Apple's GameController framework, as for Sunshine streams.
- Sound and Controller sections still show a few Sunshine-only choices (surround, play on host, send as) that a console ignores.

## Next: Remote Play over the internet (findings, December 4)

- **curl**: chiaki-ng's PSN code (`src/remote/holepunch.c`) talks to PSN over WebSockets with libcurl (`curl_ws_send`/`curl_ws_recv`; its CMake requires the WS and WSS protocols). macOS's own libcurl is 8.7.1 (SecureTransport) on this Mac: it exports the WebSocket functions, but in 8.7.1 WebSockets were still experimental and a build without them keeps the functions as stubs that only report "not built in", so it can't be relied on. Plan: vendor curl (chiaki-ng pins `75a2079`, 8.11.1-DEV) as a C target, HTTP only, WebSockets on, TLS through Nokcandu's Mbed TLS (curl supports Mbed TLS 3.x; checked: chiaki-ng's tree configures with `CURL_USE_MBEDTLS=ON` and reports `ws wss` and `Enabled SSL backends: mbedTLS`). Trust: Mbed TLS has no system roots, so give curl the Mac's roots (`SecTrustCopyAnchorCertificates` → PEM → `CURLOPT_CAINFO_BLOB`). chiaki-ng's certificate-chain repair (`aia.c`) is OpenSSL-only and off with Mbed TLS.
- **json-c, miniupnpc**: vendor (MIT, BSD-3) with hand-written macOS config headers. **libevent**: `holepunch.c` uses only `event_base_new/free`, `event_new/free`, `event_add`, `event_base_dispatch`, `event_base_loopexit` and `evutil_socket_t`; a small poll-based shim with those calls is enough.
- **PSN tokens**: the sign-in already gets an access and a refresh token (only the account ID is kept today). Keep both in `playstation.json` (owner-only) and refresh before expiry (`grant_type=refresh_token` to the same token URL).
- **Flow** (from chiaki-ng's `gui/src/streamsession.cpp` and `qmlbackend.cpp`): list the account's consoles (`chiaki_holepunch_list_devices`), `chiaki_holepunch_session_init` with the token, `session_create`, `session_start` with the console's DUID, then hand the session to `ChiakiConnectInfo.holepunch_session` and the session does the hole punching (control, then data). A console registered at home keeps its keys; one never seen locally can register over PSN (`ChiakiRegistInfo.holepunch_info`).
- **UI**: a stream profile's Route "Over the internet" for a console (today only Automatic/This network apply), and the console's DUID from the device list saved with it.
- **Testing without a console**: Linux build of the vendored tree with chiaki-ng's `holepunch-test` program against PSN's device list (needs a PSN account); everything after that needs a console reachable from outside its network.

## DualSense haptics over Bluetooth

Not built, on purpose. Over USB the DualSense is a sound device and haptics are sound (what's built). Over Bluetooth there is no sound device; haptics would have to go inside the controller's Bluetooth output reports in a format Sony doesn't document and chiaki-ng doesn't implement (it plays them as rumble over Bluetooth too, as Nokcandu does). Writing undocumented reports to a controller Nokcandu has taken over, with no way to try it, risks breaking rumble, triggers or lights mid-game. Revisit with a DualSense on Bluetooth to test against.
