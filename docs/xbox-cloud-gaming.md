# Xbox Cloud Gaming (and Xbox console streaming) in Streams — plan

Started December 4, 2026, after PlayStation Remote Play (0.16.0-beta.2). Status: **research done, nothing built**.

## Goal

Xbox Cloud Gaming (xCloud) as a stream source beside Sunshine hosts and PlayStation consoles, with Nokcandu's controller profiles working in full: Nokcandu builds the controller state itself and sends it over the stream, the same way PlayStation streams do. That means every controller Nokcandu reads (Steam Controller, Switch Pro, DS4/DualSense, Xbox…) with layers, gyro modes and macros reaches the game as an Xbox controller, with no macOS virtual controller and no Apple entitlement needed.

The same protocol also streams from an Xbox console at home (xHome), so an owned Xbox Series/One comes with it for little extra work.

## Routes looked at

| Route | Examples on GitHub | Controller profiles | Latency | Size / upkeep | Verdict |
|---|---|---|---|---|---|
| Wrap xbox.com/play in a WKWebView, inject scripts | arunyagoojar/Mac-XCloud (Swift, MIT), Better xCloud userscript | Only by faking `navigator.getGamepads()` from JS; the web client reads pads once per animation frame | Safari's WebRTC jitter buffer + web compositor + JS event loop; Nokcandu's Metal renderer, V-sync off and frame pacing can't be used | Small; breaks whenever Microsoft changes the web app | No: can't meet the "every tenth of a millisecond" rule |
| Electron client | unknownskl/greenlight, Geocld/XStreaming-desktop (both MIT) | Through Chromium's Gamepad API only | Chromium's WebRTC; no control over the renderer | ~300–900 MB, a second runtime | No |
| **Native client in Nokcandu** | Protocol from unknownskl/xbox-xcloud-player (TypeScript, MIT); sign-in as in xal-node (MIT); owenselles/CloudNow shows a native Swift + WebRTC Xbox client working on tvOS (MIT) | Full: Nokcandu writes the gamepad frames itself, sent the moment something changes | Same decoder and Metal pipeline as Sunshine and PlayStation streams; Nokcandu controls jitter buffering and input reliability | One WebRTC library to vendor; protocol upkeep when Microsoft changes things (as with chiaki-ng) | **Recommended** |

## The protocol (from xbox-xcloud-player, MIT)

- **Sign-in**: Microsoft device-code sign-in (show a code, the user enters it at microsoft.com/link; no password ever in Nokcandu) → Xbox user token → XSTS → `gssv` token → stream tokens: `xgpuweb` (Game Pass cloud), `xgpuwebf2p` (free-to-play/ad-supported cloud), `xhome` (own console). Tokens kept owner-only like `playstation.json`.
- **Session**: REST calls to the regional `*.gssv-play-prod.xboxlive.com` host to list titles/consoles, start a session, wait for it to be provisioned, then exchange SDP and ICE over REST. The device profile sent decides the picture (the "windows" profile gets 1080p; 1440p is offered to Ultimate members on supported clients, to be tested).
- **Media**: one WebRTC peer connection. Video H.264 (HEVC/AV1 to be probed), audio Opus stereo, microphone Opus upstream.
- **Data channels**: `input` (protocol `1.0`, binary), `control` (`controlV1`, JSON: gamepad added/removed, key frame requests), `message` (`messageV1`, handshake, title events, on-screen keyboard), `chat` (`chatV1`, microphone/party chat).
- **Input reports** (`input` channel), bit flags: Metadata 1, Gamepad 2, Pointer/touch 4, ClientMetadata 8, ServerMetadata 16, Mouse 32, Keyboard 64, Vibration 128, Sensor 256, UnreliableInputReport 512, UnreliableInputAck 1024.
  - Gamepad frame (23 bytes): gamepad index 0–3, Nexus (Xbox button), Menu, View, A/B/X/Y, D-pad, bumpers, stick clicks, both sticks, both triggers.
  - Mouse and keyboard frames exist for titles that support mouse and keyboard.
  - Vibration from the server: four motors (left, right, **left trigger, right trigger**) with duration, delay and repeat.
  - An unreliable input report exists, so input doesn't have to wait behind a lost packet on an ordered channel.

## What xCloud carries, and what Nokcandu does with it

| Area | xCloud | Nokcandu |
|---|---|---|
| Titles | Game Pass cloud library, "Stream your own game", free ad-supported tier; own Xbox console (xHome) | Browse/search titles with artwork inside Streams; each title saved like a host so it can sit in the sidebar; consoles found on the account listed too |
| Picture | Up to 1080p (1440p and higher bitrate for Ultimate on supported clients), 60 fps | Highest the account gets; existing Metal renderer, V-sync off, newest-frame drawing, overlay, statistics |
| Controller | Xbox-shaped pad, up to 4 (gamepad index) | The profile's output, any controller, layers, gyro → stick/mouse (no gyro in the protocol), macros; co-op players by index, other players as themselves |
| Rumble | 4 motors incl. trigger rumble | To every controller Nokcandu can rumble, trigger motors where the controller has them, with the profile's game-rumble strength |
| Mouse & keyboard | For titles that support it | Mac keyboard/mouse, and profile outputs mapped to keys/mouse |
| Sound / microphone | Opus stereo; party chat upstream | Existing stream audio; microphone like PlayStation streams |
| On-screen keyboard | Text entry event | Type and paste with the Mac keyboard |

Limits that come from Microsoft: Xbox-controller input only (gyro/touchpad only through profile remaps), resolution and bitrate set by the service and the account tier, queues for busy titles.

## The one real decision: which WebRTC

1. **libdatachannel** (C++, MPL-2.0, can use Mbed TLS which Nokcandu already vendors): ICE/DTLS/SRTP/SCTP data channels with an H.264 RTP depacketizer. Frames go straight into the existing `StreamVideoDecoder` exactly like Sunshine and PlayStation frames, so no second decoder or jitter buffer sits in the way. Small. Nokcandu would write receiver-side NACK/keyframe requests and its own minimal jitter handling. **Lowest latency, most work.**
2. **libwebrtc** (Google's, via the LiveKit xcframework CloudNow uses): everything done, proven against xCloud, but tens of MB, its own decoder and jitter buffer (playout delay can be pushed toward zero but not removed), and a big binary to keep updated.

Proposal: spike libdatachannel first (stage 1); if packet-loss recovery on Wi-Fi can't be made solid, fall back to libwebrtc behind the same Swift interface.

## Stages

1. **Spike**: sign-in (device code), list titles, start one session, get the WebRTC connection up with libdatachannel, decode one frame into the Metal renderer. Measure decode-to-display time and loss recovery on Seth's 5 GHz Wi-Fi.
2. **Session**: video, audio, `control`/`message` handshake, input from controller profiles (sent on change, unreliable reports where the server accepts them), vibration incl. trigger motors, statistics, settings that apply live vs next stream.
3. **Titles UI**: Add Xbox Cloud Gaming…, sign-in sheet, title browser, titles pinned to the sidebar, queue/wait state.
4. **Extras**: mouse & keyboard titles, microphone (chat channel), on-screen keyboard, co-op by gamepad index, 1440p/codec probing.
5. **Xbox console (xHome)**: consoles on the account listed beside PlayStation consoles, same session code.
6. **Pre-release** as a beta, like PlayStation streams.

## Credits and risks

- Credit unknownskl (xbox-xcloud-player, Greenlight, xal-node) for the protocol and sign-in work; keep their MIT notices. Not endorsed by Microsoft.
- Unofficial client: Microsoft can change sign-in or the protocol at any time (Greenlight has had sign-in breakages); updating is part of upkeep, as with chiaki-ng.
- Needs an account with cloud gaming (Game Pass Essential/Premium/Ultimate, or the free ad-supported tier) to test.
