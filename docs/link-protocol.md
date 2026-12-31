# Link protocol (connectors)

Written December 31, 2026. Status: **version 1 implemented** (app side, header and C client); the first connector is
the [Tsuki connector](https://github.com/seastwood/Nokcandu-Tsuki-Plugin). Design background:
[Addons, connectors and plugins](plugin-architecture.md), sections 5 and 7. Verification record:
[Tsuki connector on macOS](investigations/tsuki-connector-2026-12-31.md).

The link protocol is how other software connects to the running Nokcandu. A connector receives the remapper's
finished controller states, keys and mouse, and sends controller feedback back. Nothing is loaded into Nokcandu's
process: the connector is another process, or a library another app loads (Tsuki loads the Tsuki connector).

## Files

| Part | Where |
| --- | --- |
| Protocol header (plain C, no dependencies) | `Sources/NokcanduLink/include/nokcandu_link.h` |
| C client for connectors (non-blocking, no threads) | `Sources/NokcanduLink/include/nokcandu_link_client.h`, `Sources/NokcanduLink/nokcandu_link_client.c` |
| Server (sockets, peer checks, handshake, encoding) | `Sources/NokcanduCore/LinkServer.swift` |
| Remapper output to the link, button and axis conversion | `Sources/NokcanduCore/LinkPads.swift`, `Sources/Nokcandu/LinkConnectors.swift` |
| Tests (the C client against the server) | `Tests/NokcanduCoreTests/LinkProtocolTests.swift` |

The three `NokcanduLink` files are part of the shared library (`Packages/NokcanduShared`). Connectors copy a pinned
version; the Tsuki connector does so with `scripts/update-link.sh`. They are GPL-3.0-only like the rest of the
repository. Offering them under a permissive licence for non-GPL connectors is the copyright holder's decision and
has not been made.

## Transport

1. The connector connects a stream socket to `/tmp/nokcandu-<uid>/link-1.sock`. The folder must be a real 0700
   directory owned by the user (Nokcandu makes it when missing and refuses to listen otherwise; the client refuses
   to connect otherwise). The socket file is 0600.
2. The connector sends `HELLO` (roles, its name and version, the app it runs in). Nokcandu accepts only a peer of the
   same user (`getpeereid`), records its process ID (`LOCAL_PEERPID`) and reads its signer through its audit token
   (`LOCAL_PEERTOKEN`, so a reused process ID can't stand in), and replies `WELCOME` with one end of a
   new datagram socket pair attached (`SCM_RIGHTS`), or `REFUSED`. A hello must arrive within 2 seconds.
3. Continuous state travels on the datagram socket, one message per datagram: devices (on change and every second),
   pad states (on change) and profile state from Nokcandu; feedback from the connector. Both ends are non-blocking;
   a full buffer drops the datagram and the next state replaces it.
4. Ordered events that must not be lost (keys, mouse buttons, wheel, relative motion, release-all) travel on the
   stream socket. Nokcandu keeps them until the socket takes them and disconnects a connector whose backlog passes
   256 KB, so a stalled connector can't hold up the remapper or grow memory without bound. The connector sends
   `ROLES` on the stream socket when what it can take changes.
5. Closing the stream socket ends the session.

A new major version gets a new socket name (`link-2.sock`), so connectors built for version 1 keep working.
Readers ignore unknown message types and any bytes after the fields they know; minor versions only append fields.

Compared with the design in section 5 of the architecture document, version 1 differs in one point: keys and mouse
travel on the stream socket rather than the datagram socket, because a lost key-up would leave a key held in the
game.

## Messages

Every message starts with a 16-byte header: magic `NOKL`, major and minor version, type, flags, payload length.
Sizes are checked by static assertions in the header and by `testLayoutsMatchTheHeader`.

| Message | Direction, socket | Content |
| --- | --- | --- |
| `HELLO` | connector → Nokcandu, stream | Roles, name, version, host app (display only) |
| `WELCOME` | Nokcandu → connector, stream | Accepted version and roles, slot count (16); the datagram socket attached |
| `REFUSED` | Nokcandu → connector, stream | Reason (version, blocked, busy, malformed) and a short text |
| `ROLES` | connector → Nokcandu, stream | All current roles |
| `EVENTS` | Nokcandu → connector, stream | Up to 64 events: key (macOS virtual key code, positional), mouse button (1 left, 2 middle, 3 right, 4 back, 5 forward), relative motion, wheel, sideways wheel, release-all |
| `DEVICES` | Nokcandu → connector, datagram | The whole roster: slot 0–15, family, capabilities, vendor/product, name |
| `PAD` | Nokcandu → connector, datagram | One slot: buttons (GameStream's bits), sticks (y up), triggers 0–255, accelerometer (m/s²) and gyro (degrees per second), two contacts on each of two surfaces, battery |
| `PROFILE` | Nokcandu → connector, datagram | Active profile name, layer and gyro state (defined; not sent yet) |
| `FEEDBACK` | connector → Nokcandu, datagram | Per slot: reset, rumble, trigger rumble, light, trigger effect, raw device report |

Families and capabilities use the same values as GameStream (`LI_CTYPE_*`, `LI_CCAP_*`) and Tsuki
(`StreamingControllerV1.family`), so neither side converts them.

## Roles and trust

| Role | Meaning | Version 1 |
| --- | --- | --- |
| Output: pads | Takes controller states | Accepted without a prompt |
| Output: keys | Takes keys, mouse buttons, wheel and motion | Accepted without a prompt |
| Feedback | Sends feedback for the controllers it takes | Accepted; ignored without this role |
| Input: pads | Sends controller states into the remapper | **Refused** (`REFUSED_BLOCKED`): needs the user's Allow, not built yet |

Output-only connectors are accepted without a prompt because they only receive what the user's profiles produce,
and only while their own app is in front (below); a background process gets nothing. They are listed in
Settings › Addons with their process and signer (shown on hover). The signer (`TEAMID identifier`, `identifier
(ad-hoc)` or `unsigned`) is read from the connecting process, never from the name in the hello, and is the key a
future Allow list for input connectors will use. In version 1 the signer is shown, not enforced: any process of the
same user may connect, and it receives output only while it is the app in front.

## Routing in the app

`LinkConnectors` starts the server at launch and gives the route to the connector whose process is the frontmost
app (for the Tsuki connector: Tsuki). `DesktopPad` keeps the Streams window (`streamWindow`) and the link route
(`link`) side by side; `stream` is whichever is in front, so every existing "a stream is in front" path applies to
both. Differences from a Streams window:

- **Profile.** Chosen like for any app: the connector's app rule, Everywhere, or the Mac's default. A Streams
  window uses its stream profile instead.
- **Player one** goes through that profile (layers, switching, routines, overlay). Without a profile it is sent as
  itself.
- **Other controllers** are sampled at 250 Hz and sent as themselves, players two and up: a controller set to a
  player in the Controllers panel gets that slot, the others the next free one. Motion, touch and battery go with
  them where macOS reports them. Controllers Nokcandu reads itself (`MappedGamepads`) are included.
- **Keys and mouse** go to the connector only when it holds the keys role (`sendsKeysAndMouse`); otherwise they
  are posted on the Mac as usual and reach the app in front. Absolute pointer positions and typed text have no
  equivalent in Tsuki's desktop reports, so they are posted on the Mac.
- **Feedback.** Rumble and trigger rumble are levels that last until changed (or for `duration_ms`), replayed in
  0.2-second pulses as Streams does; player one's goes through the profile's Game rumble setting. Lights, trigger
  effects and raw device reports are received but not applied yet.
- **Ending.** When the app goes to the background, the route sends release-all and neutral states for every
  slot, and the controllers go back to the remapper. The roster stays, so the game sees idle controllers instead
  of unplugged ones; it is refreshed when the app comes back. When Nokcandu quits or the connection ends, the
  connector reports no controllers and releases everything it held.

## Limits

| Limit | Why | What would lift it |
| --- | --- | --- |
| Feedback, motion and touch reach Tsuki for player one only on Tsuki's side | `StreamingPadSourceV2.feedback`, `details` and `surface` address the primary controller only | An indexed feedback and details callback in Tsuki's SDK ([Nonary/Tsuki#2](https://github.com/Nonary/Tsuki/issues/2)) |
| The controller overlay stays in Nokcandu's window above Tsuki | Tsuki's `video-draw/1` has no Metal backend on macOS | A Metal draw hook in Tsuki ([Nonary/Tsuki#2](https://github.com/Nonary/Tsuki/issues/2)) |
| DualSense haptics (waveforms), lights and adaptive triggers from a Tsuki stream | Not carried in version 1 | Map Tsuki's waveform payload and device reports to `NKL_FEEDBACK_*` and apply them |
| A notarized Tsuki for macOS would refuse the connector | Hardened runtime library validation (verified, see the investigation) | `com.apple.security.cs.disable-library-validation` in Tsuki's macOS build ([Nonary/Tsuki#2](https://github.com/Nonary/Tsuki/issues/2)) |
| A sandboxed (App Store) Nokcandu can't serve `/tmp` | Sandbox (verified in the sandbox probe) | Serve from the app's container; not built |

## Fresh install, migration and Undo

Nothing is migrated: the server only listens, and no setting or file of an existing installation changes. A second
Nokcandu (a development copy beside the installed one) doesn't take over a socket another copy is serving. Undo:
remove the connector from Tsuki (`scripts/install.sh --remove` in its repository). Reverting the change removes the
server; the socket file is removed when Nokcandu quits.
