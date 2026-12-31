# Tsuki connector on macOS (phase 2)

December 31, 2026. Design: [Addons, connectors and plugins](../plugin-architecture.md), sections 5, 7 and 11.
Protocol reference: [Link protocol](../link-protocol.md). Connector: the Nokcandu-Tsuki-Plugin repository.

## Question 1: does a macOS Tsuki build load native core plugins?

Tsuki publishes Windows builds only, and its README documents Windows and Linux. Tested on a test Mac (Apple
silicon, current macOS) with Tsuki at commit `62a3e60` (1.0.5 Beta 4) and its pinned Streaming SDK `80e5aec`.

| Step | Result |
| --- | --- |
| `cargo build -p tsuki --locked` (debug) | **Builds** after `brew install freetype` (missing `freetype2.pc`; FFmpeg, Opus, OpenSSL and SDL from Homebrew were already present). The binary is ad-hoc, linker-signed, without the hardened runtime |
| Loader source (`sdk/plugins/src/native.rs`) | The Unix path is plain `dlopen(path, RTLD_NOW \| RTLD_LOCAL)` then `streaming_get_provider_v1` or `streaming_get_media_v1`; nothing macOS-specific is excluded. On macOS plugins run in native mode (the sandbox exists only on Linux and Windows) |
| Connector library and both bindings in `core-plugins/` beside the backend | `tsuki plugins list` shows `core.controller-source.nokcandu` (controller-source/1) and `core.desktop-input.nokcandu` (desktop-input/1), version 0.1.0 |
| `tsuki plugins check-media` | **Loads** the library, validates both tables (ABI 1, sizes, required callbacks, the V2 controller tail and the extended mapper) and unloads it: "checked 2 package media providers". Same result with and without `STREAMING_CORE_SANDBOX=off` |

**Verified:** a macOS build of Tsuki discovers, loads and accepts the connector. **Not verified:** a stream from a
real host with the connector selected (no host was available), and Tsuki's Qt launcher on macOS (not built).

## Question 2: how does library validation treat our signature?

Tsuki's own debug build links Homebrew libraries, which a hardened-runtime build couldn't load either, so the
policy was tested with `tests/load_host.c` in the connector repository: a minimal host that loads the library
exactly as Tsuki's loader does and checks both tables. The host and the library were signed in different ways.

| Host | Library ad-hoc | Library signed by another identity (self-signed, no team) |
| --- | --- | --- |
| No hardened runtime (like today's local Tsuki build) | Loads | Loads |
| Hardened runtime, ad-hoc | **Refused**: "mapping process and mapped file (non-platform) have different Team IDs" | **Refused**, same message |
| Hardened runtime, signed by the same self-signed identity as the library | **Refused** | **Refused** (no team ID on either side, so no match) |
| Hardened runtime with `com.apple.security.cs.disable-library-validation` | Loads | Loads |

**Verified:** with the hardened runtime, macOS refuses a library signed by anyone but the host's team, whatever
the library's signature. Notarized Developer ID apps must use the hardened runtime, so a released macOS Tsuki would
refuse the connector (and every other third-party native plugin) unless it carries
`disable-library-validation`. **Not tested:** two Developer ID signatures with the same team (allowed by Apple's
rules, but irrelevant here: the connector can't be signed with Tsuki's team).

## What was built

- `nokcandu_link.h` and a non-blocking C client in this repository; the server, conversions and app routing
  (see the protocol reference).
- The connector (C): `controller-source/1` with the source model (`StreamingPadSourceV2`: 16 players, battery,
  primary motion and touch, feedback) and `desktop-input/1` as a watching extended mapper (claims nothing, so the
  user's own keyboard and mouse are untouched; Nokcandu's keys are returned on focused polls). One library, two
  bindings (`"library"` on the second).
- Settings › Addons lists connected connectors and links to the connector.

## Evidence

- Unit suite: 893 tests, 1 skipped, 0 failures, including `LinkProtocolTests` (12): layouts, handshake and peer
  identity, state and feedback, feedback ignored without the role, 150 ordered events across three messages, a
  role change, refusal of an input-only connector and of a disallowed peer, session end, reconnect after a server
  restart, a malformed hello, conversions.
- Connector test (`make test` in the connector repository): the built library against a stand-in for Nokcandu.
  Covers no controllers while Nokcandu is absent, the roles message when desktop-input opens, three slots with a gap
  (`attached`), families, battery, primary details (motion, touch, device ID), feedback for player one, the
  waveform not forwarded, the user's own key passed on, key/mouse/wheel reports with modifiers, merged motion, a
  small capacity keeping the rest queued, and releases for everything held when Nokcandu goes away.
- `tsuki plugins check-media` and the library-validation matrix above.

## Not verified

- A real stream through Tsuki with the connector, so the latency, the feel of motion axes (passed through in
  GameController's axes, as Streams does) and rumble from a real game are untested.
- The app routing with Tsuki in front (`LinkConnectors`): built and compiled, not exercised with a running Tsuki.
- Nokcandu's installed copy: the update is queued to install when Nokcandu quits.

## Review follow-ups

A review of the first version found and fixed: player one's battery was missing while a profile applied; keys held
in the previous app could be released to the connector instead of the Mac when Tsuki came to the front (depending
on observer order); leaving Tsuki sent an empty roster, unplugging every controller in the game on each switch; the
server's control reader dropped a connector when a message was split across reads; a failed welcome closed a
descriptor before its dispatch source finished cancelling; the client closed the welcome's datagram descriptor if
the message arrived in two reads; the signer was looked up by process ID (now the audit token); the protocol text
claimed the signature was checked (it is displayed only). The connector now reads the link on every desktop-input
call, so a keys-only session doesn't stall when another plugin is the controller source. Player one's motion and
touch stay with the profile by design (the profile may map them), so Tsuki gets none for player one while a
profile applies.

## Tsuki issue

Filed as [Nonary/Tsuki#2](https://github.com/Nonary/Tsuki/issues/2) on December 31, 2026, with the
library-validation matrix above as evidence. Open; no response yet. The filed text adds the tested build and the matrix; the original draft follows.

Title: *macOS: third-party native core plugins (library validation, per-controller feedback, Metal draw hook)*

1. **Library validation.** A notarized macOS build will use the hardened runtime, which refuses libraries signed
   by other teams (tested: "different Team IDs"). Third-party `core-plugins/` libraries would need
   `com.apple.security.cs.disable-library-validation` in Tsuki's macOS entitlements, or a documented alternative.
2. **Per-controller feedback and details.** `StreamingPadSourceV2.feedback`, `details` and `surface` address only
   the primary controller. A source that owns 16 controllers can't route rumble or trigger effects to players two
   and up, or report their motion and touch. Suggested: indexed variants (`feedback_at`, `details_at`) in a V3 tail.
3. **Metal draw hook.** `video-draw/1` supports DXGI, SDL OpenGL and Vulkan; on macOS a Metal backend would let a
   plugin draw an overlay into the frames without an extra window.

## Options considered

| Option | Outcome |
| --- | --- |
| Snapshot model (`StreamingPadSnapshotSourceV1`: Tsuki owns the devices, the plugin maps them) | Rejected, as the design said: Nokcandu reads controllers SDL doesn't (Switch 2, GameCube adapters, Steam Controller directly) and both would fight over exclusive access |
| Keys and mouse on the datagram socket, as the design sketched | Rejected: a dropped key-up leaves a key held in the game. They use the stream socket with a bounded backlog |
| Keys claimed by the desktop mapper (`input.keys`) | Rejected: it would take the user's own keyboard from Tsuki's default mapping. Watching with no claims still gets focused polls, whose reports Tsuki forwards (`desktop/provider.rs`, `map_extended`, `why == 0` for polls) |
| Nokcandu converting keys to Windows virtual keys | Not possible in the app: the table lives in the Streams addon. The protocol carries positional macOS key codes and the connector converts (table generated from `StreamKeys.swift`) |
