# Streams

November 19: changes from a review of Moonlight PC 6.2.0: upstream loss-recovery fixes in the core, keypad Enter
told apart from Return, HDR metadata on every HDR frame (and 10-bit full range), full-range colour on for new profiles,
DualSense adaptive triggers, the real client ID for Sunshine-family hosts, and ⌃⌥⇧K for the Mac's shortcuts. See
[the review](investigations/moonlight-qt-6.2.0-review-2026-11-19.md); none is verified with a host yet.
Also November 19 (evening): **recommended picture settings** (`StreamProfile.applyRecommendedPicture`): 2560×1600,
60 fps, automatic bitrate (kept for remote profiles), HEVC (Automatic if the host reports no HEVC), no HDR/4:4:4, Metal
with V-sync off, lowest-latency pacing, full range, full screen, statistics and graphs off. New profiles start with them;
a profile that differs shows **Use Recommended Settings** (Display, sound, controllers and the app are untouched).
Resolution → "This Mac's display" now asks for the panel's own pixels (`StreamDisplays.nativePixels`, the native display mode) instead of the scaled backing size, which had asked for 2940×1848 on a 2560×1664 13-inch MacBook Air; below the notch that gives 2560×1608. On a display with a notch the menu also lists the whole panel's sizes (2560×1664, and 1920×1248 beside 1200p) as plain resolutions: full screen with a size of the panel's shape covers the screen beside the camera too (a borderless window, menu bar and Dock hidden; the green button does the same), which measured higher latency than macOS's full screen (~13.7 vs ~5.7 ms). The recommended frame rate follows the display (60 on a 60 Hz panel). The custom size fields apply on Return or leaving the field (limiting each keystroke turned the number into 320 or 200). Statistics gained "FPS and latency" (just `90/7.8`); the former "Frame rate and latency" is now "Standard". Whole-stream figures leave out the first 3 seconds (`StreamTelemetry.settleSeconds`).
Statistics show whole-stream averages and the 99th percentile; this Mac's total is coloured (green < 12 ms, yellow < 20,
orange). Starting a stream that would resume an app started with other start-time settings asks to restart it
(`StreamLaunchMemory`). V-sync on uses a `CAMetalDisplayLink` (frame latency 1, own thread): the tester saw 60 fps and about 40 ms on a 60 Hz panel (was ~70 ms); about one refresh above V-sync off is the floor, so ~20–25 ms is still to be found.

Also November 19: a **Metal renderer** (Video → Renderer, "Metal (CAMetalLayer)") with a **V-sync** switch, falling back
to the display layer by itself, and **decode → screen** latency in the statistics (measured with Metal, estimated with the
display layer). See [Metal renderer and latency](investigations/metal-renderer-2026-11-19.md).

November 18: mapped streams now support the shared trigger/menu additions and direct Steam pad
regions/gestures. Absolute regions address the streamed display using Moonlight absolute coordinates.
See [advanced remapping and pending hardware acceptance](advanced-controller-remapping.md).

## November 17: stalls, session protection and independent graphs

The stream now owns latency-critical activity protection from connection startup through finish/cancel/error,
independent of a controller/profile. Previously only controller mapping provided this protection. This addresses
a confirmed source gap, but the tester installed it and still saw the freezes. Subsequent source/log correlation
found synchronous empty Steam receiver probes blocking the UI thread every two seconds; read-only discovery
now runs on the serial feature worker with stale-result cancellation and unchanged safe-capture checks.
The tester installed the later fix and confirmed the reported streaming freeze is gone. Wired freezes with AWDL off mean AWDL alone does not
explain this report. Buffer=2 was also found
by the user and affects responsiveness; saved buffering/pacing is preserved.

Detailed text now includes payload/peak bitrate, queue occupancy, host/decode extrema, pipeline waits, loss
estimates and frame/display gaps. **Performance graphs** is a separate live toggle, independent of Off/Basic/
Detailed text. The compact translucent panel can show either or both; graphs retain 120 interval samples.
Decoder timing starts at the decode call, fps counts actual layer enqueue, and unknown data stays N/A.
See [comparison, interpretation limits, tests, migration and Undo](investigations/stream-stalls-and-statistics-2026-11-17.md).

Streams plays games running on another computer. It is a GameStream client: the host runs [Sunshine](https://github.com/LizardByte/Sunshine) (or NVIDIA GameStream), and Nokcandu pairs with it, starts an app on it, and shows its video and sound while sending this Mac's keyboard, mouse and controllers back. The streaming side is ported from [VoidLink](https://github.com/The-Fried-Fish/VoidLink-previously-moonlight-zwm) (Integration branch), a Moonlight fork, and its streaming core.

Status as of November 13, 2026: **streams from a Sunshine PC with picture, sound, mouse and clicks.** See [What is verified](#what-is-verified) and [Fixes found with a real host](#fixes-found-with-a-real-host).

## Licence

VoidLink and moonlight-common-c are GPL-3.0. To port them, Nokcandu was relicensed from MIT to **GPL-3.0** (the user, sole author of every commit, chose this on November 13, 2026). Releases up to 0.12.18 keep the MIT licence they were published under. New files carry `SPDX-License-Identifier: GPL-3.0-only`.

## Layout

| Part | Where | What |
| --- | --- | --- |
| Streaming core | `Sources/NokcanduStreamCore/moonlight/` | VoidLink's moonlight-common-c fork (`voidlink-c` at `beed312`), with ENet and nanors. Built with `USE_MBEDTLS`; one change, marked `Nokcandu:` in `PlatformCrypto.c` (see below). Upstream moonlight-common-c `d85371c`, `be43885`, `62e0663`, `874ac95` and `f900dd4` applied on November 19, 2026 (see the Moonlight PC 6.2.0 review). |
| Pairing and requests | `Sources/NokcanduStreamCore/nk/nk_crypto.c`, `nk_http.c` | RSA identity and self-signed certificate, SHA-256 signatures, AES-128-ECB, and a small HTTP/HTTPS GET client that presents the client certificate and pins the host's. |
| AV1 | `Sources/NokcanduStreamCore/nk/nk_video.c` | Reads the AV1 sequence header and builds the `av1C` box VideoToolbox needs (VoidLink uses FFmpeg's bitstream parser for this on iOS). Also the core's log callback, which is variadic and so can't be written in Swift. |
| Opus | `Sources/NokcanduOpus/` (1.5.2, portable C only) and `nk/nk_audio.c` | Multistream decoding for stereo, 5.1 and 7.1. |
| Mbed TLS | `Sources/NokcanduMbedTLS/` (3.6.2) | Crypto for the core (AES-GCM/CBC, random) and for pairing and HTTPS. |
| Models and host API | `Sources/NokcanduStreams/Core/` | `StreamHost`, `StreamProfile`, `StreamLibrary` (saved in `Application Support/Nokcandu/streams.json`), `StreamClient` (server info, apps, art, launch/resume, quit, pairing), `StreamKeys` (Mac → Windows key codes). |
| App | `Sources/NokcanduStreams/App/` | `StreamsModel` (discovery, checks, pairing, Wake-on-LAN), `StreamConnection` (the core's callbacks), `StreamVideoDecoder`, `StreamAudioPlayer`, `StreamInput` (controllers and keys), `StreamWindow` (window, mouse, overlay), `StreamsViews` (the tab). |

Sources: Mbed TLS `mbedtls-3.6.2.tar.bz2` SHA-256 `8b54fb9bcf4d5a7078028e0520acddefb7900b3e66fec7f7175bb5b7d85ccdca`; Opus `opus-1.5.2.tar.gz` SHA-256 `65c1d2f78b9f2fb20082c38cbe47c951ad5839345876e46941612ee87f9a7ce1`. Opus's x86/ARM/MIPS SIMD folders, tests and demos were left out; Mbed TLS's `library/` and `include/` only.

### Why not the keychain

URLSession and Network.framework need a `SecIdentity` for a client certificate, which on macOS means importing the key into a keychain. Doing TLS with Mbed TLS keeps the identity in two files (`Application Support/Nokcandu/Streams/client.pem`, `client.key`, mode 600) and avoids keychain prompts. Hosts use self-signed certificates, so trust comes from pinning the certificate received while pairing: an HTTPS answer from any other certificate is refused (`NK_HTTP_ERR_PINNED`).

## How a stream runs

1. **Pairing** (`StreamClient.pair`, VoidLink's `PairManager`): the Mac shows a four-digit PIN to type on the host's Sunshine web page. Five steps: send our certificate with a salt (the host answers once the PIN is typed, up to two minutes); exchange encrypted challenges with a key from SHA-256(salt + PIN) (SHA-1 for hosts older than GameStream 7); check the host's signature and that its hash proves it knows the PIN; send our signed secret; confirm over HTTPS. A wrong PIN is caught before our secret is sent.
2. **Launch**: `/launch` (or `/resume` when the app is already running) with resolution, frame rate, the remote-input key, HDR, audio layout and controller mask. Another app already running is quit first.
3. **Connect**: `LiStartConnection` with the stream configuration. Codecs offered: H.264 always; HEVC when the Mac decodes it in hardware and the host encodes it; AV1 likewise (M3 and later); 10-bit with HDR on; 4:4:4 when chosen. A chosen codec removes the fallbacks.
4. **Video**: Annex B NAL units become length-prefixed samples; parameter sets on key frames make the format description; a hardware `VTDecompressionSession` decodes; frames go to an `AVSampleBufferDisplayLayer`, or with Renderer → Metal to `StreamMetalRenderer` (a `CAMetalLayer`, optionally without V-sync). Pacing: *Lowest latency* shows each frame at once; *Balanced* shows the newest on the next display refresh (`NSView.displayLink`); *Smoothest* keeps one in reserve. A decode error asks the host for a key frame.
5. **Audio**: Opus packets decode into a ring buffer that an `AVAudioSourceNode` drains. A limit on queued sound keeps it in step with the picture. Sound → **Audio buffer limit** sets that limit per stream profile (`StreamProfile.Audio.bufferLimitMs`). The range is 20–500 ms, because the ring holds half a second. Automatic is the previous fixed 60 ms, so existing profiles behave as before. The setting applies at once during a stream. PlayStation streams use the same player and setting. Added December 17, 2026, not yet checked on a Mac build.
6. **Input**: keys as Windows virtual keys (`0x8000 | vk`, as VoidLink does), ⌘ as the Windows key unless turned off; captured mouse movement (pointer frozen with `CGAssociateMouseAndMouseCursorPosition`, mouse coalescing off for every report) or absolute pointer position; high-resolution scrolling (120 per notch).
7. **Controllers**:
   - *Controller as it is*: each GameController controller is announced to the host with its type (PlayStation, Switch or Xbox, or as chosen) and capabilities, then sent on every change. Host rumble, motion requests and light colours go back to it.
     The stream reads these controllers itself. `DesktopPad.attach` leaves every controller to the stream when the stream has no profile, and leaves players two and up to it with a profile and Multiple controllers (`StreamControllerRouting.profileReadsController`). It then calls `rearm()` to restore the stream's button, motion and touchpad handlers.
   - *A Nokcandu profile*: while the stream window is the key window, `DesktopPad` uses the stream's profile and routes everything it outputs to the stream instead of the Mac: the mapped controller as player one, keys, mouse buttons and movement, scrolling and typed text. This is the full profile — layers, gyro aiming, Steam Controller trackpads, radial menus. "Keys and mouse only" sends no controller at all. Accessibility permission isn't needed for this, as nothing is posted to macOS.

### Use Everywhere controller override (November 18)

Streams → a stream profile → Controller → **Let Use Everywhere override** is an opt-in, per-stream
setting (`controller.allowEverywhereOverride`). It defaults off for both new and existing stream profiles.
When enabled and controller profiles are on, a valid active Use Everywhere profile takes priority over
the selected controller profile, including Controller as it is. Stopping Use Everywhere, disabling
controller profiles, or removing that global profile restores the stream's saved selection. A missing
selected profile resolves to controller-as-is; saved choices are never overwritten.

`StreamControllerRouting` resolves one snapshot for mapping, physical reader, player allocation and
Automatic emulated identity. Explicit Xbox/PlayStation/Switch/No controller choices remain intact. Profile
inheritance is respected. Changes to the override, the Everywhere profile, and its source/identity apply
during a stream: old mapped holds are released before the host controller is replaced, and input callbacks
are reattached even if the mapping engine updates the profile in place. Resolution shares the editor's
pending profile definitions; it does not add another profile-file read to each mapping evaluation.

Verified: app compilation and 24 focused tests (including eight override regressions) cover legacy decode,
round-trip persistence, opting in/out, raw-controller choice, stopping/disabled/missing global profiles,
missing selected profiles, inherited reader/identity and live-setting classification. Hardware acceptance
of mid-stream profile switching, release of real held keys and multiple-player routing remains pending.
The running signed app has not yet been rebuilt for this addition. Undo: turn the toggle off; an older
build ignores the new JSON field and uses its original selected profile. No profile/game migration needed.

Holding Esc for 5 seconds frees a captured pointer (Esc still reaches the host meanwhile; November 19). The start-of-stream hint lists the ways out for 15 seconds; a bar shows from the first second of holding Esc. Shortcuts during a stream: ⌃⌥⇧Q ends it, ⌃⌥⇧Z frees or captures the pointer, ⌃⌥⇧X switches full screen, ⌃⌥⇧S cycles the statistics, ⌃⌥⇧D minimises, ⌃⌥⇧K sends the Mac's shortcuts to the host or keeps them on the Mac (for that stream; the saved setting is unchanged).

## What is verified

Verified on November 13, 2026 (tests in `Tests/NokcanduCoreTests/StreamTests.swift`):

- Identity generation, signing and verification with PEM and DER certificates; the private key is written with mode 600 and reused.
- AES-128-ECB against the FIPS-197 test vector.
- Pairing steps 1–4 against a fake host that does the host's half of the exchange, with the right PIN (the host verifies our signed secret and hash) and a wrong PIN (refused before our secret is sent). Step 5 (HTTPS) is not covered by a test.
- Parsing Sunshine's server info and app list (including the mislabelled UTF-16 header), error status, addresses (IPv4, IPv6, ports, private ranges including Tailscale's), merging a typed host into its real ID with its profiles, unpairing a host that forgot us only when HTTPS says so.
- AV1 sequence header parsing and the `av1C` box from a synthesised 10-bit BT.2020 PQ header.
- The HTTP client with Content-Length, chunked and closed-connection answers.
- The app builds in release; all 698 Swift tests and the build-script tests pass.

Verified with the user's Sunshine host: pairing, HTTPS, launch and resume, AV1 1080p60 video, mouse and clicks, Bonjour discovery, and audio packets decrypting after the padding fix.

**Not yet verified**: sound heard by the user after the fix, keyboard typing, HDR, 4:4:4, H.264/HEVC on this Mac, Wake-on-LAN, rumble and motion, profile passthrough during a stream, VBAN with VBAN Receptor.

## Fixes found with a real host

Found on November 13, 2026 while streaming from the user's Sunshine PC.

- **The app froze during a stream** (no clicks, no keyboard, no way to end it, while the video kept playing). A sample of the hung process showed the main thread's display refresh waiting on the decoder's lock. The decoder thread held that lock while calling `VTDecompressionSessionDecodeFrame`, which can wait for VideoToolbox's output handler, and the handler took the same lock. Finished frames and the key-frame flag now have their own lock, which the output handler and the display refresh use; the decoder lock is only used on the decoder thread.
- **No sound**: every audio packet logged "Failed to decrypt audio packet". Mbed TLS 3 no longer sets a default padding mode in `mbedtls_cipher_setup`, and moonlight-common-c's Mbed TLS code was written for 2.x, so every AES-CBC `finish` failed. Audio is the only stream that uses AES-CBC (control and input use AES-GCM), which is why picture and input worked. The core now sets PKCS #7 padding for decryption and none for encryption (it pads itself), matching OpenSSL. Test: `StreamCoreCryptoTests` against NIST SP 800-38A.
- **Keyboard and mouse**: input is taken by a local event monitor on the stream window rather than relying on its first responder (the overlay's buttons could take focus). The tester confirmed the mouse and clicks work.
- **A pairing was erased by a failed check.** A host whose secure port took connections but never finished the handshake (`TLS -0x6800` timeout in the log; it recovered after restarting Sunshine) was treated as "unpaired" and its certificate deleted. Saved pairings are now never dropped automatically: only the user removes a host or pairs again. A host that still knows this Mac is reconnected without a PIN (`StreamClient.recoverPairing`: HTTPS with our certificate, accepted only when it answers that we are paired). A stuck secure port now says to restart Sunshine.
- **No way out**: a **Stream** menu (Show Stream, Free or Capture the Pointer ⌃⌥⇧Z, End Stream ⌃⌥⇧Q, End and Quit the App) and the menu bar icon's menu can end a stream.
- **No controller**: "Emulated controller type → No controller" sends none; a Nokcandu profile's keys, mouse and scrolling still go to the host.
- The log is `~/Library/Logs/Nokcandu/Streams.log` (host checks, pairing failures, TLS codes, the core's messages, the first input events).

- **Sunshine's secure port stuck after Nokcandu was killed mid-stream** (twice on November 13, 2026: the frozen copy force-quit, then an install that killed Nokcandu during a stream). Afterwards the host's HTTPS port (47984) accepts connections but never completes the TLS handshake (`TLS -0x6800` timeout), so pairing, launch and quit fail until Sunshine is restarted; plain HTTP keeps answering. Whether this is Sunshine's bug or something the abandoned session left is not known. Nokcandu now ends a running stream properly when it quits (`StreamsModel.endStreamForQuit`, up to 3 s), and development installs must not kill Nokcandu during a stream. The host is Apollo (it offers "Virtual Display"). Other clients that vanish don't do this, so something Nokcandu's session does is suspected; not yet known what. Nokcandu-specific traffic on that port during a stream was removed while this is open: host checks now pause during a stream (as in Moonlight), and automatic clipboard sync (Apollo's `/actions/clipboard` on every focus change) is off by default. Next evidence needed: Apollo's log (`sunshine.log` in its config folder, or the web page → Troubleshooting) from the minutes before it stopped answering.
- **Settings changed during a stream** were saved but not applied (found when VBAN was switched on mid-stream and nothing was sent). The stream window now keeps the current profile and applies what can change live (`StreamWindowController.apply`): volume, VBAN, frame pacing, statistics, full screen, mouse mode, scrolling, key options, clipboard, and the controller settings (the host sees the controllers leave and arrive again). Resolution, frame rate, bitrate, codec, HDR, colour, channels, sound on the host, the app and the route apply from the next stream; the editor says so while streaming.

- **No stream sound** (November 13, 2026): audio decoded normally (peaks around −3 dBFS), but the Mac's default output was a virtual device ("Jump Desktop Microphone"), and the playback engine was also found stopped. The tester switched the output to the MacBook Air speakers, which brought the sound back. Nokcandu now restarts its output when macOS reports an audio setup change (`AVAudioEngineConfigurationChange`, for example another engine in the app starting its microphone, as VBAN does) and checks it every 5 s, and the log records the output device, decoded packets, failures, level and queue every 5 s. If a stream is silent, check the log's "playing to" device first. Sound → **Play on** picks an output for the stream (a Core Audio device UID per stream profile); left on "The Mac's default output" it follows macOS's default, moving when that changes (a property listener on the default output device), and a chosen output that isn't connected falls back to the default. It can change mid-stream.

- **Picture inset on a MacBook with a notch** (November 13, 2026): "This Mac's display" asked for the whole screen (2940×1912), but a full-screen window stops below the camera housing, so the picture was letterboxed. It now asks for the usable area: the screen minus `safeAreaInsets.top` in full screen, the window's content size otherwise.
- **Bitrate, frames to buffer, Game Mode**: the bitrate slider is always shown (Automatic shows the value it would use); **Frames to buffer** (0–4, or Automatic from frame pacing: 0, 1, 2) holds decoded frames for the display's refreshes, showing a frame anyway once it has waited its buffer time so a still desktop isn't held back; Nokcandu declares `LSApplicationCategoryType` games and `LSSupportsGameMode`, so macOS turns Game Mode on for a full-screen stream (macOS decides; apps can't switch it on directly).

## VBAN microphone

A stream profile can also send this Mac's microphone over [VBAN](https://vb-audio.com/Voicemeeter/vban.htm), like VBAN Talkie, for VBAN Receptor or Voicemeeter on the PC (its own **Microphone (VBAN)** section → "Send the microphone"). It runs while the stream does. Settings: microphone (Core Audio device), receiver address (the stream's host by default) and port (6980), stream name (default `Stream1`), mono or stereo, sample rate. Packets are VBAN's 28-byte header (`VBAN`, sample-rate index, samples − 1, channels − 1, 16-bit PCM, 16-byte name, frame counter) and 256 samples of little-endian 16-bit PCM per channel (`VBANPacketizer`, tested in `VBANTests`). Verified November 13, 2026 that it sends: a stream's log showed mono 24 kHz "Stream1" to the host at exactly the expected rate (10,790 packets in 115 s), and VBAN Receptor received it once its *IP Address From* and *Stream Name* matched (it plays only a matching sender, and doesn't find new ones itself). Receptor then showed Overload and Underrun with no level.

Since then, to match VBAN Talkie: packets are sent on a steady clock (macOS delivers microphone audio in ~100 ms chunks; sending each chunk as a burst under- and overran the receiver), with a short backlog that drops the oldest audio rather than build delay; packet size is selectable (64, 128 or 256 samples: "Lowest latency", "Fast", "Steady"); the microphone goes through `VBANProcessor` (equalizer: low shelf 150 Hz, peak 1.5 kHz, high shelf 5 kHz, ±12 dB; gain −12…+24 dB; noise gate opening between −70 and −30 dBFS; compressor with threshold −10…−40 dBFS, ratio 1.5…6 and make-up gain; limit at −0.2 dBFS; `VBANProcessorTests`); mute (⌃⌥⇧M, Stream menu) and push-to-talk (a chosen key or mouse button, working in any app through a global monitor and never sent to the host) send silence so the receiver stays connected; a level meter in the stream's Sound settings (the stream once showed a green on-air microphone icon too; removed November 14, 2026, since macOS already shows its orange microphone dot in the menu bar, and mute and push-to-talk still flash "Microphone muted"/"Microphone on"); the log records the microphone's peak every 5 s. Processing and push-to-talk changes apply to the running sender; connection and format changes restart it. Not done: receiving a VBAN stream back (Talkie's Rx) and monitoring.

**The microphone stopping mid-stream** (November 14, 2026). VBAN went silent during a stream and stayed silent until it was switched off and on. `Streams.log` shows both dropouts that evening starting in the same second as "Audio: output restarted (the Mac's audio setup changed)": the default output moving to Jump Desktop Audio, and AirPods connecting. macOS stops an `AVAudioEngine` when the audio setup changes; the stream's sound already restarted itself, the microphone engine did not, and nothing was logged or shown. The sender now rebuilds its engine on `AVAudioEngineConfigurationChange` (with the input's new format) and a watchdog restarts it whenever no microphone audio has arrived for 3 seconds, whatever the cause. Restarts are logged ("VBAN: microphone restarted (…)"); if a restart fails it retries every 3 seconds and the stream shows "The VBAN microphone stopped. Trying to start it again…" once. Scope: every stream profile with VBAN on. No settings or migration. Not yet checked on the Mac: written without a build.

## Clipboard (Apollo hosts)

[Apollo](https://github.com/ClassicOldSong/Apollo), a Sunshine fork, shares the clipboard with its client Artemis through two HTTPS endpoints: `GET /actions/clipboard?type=text` returns the host's clipboard text as the raw body, and `POST /actions/clipboard?type=text` sets it from the raw body. Both need the client's certificate, the client's clipboard permissions in Apollo (Device Management: read clipboard / set clipboard; otherwise 401), and a running stream from that client (otherwise 403). Plain Sunshine has neither endpoint (404). Source: Apollo's `src/nvhttp.cpp`, read through a summary on November 13, 2026, not line by line, so check it there if this stops working.

With "Share the clipboard" on (Keyboard and Mouse, on by default), the Mac's clipboard text goes to the host when the stream window comes to the front (if it changed), and the host's comes back when you switch away. The Stream menu has "Send Clipboard to Host" and "Copy the Host's Clipboard". On a host without the endpoints the automatic sync stops quietly after the first 404; the menu items say why. Text only. Not yet verified against an Apollo host.

## MetalFX upscaling (December 9, 2026)

Stream profile → Picture → **Upscaling (MetalFX)**, for Moonlight and PlayStation streams alike. Off by default. With the
Metal renderer, a frame shown at least 5% larger than it's sent is converted to RGB at its own size (8-bit BGRA when the
screen is 8-bit SDR, as precise as what's shown and half the memory traffic; 16-bit float for 10-bit HDR),
scaled by MetalFX's spatial scaler (`MTLFXSpatialScaler`, perceptual colour processing, so SDR and PQ/HLG-encoded HDR
are both handled as they're encoded) to the size it's drawn at, then drawn into the frame; overlays follow in the same
render pass. All of it runs in the frame's own command buffer, so nothing waits; the cost is GPU time, shown in the
statistics. At the window's own resolution it isn't used. The setting applies immediately during a stream. Shown
greyed out with the reason without the Metal renderer or on a GPU without MetalFX. The profile field (`upscaling`) is
the one that existed hidden before; no profile had it on. Not yet measured on hardware: GPU time per frame at 1080p →
2560×1600 is the number to record.

## Picture shape and frame generation (December 10, 2026)

**Picture shape** (Picture, both stream types): how a picture whose shape differs from the screen or window is
shown. *Keep its shape* (the default, unchanged) letterboxes; *Fill the screen* covers it and trims the edges
(`StreamMetalRenderer.placement` takes the centred part with the area's shape; the display layer uses
`resizeAspectFill`); *Stretch* covers it at its shape (`resize`). The absolute-mouse mapping (`StreamView.videoRect`)
follows the same rectangle, so a pointer still lands where it's drawn. Applies immediately. 16:10 presets were added
at 800p, 900p and 1050p, which fill a 16:10 screen exactly.

**Frame generation** (Picture, both stream types; profile field `interpolation`, off by default): Apple's low-latency
frame interpolation (`VTLowLatencyFrameInterpolationConfiguration`, one interpolated frame, VideoToolbox, macOS 26)
in `StreamFrameGenerator`, between the decoder and the Metal renderer. For each decoded frame after the first, the
frame halfway from the previous one is made and shown as soon as it's ready, and the real frame half a smoothed frame
interval later (or at once when a newer frame arrives first). While a frame is being made, newer frames pass straight
through, so it never falls behind. The processor session starts in the background (its model can take longer than a
frame to load); frames pass through until it's ready. Used only when the decoded pixel format is one both the
processor and the renderer take; otherwise the log says why and frames are shown as they come. Generated frames are
in the decoded format with its colour attachments. Latency: about half a frame interval plus processing; the
statistics' decode-to-screen time includes it. While the stream's own frame rate doubled wouldn't fit the
display's refresh rate (with 10% room: 120 fps on a 120 Hz screen, 60 fps on 60 Hz), it pauses and frames pass
straight through, since the extra frames couldn't be shown and would only add latency; the log says when it pauses
and resumes (`StreamFrameGenerator.helps`).

## Not ported yet

From VoidLink, still to do: sending the microphone (VoidLink's Sunshine build), DualSense haptics (adaptive triggers were added November 19, 2026), trigger rumble, VoidLink-host extras (bitrate changes during a stream, Mac trackpad gestures). Left out on purpose: iOS-only features (on-screen controls, touch modes, Apple Pencil, rotation).

## Troubleshooting

- **Stutter every few seconds over Wi-Fi**: macOS Location Services scans Wi-Fi networks in the background, which can cause periodic lag (a known issue listed by Moonlight PC 6.2.0). Try turning Location Services off while streaming (System Settings → Privacy & Security → Location Services), or stream over Ethernet. AWDL (AirDrop, Handoff) can cause similar spikes.
- **"Couldn't reach the host"**: check the address and that Sunshine is running; it listens on TCP 47984, 47989 and 48010 and UDP 47998–48000. Over the internet those must be forwarded, or use a VPN address.
- **"The host's certificate has changed"**: the host was reinstalled or its certificate was reset. Remove it and pair again.
- **Black picture with sound**: the Mac may not decode the codec. Choose H.264 in the stream's Picture settings; check the log lines starting "Video:".
- **Pairing stops at the secure check**: the HTTP steps worked but HTTPS didn't. Note the host's Sunshine version.

- **Mac shortcuts to the host** (November 14, 2026): Input → **Send Mac shortcuts to the host** (on by default) turns macOS's own keyboard shortcuts off while the stream window is key and Nokcandu is active, so ⌘Tab, ⌘Space, ⌃←/⌃→, Mission Control, screenshots and the rest arrive as ordinary key events and go to the host (Windows+Tab, Alt-Tab with ⌥/⌘ swapped, Ctrl+arrows). It uses `CGSSetGlobalHotKeyOperatingMode` with "all but universal access" (the switch SDL's keyboard grab and moonlight-qt use); no permission is needed and the window server restores the shortcuts if Nokcandu exits or crashes. They come back on focus loss, minimise and stream end (`StreamSystemShortcuts`). Only while ⌘ is the Windows key: with ⌘ kept on the Mac, its shortcuts must keep working. ⌃⌥⇧ shortcuts stay with Nokcandu (⌃⌥⇧D minimises to get out of a full-screen stream). Controller keys from a Nokcandu profile now carry the held modifiers (`MODIFIER_CTRL` and so on) to the host too. **Not yet verified on a Mac**: written in a session without a macOS build.
- **Keyboard layout** (November 13, 2026): Input → **Keyboard layout** applies a Nokcandu keyboard layout (the same Mac key remapping games use, via `hidutil`) while the stream window is in front, so the remapped keys reach the host. It defaults to the default layout chosen for games ("The default layout"); "Normal keys" sends the keys unchanged. The layout is applied when the stream window becomes key and restored when it loses focus or the stream ends (`MacGameKeys.streamFront`, which records the previous mapping like a Mac game does, so a crash is recovered the same way). It can change mid-stream. Test: `StreamKeyboardLayoutTests`.
- **Header**: a running stream shows in the toolbar's Running strip next to running games (a stream icon with the running dot). Click shows the stream; its menu has Show Stream, Show in Streams, End Stream and End App on Host (named Quit App, End and Quit App and End Stream and Quit the App on the Host before November 27, 2026).
- **Emulated controller type** (renamed from "Controller on the host", matching VoidLink's wording): Automatic, Xbox, PlayStation, Switch Pro or No controller. Automatic sends each controller as its own kind, or as the Nokcandu profile's Emulated controller when it has one. Saved profiles keep their value (the stored key is unchanged).
- **Full screen didn't take** (November 13, 2026): a stream set to full screen opened in a window, and turning Full screen on mid-stream did nothing. `toggleFullScreen` was called straight after the window was shown, before the app was active, and macOS drops such a request (and one made during another transition) without an error. `StreamWindowController.setFullScreen` now brings the window forward, asks, and checks every 0.6 s until the window's state matches (up to 8 tries), skipping while a transition runs; the log records the result ("Window: full screen, content … pt on <display>"). Verified that the running stream window enters full screen when asked through Accessibility; the start-of-stream path is not yet confirmed on a new stream.
- **A picture inset on every side** is the window, not the stream: in a window the picture fits inside it. In full screen a 1920×1200 (16:10) picture fills a MacBook's screen below the notch (about 1470×924 pt, within a few points), but on a 16:9 display (for example 1920×1080) it has bars at the sides. Resolution → "This Mac's display" matches the display the stream plays on (Window → Display).
- **External displays** (November 13, 2026): the stream that looked inset was playing on the only display macOS reported, a 1920×1080 "EK1080T4KHR" (an HDMI dummy plug, per the user); the built-in screen wasn't listed. Stream window placement and "This Mac's display" used whichever display the window happened to open on. Window → **Display** now picks the display per stream profile (stored as the Core Graphics display UUID plus its name, `StreamDisplays`); "The display Nokcandu is on" (the default) follows Nokcandu's own window, then the pointer. A chosen display that isn't connected falls back to the default and the picker shows it as not connected. The stream opens and goes full screen there, and "This Mac's display" asks for that display's pixels (below the notch only on a display that has one). Changing it mid-stream moves the stream (out of full screen, across, back in); the picture size stays until the next stream, and moving to a display of a different shape says so. The log records the display at the start and on each move. Profiles saved earlier decode with no display chosen. Test: `StreamDisplaySettingTests`. Not yet tried with two displays connected.

## Quitting Nokcandu during a stream (November 14, 2026)

Asked for: a stream that is running when Nokcandu is shut down should end properly rather than vanish.

Before: `applicationWillTerminate` called `LiStopConnection` on another thread while the main thread waited up to 3 s. Keys held at that moment (⌘Q reaches the host as the Windows key going down) and the controllers were not let go on the host, and anything that ended Nokcandu with a signal (`kill`) skipped even that.

Now:
- `applicationShouldTerminate` answers "later" while a stream runs. `StreamsModel.endStreamBeforeQuit` ends it the way End Stream does (`StreamWindowController.endStream`: pointer freed, key releases and controller removal sent, 120 ms for them to leave, then `LiStopConnection`) and replies when the connection is closed, or after 5 s if the host never answers. This covers the Quit command, logging out, restarting or shutting down the Mac, and an update installing itself.
- End Stream itself now also removes the controllers before closing the connection (it used to do so after).
- SIGTERM and SIGINT quit Nokcandu through the same path. They get an empty handler, not "ignore", because an ignored signal is inherited by every game and tool Nokcandu starts.
- `endStreamForQuit` in `applicationWillTerminate` stays as a last resort.

Cannot be covered: a forced kill (SIGKILL, Force Quit) or a crash; the host then sees the stream time out, which is what hung Apollo's secure port twice.

**Not yet confirmed.** (A confirmation recorded here on November 14, 2026 was wrong: the installed app at the time was an earlier build without this change, as its log line "Stream ended because Nokcandu quit" shows; the build had not installed because Nokcandu was still running when the install step ran. 0.13.1 was released with this change tested only by the automated suites.) To check: start a stream, quit Nokcandu, and look for "Ending the stream because Nokcandu is quitting" in `~/Library/Logs/Nokcandu/Streams.log` and for the host showing no session and no stuck keys.

**HEVC showed a black picture** (November 14–15, 2026; it works in Moonlight and VoidLink against the same host). Every frame was rejected as bad data (−12909). The stream log showed why: the core hands over a frame's picture data in packet-sized buffers (1,376 bytes here), and a NAL unit continues across them with only its first piece starting with a start code. `StreamVideoDecoder.submit` converted each buffer to length-prefixed form on its own, so every continuation piece became a bogus NAL unit. The picture buffers are now joined first and converted once. This affected H.264 too (AV1 is passed through as it comes, which is why it worked). Also: decoding that fails for 5 s now ends the stream with "This Mac couldn't decode the stream" instead of asking the host for key frames forever (that flood left the host needing a restart), our key-frame requests are limited to four a second, and the stream log counts a repeated line instead of writing it thousands of times (that had erased the diagnosis). Not yet confirmed by the user.

**Frame handling and statistics** (November 15, 2026). Each frame's data was copied three times (joined, converted, then into the decoder's buffer); it now goes straight into the decoder's block buffer once, with H.264/HEVC start codes turned into lengths in place (only 3-byte start codes, which need room, take a second buffer). Frames shown on a display refresh are enqueued at once instead of going round the main queue again. Neither was measurable on its own (a 26 KB copy is microseconds), but both apply to every codec. The stream log now has a "Video stats" line every 5 seconds (received and shown fps, decode, host and network time, drops, display refresh rate). Measured on the user's host at 1920×1200, 120 fps, 34 Mbit/s, busy screen: AV1 decode 2.0–2.6 ms and host 2.4–3.1 ms, HEVC decode 1.9–2.3 ms and host 2.3–3.1 ms, network 2–5 ms, no drops; every frame received was shown. A still desktop reads about 20 fps because the host only sends frames when the screen changes. Not measured: the time from decode to the screen, and VoidLink side by side.

November 27, 2026: the short statistics ("FPS / Mac latency / RTT", formerly "FPS and latency") show `fps/Mac ms/network RTT ms`, unlabelled in the picture (the picker and its info say which is which); each latency is coloured on its own (Mac: green under 12 ms, yellow under 20; network round trip: green under 10, yellow under 25), coloured by position since bare numbers can repeat.

## Variable refresh (VRR), 0.15.6

`StreamProfile.Video.vrr` (nil = off). When on, the stream uses it only while all hold: Metal renderer, the window in full screen, and the window's screen reporting a variable rate (`NSScreen.minimumRefreshInterval` < `maximumRefreshInterval`: ProMotion, or Adaptive Sync set to Variable). Then `StreamMetalRenderer.setSync(vsync:variableRefresh: true)` stops the V-sync display link and sets `displaySyncEnabled = true` while frames are still drawn and presented the moment they're decoded (the V-sync-off path), and the window's CADisplayLink asks for the display's whole range instead of holding its top rate. Anything else falls back to the profile's V-sync, logged once ("variable refresh (VRR) not used: …"); with VRR off the renderer path is unchanged (`current.vsync = vsync`). Re-evaluated on entering/leaving full screen, moving displays and changing the setting. Why only on VRR displays: on a fixed-rate display, display sync without the link queues frames for refreshes (the ~70 ms path found November 19). **Unverified on VRR hardware**; Nonary's moonlight-qt VRR write-up adds host-timestamp pacing with an adaptive buffer for smoothness, not done here (latency first).

**VRR minimum present duration** (December 17, 2026). With VRR in use, each frame is presented with `present(_:afterMinimumDuration:)` set to the display's shortest refresh interval (`NSScreen.minimumRefreshInterval`, passed by `StreamWindow.applyRenderer` through `setMinimumRefreshInterval`), as Nonary's moonlight-qt does on macOS (`vt_metal.mm`). Intent: a frame decoded sooner than one refresh after the last one is shown at the panel's next possible refresh instead of possibly waiting a whole one. `StreamMetalRenderer.minimumPresentDuration` returns nil (plain present, the previous behaviour) without VRR or for an unknown or implausible interval (outside 2–50 ms). V-sync on and off are unchanged. **Unverified on VRR hardware**: the fork's own notes report frames still landing on an 8.33/16.67 ms grid on an external TV. Undo: remove the `minimum` branch before `buffer.present`.

**V-sync on at twice the display's rate** (December 17, 2026, hypothesis). V-sync on draws the newest decoded frame just before each refresh, so a stream at the display's rate shows a frame that has waited about half a refresh on average; at twice the rate, about a quarter (≈4 ms fresher at 60 Hz, no tearing, more bitrate and host GPU time). The Picture section shows a note with a "Use 120 fps" button when V-sync is on, VRR isn't in use on the stream's display and the stream is no faster than the display (`StreamProfile.fresherVsyncFrameRate`; nothing past 240 fps). Frames replaced before a refresh count as pacing drops in the statistics, which is expected here. Not yet measured: compare decode → screen at 60 and 120 fps with V-sync on, on a 60 Hz MacBook Air, and record it in `docs/investigations/`.
