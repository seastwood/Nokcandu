# Xbox Cloud Gaming and Xbox console streaming in Streams: implementation spec

Written December 5, 2026, after 0.16.1. Status: **scrapped** (December 5, 2026). A native client isn't allowed under Microsoft's terms (section 11), so the code was removed and the `xbox` branch deleted. This file is kept for when Nokcandu has Microsoft's permission or Apple's virtual-controller entitlement (`com.apple.developer.hid.virtual.device`). With the entitlement, Microsoft's own client in a browser could receive full controller profiles. Sections 10–11 record what was built and tested before it was dropped. December 18, 2026: the project dropped Xbox streaming completely, including the "open xbox.com/play in the browser" button; there is no local-only Xbox route comparable to PlayStation Remote Play, since sign-in, console discovery and session setup all go through Microsoft's servers.

Implementers should read this whole file first, then the Nokcandu files in "Read before writing code". Everything below was checked against the sources named in "Sources" on December 5, 2026. Where the sources disagree or nobody has confirmed something, this file says so and says what to do.

---

## 1. What to build

Two new kinds of stream host beside Sunshine hosts and PlayStation consoles:

1. **Xbox Cloud Gaming** (xCloud): Game Pass cloud games, "Stream your own game", and the free ad-supported tier, streamed from Microsoft's servers.
2. **Xbox consoles** (xHome, "Remote Play"): an Xbox Series X|S / One on the same Microsoft account. It uses the same protocol, so it comes almost for free.

Both are **native**: Nokcandu talks to Microsoft's servers itself. Video goes into the existing VideoToolbox decoder and Metal renderer, sound into the existing stream audio, and controllers go through Nokcandu's own controller profiles. There is no web view, Electron app or browser Gamepad API anywhere in the stream.

### Requirements

- **Controller profiles must be fully functional.** Every controller Nokcandu reads (Steam Controller 2015/2026 trackpads and grips, Switch Pro with gyro, DualSense/DS4, Xbox, …), with layers, gyro modes, macros, sequences, radial menus and co-op player profiles, reaches the game as an Xbox controller. Section 6.4 covers this in detail.
- **Microphone input if at all possible**: the Mac's microphone (or a USB DualSense's own microphone) to the game and party chat, with the same mute controls as PlayStation streams. Section 6.6.
- **Latency is paramount; every tenth of a millisecond counts.** No smoothing and no batching. Input goes out the moment it changes, and frames go to the decoder the moment they're complete. Metal with V-sync off is the default. Nothing new may make the current V-sync-off latency worse.
- **Stability first.** New options default to current behaviour. Settings save when the user lets go of a control. Settings that can apply live apply immediately and show it; those that need a restart show as pending.
- **Features this Mac or this service can't do stay visible but greyed out**, with the info button saying why.
- **UI names show the technical name too** (for example "1080p HQ (1080HQ)", "H.264").
- **Never call Nokcandu "free"** and never compare it to other programs. Credit the projects it borrows from (section 9).
- **Logs must be safe to post publicly.** The existing `ShareableLog` already cleans every line; add the Xbox-specific secrets (section 6.9).
- **Files stay bounded**: no unbounded caches; artwork cache capped.
- **Most users are very technical adults**, so explanations can be precise.

### Not in scope

Touch controls, the on-screen keyboard UI (the server draws its own; see 5.7), Xbox 360 back-compat edge cases, purchasing, a web view, and any server of Nokcandu's own.

---

## 2. Decisions (with reasons)

| Decision | Choice | Why |
|---|---|---|
| Client | Native, in Nokcandu | Full controller profiles, Nokcandu's Metal pipeline and V-sync-off latency. A web wrapper can't do these. |
| WebRTC | **libdatachannel 0.25.0** (MPL-2.0, C++17), vendored as source in a SwiftPM target, using Nokcandu's own Mbed TLS 3.6.2 | Small, readable source like every other vendored library in Nokcandu. No 600+ MB binary download, nothing extra in the app. Raw RTP access lets Nokcandu hand each frame to its decoder the instant it's complete. |
| What Nokcandu writes on top of libdatachannel | Video RTP receive: reordering, H.264/HEVC depacketizing, NACK, keyframe requests, **transport-wide congestion control (TWCC) feedback**; plus the Xbox protocol | libdatachannel has none of the receiver-side recovery. Its `H264RtpDepacketizer` silently produces broken frames on loss and mishandles sequence wrap. TWCC feedback is what Microsoft's server likely uses to pick a bitrate (libwebrtc-based clients reach 25–29 Mbps at 1440p). |
| Fallback | LiveKit's libwebrtc xcframework (MIT, `livekit/webrtc-xcframework` 150.7871.10), **only** if the stage 2 gate (section 8) fails | It's proven against xCloud by CloudNow, but heavy: the release zip is 687 MB for all platforms, it's a binary dependency (hurts the scanrepo score) and has its own jitter buffer. Keep the session code behind a small media protocol so it could be swapped in. |
| Sign-in | Microsoft device code (show a code; the user enters it at microsoft.com/link in their browser) | No password ever passes through Nokcandu. Passkeys and 2FA work. It's what Greenlight and CloudNow use. |
| Client identity | Microsoft's web client identity (`www.xbox.com`, app 29.19.17, SDK 10.6.57, osName `macOS`), as CloudNow pins it | CloudNow measured 1440p at 25–29 Mbps with this identity and 720p at about 5 Mbps with a native-app identity, same account and title (August 16, 2026). |
| Input | The **modern unreliable input** (input v9–v10 on `unreliableinput`/`reliableinput`), falling back to legacy input v1–v8 on `input` when the server doesn't offer it | The modern protocol carries per-button transition counters, so a lost packet can't lose a press and nothing waits behind a lost packet. |
| Host model | One host per Microsoft account for cloud ("Xbox Cloud Gaming"), one host per console; **one stream profile per game** | Fits the existing Streams model: hosts in the sidebar, profiles under them. |

---

## 3. Read before writing code

Nokcandu (start here; the PlayStation work is the template for almost everything):

- `docs/playstation-remote-play.md`: how a non-Sunshine host was added end to end.
- `Package.swift` (how C libraries are vendored), `Sources/NokcanduRemotePlay/NOKCANDU-CHANGES.md` (the format for notes on vendored code).
- `Sources/NokcanduStreams/Core/StreamModels.swift` (`StreamHost`, `StreamProfile`; new fields must be optional so old `streams.json` still decodes), `PlayStationStreams.swift` (key storage owner-only, PSN sign-in, tests next to it), `ShareableLog.swift`, `PlayStationLogPrivacy.swift`.
- `Sources/NokcanduStreams/App/StreamConnection.swift` (`startPlayStation` is the pattern for `startXbox`), `PlayStationSession.swift` (feeding `connection.video.submit` with `DECODE_UNIT`s pointing into the network buffer; `connection.audio.setup/play` for Opus; haptics; `PlayStationMicrophone`), `StreamInput.swift` (`StreamGamepads`: players, profile routing, `sendPlayStation`; keyboard via `StreamKeys.windowsKey`), `StreamWindow.swift` (mouse/keyboard `LiSend*` calls around lines 990–1040; stats HUD; rumble delegate), `StreamsModel.swift`, `StreamsViews.swift` (sidebar, profile editor), `PlayStationViews.swift` (Add sheet, sign-in sheet, console page, Copy Log button), `PlayStationConsoles.swift`.
- `Sources/NokcanduStreams/App/StreamNotices.swift`: the Do Not Disturb and Steadier Wi-Fi suggestions (already shown on every stream page).
- `AGENTS.md` and `docs/engineering-learnings.md`.

External sources (all MIT unless noted; pinned commits below):

- **Greenlight** `unknownskl/greenlight` @ `30e31d9dcb` (2026-11-30): `packages/player/src/server/index.ts` (REST), `packages/player/src/client/lib/` (channels, input packet, SDP, ICE, Teredo), `packages/desktop/main/helpers/xcloudapi.ts` and `streammanager.ts` (session states, wait times, `/connect`).
- **xal-node** 1.1.6-beta2 (npm, by unknownskl): `src/msal.ts` (device code, XSTS, gsToken, transfer token).
- **CloudNow** `owenselles/CloudNow` @ `9483d64c93` (2026-12-03): `Documentation/XboxCloudGaming.md`; `CloudNow/Xbox/` (`XboxCloudOfferingService.swift` identity profile, `XboxCloudSessionAPI.swift`, `XboxCloudSignalingAPI.swift`, `XboxCloudWebRTCContracts.swift`, `XboxModernInputCodec.swift`, `XboxLegacyInputCodec.swift`, `XboxCloudInputDriver.swift`). CloudNow describes itself as clean-room. Nokcandu reimplements from the facts below and credits it; don't copy its code.
- **Better xCloud** `redphx/better-xcloud` @ `ea4d19f280` (2026-11-11): `src/utils/network.ts` (device info, osName per resolution, ICE patching), `src/utils/xcloud-interceptor.ts` (`/configuration` overrides: mic, MKB, unreliable input).
- **libdatachannel** `paullouisageneau/libdatachannel` @ `ec717c8c76` (0.25.0, 2026-12-02, MPL-2.0) with its submodules: libjuice `9924b45` (MPL-2.0), usrsctp `6a768c4` (BSD-3), libsrtp 2.8.0 `d33b8ff` (BSD-3), plog `94899e0` (MIT). nlohmann json is only for its examples; leave it out.

---

## 4. Protocol reference

All JSON over HTTPS. Field names are exact. "→" means "the response contains".

### 4.1 Signing in

1. **Device code.** `POST https://login.microsoftonline.com/consumers/oauth2/v2.0/devicecode` (form): `client_id=1f907974-e22b-4810-a9de-d9647380c97e`, `scope=xboxlive.signin openid profile offline_access` → `user_code`, `device_code`, `verification_uri`, `expires_in`, `interval`, `message`. This is Microsoft's public client ID used by Greenlight, xal-node and CloudNow; it's not a secret.
2. **Poll.** `POST https://login.microsoftonline.com/consumers/oauth2/v2.0/token` (form): `grant_type=urn:ietf:params:oauth:grant-type:device_code`, `client_id`, `device_code`. Wait `interval` seconds between polls. `authorization_pending` means keep polling; `slow_down` means add 5 s; `expired_token`, `authorization_declined` or `bad_verification_code` mean stop. Success → `access_token`, `refresh_token`, `expires_in`.
3. **Refresh** (whenever the access token has under 60 s left): same token endpoint, `grant_type=refresh_token`, `client_id`, `refresh_token`, `scope=xboxlive.signin openid profile offline_access`. A 400 means the user must sign in again. Microsoft may return a new refresh token; keep it.
4. **Xbox user token.** `POST https://user.auth.xboxlive.com/user/authenticate`, headers `x-xbl-contract-version: 1`, `Content-Type: application/json`, body `{"Properties":{"AuthMethod":"RPS","SiteName":"user.auth.xboxlive.com","RpsTicket":"d=<access_token>"},"RelyingParty":"http://auth.xboxlive.com","TokenType":"JWT"}` → `Token`.
5. **XSTS** (once per relying party). `POST https://xsts.auth.xboxlive.com/xsts/authorize`, headers `x-xbl-contract-version: 1`, body `{"Properties":{"SandboxId":"RETAIL","UserTokens":["<user token>"]},"RelyingParty":"<rp>","TokenType":"JWT"}` → `Token`, `DisplayClaims.xui[0].uhs` (and `gtg` = gamertag, `xid` = XUID).
   - `http://gssv.xboxlive.com/` for streaming.
   - `http://xboxlive.com` for the console list (section 4.3), used as `Authorization: XBL3.0 x=<uhs>;<token>`.
6. **Streaming token** (one per offering). `POST https://<offering>.gssv-play-prod.xboxlive.com/v2/login/user`, headers `x-gssv-client: XboxComBrowser`, `Content-Type: application/json`, body `{"token":"<gssv XSTS token>","offeringId":"<offering>"}` → `gsToken`, `durationInSeconds`, `market`, `offeringSettings.allowRegionSelection`, `offeringSettings.regions[]` (`name`, `baseUri`, `networkTestHostname`, `isDefault`, `fallbackPriority`, `systemUpdateGroups`).
   - Offerings: `xgpuweb` (Game Pass cloud), then `xgpuwebf2p` (free, ad-supported) if the first fails, and `xhome` (consoles). A 4xx on `xgpuweb` usually means no plan with cloud gaming or an unsupported country; say so in the UI.
7. **Console transfer token** (needed at `ReadyToConnect`, section 4.4): refresh the Microsoft token with `scope=service::http://Passport.NET/purpose::PURPOSE_XBOX_CLOUD_CONSOLE_TRANSFER_TOKEN`. CloudNow uses the `login.microsoftonline.com/consumers` token endpoint. xal-node uses `POST https://login.live.com/oauth20_token.srf` (form `client_id`, `scope`, `grant_type=refresh_token`, `refresh_token`) and calls the result `lpt`. Try microsoftonline first; on 400, try login.live.com. Log which one worked (no values).

Keep only the Microsoft refresh token, its expiry, the gamertag and the chosen regions, in `~/Library/Application Support/Nokcandu/Streams/xbox.json`, created owner-only (0600) from the start, exactly like `playstation.json`. Every other token lives in memory only.

### 4.2 Titles (cloud)

- **Playable titles:** `GET <region baseUri>/v2/titles` with `Authorization: Bearer <gsToken>` → `results[]` with `titleId`, `details.productId`, `details.supportedInputTypes` (and more). **Recently played:** `GET <region baseUri>/v2/titles/mru?mr=25`.
- **Names and artwork:** `POST https://catalog.gamepass.com/v3/products?market=<market>&language=<locale>&hydration=RemoteHighSapphire0`, headers `ms-cv: 0.0`, `calling-app-name: Xbox Cloud Gaming Web`, `calling-app-version: 29.19.17`, body `{"Products":["<productId>",…]}` (at most 20 per request) → `Products{…}` with titles and image URLs. Greenlight sends the gsToken as Bearer; CloudNow resolves metadata without credentials. Try without first, then with.
- **Queue estimate** while waiting: `GET <base>/v1/waittime/<titleId>` → `estimatedTotalWaitTimeInSeconds`, `estimatedAllocationTimeInSeconds`.
- Cache titles and artwork in `Streams/xbox-titles.json` plus at most 300 artwork files (reuse `StreamIcons` / `StreamIconStore` sizing). Prune by last use.

### 4.3 Consoles (xHome)

- `GET <xhome region baseUri>/v6/servers/home` with the xhome gsToken → `results[]` (`deviceName`, `serverId`, `powerState`, `consoleType`, `playPath`, …).
- Optional **wake**: `POST https://xccs.xboxlive.com/commands`, headers `x-xbl-contract-version: 4`, `skillplatform: RemoteManagement`, `Authorization: XBL3.0 x=<uhs>;<xboxlive.com token>`, body `{"destination":"Xbox","type":"Power","command":"WakeUp","sessionId":"<uuid>","sourceId":"com.microsoft.smartglass","parameters":[],"linkedXboxId":"<serverId>"}`. The device list is `GET https://xccs.xboxlive.com/lists/devices?queryCurrentDevice=false&includeStorageDevices=true` (from the xbox-webapi library, MIT).
- On the console the user needs Settings › Devices & connections › Remote features › **Enable remote features** on, and power mode **Sleep** to wake it remotely. Say this in the UI.

### 4.4 Session lifecycle

Every session REST call goes to the session's base URL: the region `baseUri` at first, then **`transferUri` from `/state` whenever one is given** (replace the base for all later calls). Headers on every call:

```
Authorization: Bearer <gsToken>
Content-Type: application/json; charset=utf-8
Accept: application/json
MS-CV: <correlation vector, see below>
x-xbl-market: <market from the streaming token>
X-GSSV-Routing: AFD
User-Agent: Mozilla/5.0 (Macintosh; Intel Mac OS X 10_15_7) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/148.0.0.0 Safari/537.36
```

Add **`X-MS-Device-Info`** on `/play` (it decides the stream quality):

```json
{"appInfo":{"env":{"clientAppId":"www.xbox.com","clientAppType":"browser","clientAppVersion":"29.19.17","clientSdkVersion":"10.6.57","httpEnvironment":"prod","sdkInstallId":"<install id>"}},
 "dev":{"displayInfo":{"dimensions":{"widthInPixels":<w>,"heightInPixels":<h>},"pixelDensity":{"dpiX":1,"dpiY":1}},
        "browser":{"browserName":"chrome","browserVersion":"148.0.0.0"},
        "hw":{"make":"Apple","model":"unknown","platformType":"desktop","sdkType":"web"},
        "os":{"name":"macOS","ver":"10.15.7","platform":"desktop"}}}
```

`<w>×<h>` is the display the stream window is on, in pixels. `<install id>` is a UUID made once and kept in `xbox.json`. The correlation vector is a random 22-character base64url base, then `<base>.<n>` with `n` counting up per request. Greenlight sends `0`; both work.

1. **Create.** `POST <base>/v5/sessions/cloud/play` (consoles: `/v5/sessions/home/play`):
   ```json
   {"clientSessionId":"<22 lowercase hex>","titleId":"<titleId or empty for home>","systemUpdateGroup":"","serverId":"<console serverId, or empty for cloud>","fallbackRegionNames":[],
    "settings":{"nanoVersion":"V3;WebrtcTransport.dll","enableOptionalDataCollection":false,"enableTextToSpeech":false,"highContrast":0,"locale":"<en-US style>","useIceConnection":false,"timezoneOffsetMinutes":<minutes east of UTC>,"sdkType":"web","osName":"macOS"}}
   ```
   → `sessionPath` (like `v5/sessions/cloud/<sessionId>`), `state`.
2. **Poll** `GET <base>/<sessionPath>/state` → `state`, optional `transferUri`, `estimatedTotalWaitTimeInSeconds`, `errorDetails{code,message}`. Poll every 1 s while `Provisioning` and every 5 s while `WaitingForResources`, capped at 15 minutes overall.
   - `WaitingForResources`: in the queue. Show the estimate (from the response, or `/v1/waittime/<titleId>`) in the stream window's stage line.
   - `ReadyToConnect`: `POST <base>/<sessionPath>/connect` `{"userToken":"<console transfer token>"}` once, then keep polling.
   - `Provisioned`: go on.
   - `Failed`: end with `errorDetails` explained (map known codes to plain words; show the code too).
3. **Configuration.** `GET <base>/<sessionPath>/configuration` → `keepAlivePulseInSeconds`, `serverDetails{ipV4Address, ipV4Port, ipV6Address, ipV6Port, stunServerAddresses[]}` (use these as STUN servers), and `clientStreamingConfigOverrides` (a JSON **string**). Parse it into `inputConfiguration{useUnreliableInput, enableMouseInput, enableKeyboardInput, enableVibration, …}`, `audioConfiguration{enableMicrophone, …}` and `enableHEVC` if present. These are hints for the client. Nokcandu decides from them but doesn't need to send them anywhere.
4. **SDP.** `POST <base>/<sessionPath>/sdp`:
   ```json
   {"messageType":"offer","requestId":1,"sdp":"<offer>","configuration":{
     "chat":{"minVersion":1,"maxVersion":1},"chatStream":{"minVersion":1,"maxVersion":1},
     "control":{"minVersion":1,"maxVersion":3},
     "input":{"minVersion":1,"maxVersion":10},
     "reliableinput":{"minVersion":9,"maxVersion":10},"unreliableinput":{"minVersion":9,"maxVersion":10},"useUnreliableInput":true,
     "message":{"minVersion":1,"maxVersion":1},
     "chatConfiguration":{"bytesPerSample":2,"expectedClipDurationMs":20,"format":{"codec":"opus","container":"webm"},"numChannels":1,"sampleFrequencyHz":24000}}}
   ```
   Then `GET .../sdp` until it returns 200 with a body (204 means not yet; wait 500 ms; give up after 30 s). The body is `{"exchangeResponse": <string or object>}`; if it's a string, parse it as JSON. The answer: `status` (`"success"`), `sdpType` (`"answer"`), `sdp`, and the **chosen version** per channel: `chat`, `chatStream`, `control`, `input`, `reliableinput`, `unreliableinput`, `message`. Modern input is in use when both `reliableinput` and `unreliableinput` come back. Otherwise use legacy input at version `input`.
5. **ICE.** Gather local candidates fully (no trickle), then `POST .../ice` `{"candidates":[…]}` where each entry is a JSON-encoded string `{"candidate":"a=candidate:…","sdpMid":"0","sdpMLineIndex":0}`, ending with the string `"a=end-of-candidates"`. Greenlight sends the same entries as objects instead of strings; try strings first and log if the server refuses. Then `GET .../ice` (204 means retry after 500 ms) → `exchangeResponse` = array of `{candidate, sdpMid, sdpMLineIndex}`. Skip `a=end-of-candidates`.
   - **Teredo:** for a remote candidate whose address is Teredo (`2001:0000::/32`; *corrected in stage 2*: "starts with `2001:`" would also take ordinary `2001:db8::` and other 2001 addresses), also add two IPv4 host candidates derived from it. The IPv4 address is the last 32 bits XOR `0xFFFFFFFF`, and the port is bits 80–95 XOR `0xFFFF`. Add `<ipv4> 9002` and `<ipv4> <port>`, with `sdpMid "0"`, priority 1 (Greenlight `teredo.ts`; Better xCloud's `patchIceCandidates` does the same and adds an IPv6/IPv4 preference).
6. **Keepalive:** `POST .../keepalive` `{}` every `keepAlivePulseInSeconds` (do it off the stream threads).
7. **End:** `DELETE <base>/v5/sessions/<cloud|home>/<sessionId>` when the stream window closes or the stream ends. Do it in the background and don't block the UI.

### 4.5 The WebRTC offer

One peer connection, **BUNDLE**, rtcp-mux, DTLS (libdatachannel makes its own ECDSA certificate), ICE via libjuice with the STUN servers from `/configuration`. Media and channels go in **this order**: m=audio (mid 0), m=video (mid 1), m=application (mid 2). The data channels are created before the offer (in-band DCEP, not pre-negotiated).

- **Audio (mid 0), `sendrecv`.** Opus `111` at 48000/2, `fmtp minptime=10;useinbandfec=1;stereo=1`. `rtcp-fb 111 transport-cc`. extmap `transport-wide-cc` (`http://www.ietf.org/id/draft-holmer-rmcat-transport-wide-cc-extensions-01`). Send direction is the microphone (section 6.6).
- **Video (mid 1), `recvonly`.** H.264 in this order, each with `packetization-mode=1;level-asymmetry-allowed=1`:
  - `profile-level-id=4d0033` (Main; Greenlight's and Better xCloud's preferred "high quality" profile)
  - `640033` (High)
  - `42e01f`
  - `42001f`

  Each gets an RTX payload (`apt=`), and `rtcp-fb`: `goog-remb`, `transport-cc`, `ccm fir`, `nack`, `nack pli`. extmaps: `transport-wide-cc` (id 3), `http://www.webrtc.org/experiments/rtp-hdrext/abs-send-time` (id 2), `http://www.webrtc.org/experiments/rtp-hdrext/playout-delay` (id 6). **Only if `enableHEVC` is true** in the overrides and `VTIsHardwareDecodeSupported(kCMVideoCodecType_HEVC)`: put H.265 `profile-id=1` first. Use libdatachannel's C++ `Description::Video` / `addVideoCodec` / `RtpMap::addFeedback` / `addExtMap` / `addRtxCodec`. Log the offer's m-lines and codecs (never the full SDP: it carries ICE credentials and fingerprints).
- **Application (mid 2):** SCTP port 5000, `max-message-size 262144`.
- **Data channels** (label, subprotocol, reliability):

| Label | Protocol | Reliability | Use |
|---|---|---|---|
| `chat` | `chatV1` | ordered | chat (nothing needed for the microphone; see 6.6) |
| `control` | `controlV1` | ordered | resolution, authorization, controllers, keyframes |
| `message` | `messageV1` | ordered | handshake, settings, server messages |
| `input` | `1.0` | ordered | legacy input |
| `reliableinput` | `2.0` | ordered | modern input metadata, feedback |
| `unreliableinput` | `2.0` | **unordered, maxRetransmits 0** | modern input reports, acknowledgements |

### 4.6 Start-up order on the channels

1. **`control` opens:** send `{"message":"userRequestedResolutionUpdate","resolutionAlias":"<alias>"}`. The alias is one of `Auto`, `720`, `720HQ`, `1080`, `1080HQ`, `1440`, from the stream profile; Automatic sends `1440` and the service lowers it if the plan doesn't allow it. **This can also be sent mid-stream**, so the setting applies live.
2. **`message` opens:** send `{"type":"Handshake","version":"messageV1","id":"<uuid>","cv":"<cv>.1"}`.
3. **On `{"type":"HandshakeAck","version":"messageV1"}`:**
   - on `control`: `{"message":"authorizationRequest","accessKey":"4BDB3609-C1F1-4195-9B37-FEFF45DA8B8E"}` (a fixed public key the web client sends), then `{"message":"gamepadChanged","gamepadIndex":i,"wasAdded":true}` for each attached player slot `i` (0–3).
   - on `message`, each as `{"type":"Message","content":"<JSON string>","id":"<uuid>","target":"<path>","cv":""}`:
     - `/streaming/systemUi/configuration` `{"version":[0,2,0],"systemUis":[]}` (empty: the server draws its own dialogs and keyboard in the picture)
     - `/streaming/properties/clientappinstallidchanged` `{"clientAppInstallId":"<install id>"}`
     - `/streaming/characteristics/orientationchanged` `{"orientation":0}`
     - `/streaming/characteristics/touchinputenabledchanged` `{"touchInputEnabled":false}`
     - `/streaming/characteristics/clientdevicecapabilities` `{}`
     - `/streaming/characteristics/dimensionschanged` `{"horizontal":<mm>,"vertical":<mm>,"preferredWidth":<w>,"preferredHeight":<h>,"safeAreaLeft":0,"safeAreaTop":0,"safeAreaRight":<w>,"safeAreaBottom":<h>,"supportsCustomResolution":true}`. Here `<w>×<h>` is the resolution asked for (2560×1440 for `1440`; 1920×1080 for `1080`/`1080HQ`; 1280×720 for `720`/`720HQ`; the window's display for Auto), and `mm = pixels / 96 × 25.4` (CloudNow). Send it again when the window moves to another display.
   - on the input channel (`reliableinput` in modern mode, `input` in legacy): **client metadata**, then input reports may flow (6.4).
4. **Keyframes:** `{"message":"videoKeyframeRequested","ifrRequested":false}` on `control` whenever a frame can't be decoded. Also send RTCP PLI. Rate-limit to one per 100 ms.

**Incoming on `message`:** `TransactionStart` or `Message` with a `target`:
- `/streaming/sessionLifetimeManagement/serverInitiatedDisconnect`: reply `{"type":"TransactionComplete","content":"\"\"","id":"<same id>","cv":""}` and end the stream with "Microsoft ended the session" plus the content's reason if any.
- `/streaming/properties/titleinfo`: log the title ID.
- `/streaming/systemUi/messages/ShowMessageDialog`: only appears if systemUis is non-empty. Log it and reply `TransactionComplete` with `{"Result":0}`.
- Anything else: log the target only and ignore it.

### 4.7 Input encoding (all little-endian)

**Report flags (`uint16`):** Metadata `1`, Gamepad `2`, Pointer `4`, ClientMetadata `8`, ServerMetadata `16`, Mouse `32`, Keyboard `64`, Vibration `128`, Sensor `256`, UnreliableInputReport `512`, UnreliableInputAck `1024`.

**Legacy header** (version ≥ 8): `uint16 flags`, `uint32 sequence` (starts at 1, +1 per packet), `float64 timestamp ms` = 14 bytes. Version 7: `uint8 flags`. Below 7: no timestamp.

**Client metadata** (version ≥ 3): header with flags `8`, then `uint8 maxTouchPoints` (send 1).

**Gamepad section:** `uint8 count`, then per pad (23 bytes):
- `uint8 index`
- `uint16 buttons`: Nexus `1<<1`, Menu `1<<2`, View `1<<3`, A `1<<4`, B `1<<5`, X `1<<6`, Y `1<<7`, Up `1<<8`, Down `1<<9`, Left `1<<10`, Right `1<<11`, LB `1<<12`, RB `1<<13`, LS `1<<14`, RS `1<<15`
- `int16 LX, LY, RX, RY` (±32767, **Y up is positive**, as GameStream's)
- `uint16 LT, RT` (0–65535)
- `uint32 physicalPhysicality` (from version 2)
- `uint32 virtualPhysicality` (from version 2)

Physicality bits (set the ones that are currently pressed or moved): Up `1<<0`, Down `1`, Left `2`, Right `3`, Menu `4`, View `5`, LS `6`, RS `7`, LB `8`, RB `9`, Nexus `10`, Share `11`, A `12`, B `13`, X `14`, Y `15`, LT `16`, RT `17`, LX `18`, LY `19`, RX `20`, RY `21`. Virtual: 0.

**Mouse** (count, 18 bytes each): `int32 X, Y, WheelX, WheelY`, `uint8 buttons` (left 1, right 2, middle 4, back 8, forward 16), `uint8 relative`. The sources disagree on what `relative` means: Greenlight sends 0 for relative movement with the comment "0 = Relative", CloudNow sends 1 for relative. Make it a constant, start with Greenlight's 0, and log it. If mouse look doesn't move during testing, flip it.

**Keyboard** (count, 3 bytes each): `uint8 type` (2 = virtual key), `uint8 pressed`, `uint8 Windows VK code`.

**Section order in a packet:** metadata, gamepad, pointer, mouse, keyboard, each present only if its flag is set. Video metadata frames (flag `1`) are 28 bytes each: `uint32 serverDataKey` (the frame's RTP timestamp), `uint32 firstPacketArrival`, `frameSubmitted`, `frameDecoded`, `frameRendered`, `framePacketTime`, `frameDateNow`, all in ms. Send one per shown frame, batched up to 5, on the same channel as client metadata. Greenlight does this so the server can measure latency. It's optional: build it, but behind a constant.

**Modern unreliable report** (on `unreliableinput`, protocol version 9–10):
- header: `uint16 flags = 512`, `uint32 inputToken` (shares one sequence with the reliable channel's packets), `float64 timestamp ms`, `uint32 frameID` (from 1; +1 for each new state)
- `uint8 gamepadCount`, then per pad (37 bytes):
  - `uint8 index`
  - 16 `uint8` **transition counters**, in this order: DpadUp, DpadDown, DpadLeft, DpadRight, Menu, View, LeftThumb, RightThumb, LeftShoulder, RightShoulder, Nexus, Share, A, B, X, Y. Each counter goes up by 1 (wrapping) every time that button changes state, so a pressed button always has an odd count after starting from 0.
  - `uint16 LT`, `uint16 RT`, `int16 LX, LY, RX, RY`, `uint32 physical`, `uint32 virtual`
- then `uint8 pointerFrames` (0), keyboard section (`uint8 count` + 3 each), mouse section (`uint8 count` + 18 bytes each). *Corrected in stage 1*: this said mouse before keyboard; CloudNow's modern encoder (the only implementation of these versions) writes the keyboard first. The legacy order (mouse, then keyboard) is unchanged.
- version ≥ 10: `uint8 lockKeys` (0)
- `uint8 sensorCount` (0)

Send a new frame **the moment the state changes**. Resend the newest unacknowledged frame every 16 ms until the server acknowledges it. Keep at most 120 pending frames.

**Feedback from the server** (on `input`, `reliableinput` or `unreliableinput`; header flags `uint16` from version 8, `uint8` before):
- **ServerMetadata** `16`: `uint32 height`, `uint32 width` of the picture.
- **Vibration** `128`: `uint8 type` (0 = four-motor), `uint8 gamepadIndex`, `uint8 left%`, `right%`, `leftTrigger%`, `rightTrigger%` (each 0–100), `uint16 durationMs`, `uint16 delayMs`, `uint8 repeat`.
- **UnreliableInputAck** `1024`: `uint32 frameID`. It acknowledges that frame and every earlier one; the time from send to ack is the **input round trip**, so show it in the statistics.

---

## 5. Media: what Nokcandu's receive path must do

All in C/C++ inside the new target, called on libdatachannel's receive thread. Nothing waits on the main thread.

### 5.1 Raw RTP in

Add the video and audio tracks **without** libdatachannel's depacketizers. Take every SRTP packet (RTP and RTCP) in a media handler set on the **peer connection** (`PeerConnection::setMediaHandler`), on libdatachannel's receive thread, before any track sees it; the tracks have no handlers. Learn the payload types, RTX payload types (`apt`) and extmap IDs from the **answer** (SSRCs from the packets, since the answer may not list them).

*Corrected in stage 1:* the first plan chained `RtcpReceivingSession` on each track and read RTP from the track's message callback. That doesn't work for the receive-only video track: with a handler on it, RTCP sent through the track is typed as media and refused for the direction, so NACKs and PLIs couldn't go out; and `RtcpReceivingSession` only sends receiver reports after a sender report arrives. Nokcandu sends its own receiver reports (RFC 3550, every second, with LSR/DLSR from the server's sender reports) and no REMB (TWCC is what the server uses). The connection-level handler also sees RTX on SSRCs the answer doesn't name. RTCP goes out through the video track with no handler, so libdatachannel encrypts it as SRTCP.

### 5.2 Video

- **Reorder buffer**, keyed by 16-bit sequence with wrap-aware comparisons (serial-number arithmetic). Hold out-of-order packets for at most **max(3 ms, 0.5 × smoothed RTT)**, never longer than 15 ms. Past that, a gap is a loss (counted in "packets lost", even if NACK recovers it later).
- **Frame wait budget** (*made exact in stage 1*; the first plan left it open): an incomplete frame waits for its missing packets for the hold above plus 2.6 × smoothed RTT (two NACK rounds), between 20 and 250 ms, counted from when the gap was seen. The smoothed RTT comes from NACK answers (first NACK to RTX arrival), or the input round trip given with `nk_xb_set_rtt_hint` until one is measured (30 ms before either).
- **RTX:** packets on the RTX payload type carry the original sequence in their first 2 payload bytes. Unwrap them into the original stream.
- **NACK** (RFC 4585 generic NACK, PT 205 FMT 1): request missing sequences as soon as a gap is seen. Re-request after 1.5 × RTT, at most 3 times per packet. Send it as raw RTCP through the track (`Track::send` encrypts RTCP as SRTCP).
- **TWCC feedback** (draft-holmer transport-wide-cc-01; RTCP PT 205 FMT 15): record the transport-wide sequence and arrival time of every packet with the extension (video and audio). Send feedback every **50 ms** (and right away after 50 new packets), at most 400 statuses and about 900 bytes per packet so it fits any path's MTU. Packet status chunks are run-length or 2-bit vectors; receive deltas are in 250 µs units. libwebrtc's `transport_feedback.cc` documents the exact format (only the documentation; write it fresh). **This is what decides the bitrate Microsoft sends.**
- **Frame assembly:** a frame is every packet with one RTP timestamp, ending at the marker bit. H.264: single NAL (1–23), STAP-A (24), FU-A (28; start/end bits). HEVC: single, AP (48), FU (49). Output Annex B (`00 00 00 01` start codes).
- **A frame is complete** when its sequence range from first to marker has no holes. **Hand a complete frame to the decoder at once**: build `DECODE_UNIT`/`LENTRY`s exactly as `PlayStationSession.video` does, with parameter sets as their own entries, through `connection.video.submit`.
- **An incomplete frame past its wait budget:** drop it and every frame until the next IDR, then request a keyframe (control `videoKeyframeRequested` plus PLI, at most every 100 ms). Count it in the statistics as "frames lost".
- If `submit` returns `DR_NEED_IDR`, request a keyframe the same way.
- **No jitter buffer for display timing.** The renderer's existing pacing setting (Lowest latency by default) decides when to draw.

### 5.3 Audio

Opus RTP on PT 111. Reorder within 2 packets, drop anything later, and pass each payload to `connection.audio.play` after `connection.audio.setup` with 48 kHz stereo (as `PlayStationSession.audioFormat` does). Loss: let Opus conceal it, as Sunshine and PS streams already do.

### 5.4 Statistics

Feed the existing stream statistics (`StreamTelemetry`): bitrate received, packets lost and recovered (NACK), frames lost, keyframe requests, RTT (RTCP RR/SR round trip if the server sends SR; otherwise the input round trip), input round trip, decode and display time (already measured). Show the codec and resolution the server delivers ("1440p H.264 delivered, 1440 asked").

### 5.5 Threads and timing

The receive path must never block: no locks shared with the main thread, a fixed-size packet pool (no allocation per packet in steady state), and timers on one dedicated high-priority thread (NACK, TWCC and pending-frame deadlines) using `mach_absolute_time`.

### 5.6 Quality settings

The service decides codec, bitrate and frame rate (60 fps). Nokcandu only asks for a resolution alias. Show bitrate, frame rate and codec in the profile editor as **greyed** settings with the info "Set by Microsoft for Xbox streams; the statistics show what arrives". HDR: greyed ("Xbox Cloud Gaming sends SDR").

### 5.7 What the server draws

With `systemUis: []` the server draws its own guide, dialogs and on-screen keyboard into the picture, so they work with the controller. Keyboard text entry from the Mac keyboard also works if the title takes keyboard input.

---

## 6. Nokcandu changes, file by file

### 6.1 New SwiftPM target `NokcanduWebRTC`

- `Sources/NokcanduWebRTC/`
  - `libdatachannel/` (`src/`, `include/rtc/`; drop the websocket, examples and tests)
  - `libjuice/`, `usrsctp/` (`usrsctplib/`), `libsrtp/`, `plog/` (headers only), each with its licence
  - `nk/nk_xbox.cpp` (the wrapper and the receive path of section 5)
  - `include/NokcanduWebRTC.h` (the **only** header Swift sees; C API `nk_xb_*`)
  - `NOKCANDU-CHANGES.md` in the same format as the Remote Play one
- `Package.swift`: a C++17 target (`cxxLanguageStandard: .cxx17` on the package) depending on `NokcanduMbedTLS` and `NokcanduOpus` (for the microphone encoder). Defines:
  - libdatachannel: `RTC_ENABLE_MEDIA=1`, `RTC_ENABLE_WEBSOCKET=0`, `RTC_STATIC`, `USE_MBEDTLS=1`, `USE_NICE=0`, `JUICE_STATIC`
  - usrsctp: `__Userspace__`, `SCTP_SIMPLE_ALLOCATOR`, `SCTP_PROCESS_LEVEL_LOCKS`, `__APPLE_USE_RFC_2292`, `HAVE_SA_LEN`, `HAVE_SCONN_LEN`, `SCTP_USE_MBEDTLS_SHA1`
  - libsrtp: `MBEDTLS`, `HAVE_CONFIG_H` with a hand-written `config.h` (as Remote Play's `config.h` is)
  - `-w` as the other vendored targets do, and `-fno-modules` (*found in stage 1*: the Xcode build system turns Clang modules on for C targets, and usrsctp's own `struct inpcb` then clashes with the Darwin module's `netinet/in_pcb.h`)

  Read each library's CMakeLists for the full source list.
- **Mbed TLS:** turn on `MBEDTLS_SSL_DTLS_SRTP` in `Sources/NokcanduMbedTLS/include/mbedtls/mbedtls_config.h` (it's commented out). It only adds features; run every existing test (Sunshine pairing, PSN, Remote Play crypto self-tests) to confirm nothing changed.
- **The C API** (callbacks get a `void *ctx`):
  - `nk_xb_session *nk_xb_create(const nk_xb_config *, const nk_xb_callbacks *, void *ctx)`. Config: STUN URLs, offer HEVC (bool), the address ICE binds to (NULL for every interface; the loopback test uses 127.0.0.1, since the Linux VM has no other interface). The log callback is with the other callbacks.
  - `char *nk_xb_offer(nk_xb_session *)` returns the SDP after the channels and tracks are set up. Free it with `nk_xb_free_string`.
  - `int nk_xb_set_answer(nk_xb_session *, const char *sdp)`, `char *nk_xb_local_candidates_json(nk_xb_session *, int timeout_ms)` (waits for gathering to finish), `int nk_xb_add_remote_candidate(nk_xb_session *, const char *candidate, const char *mid)`
  - `int nk_xb_send(nk_xb_session *, nk_xb_channel, const void *, size_t, bool binary)`
  - `void nk_xb_request_keyframe(nk_xb_session *)` (PLI **and** the control channel's `videoKeyframeRequested`, both from the library, at most every 100 ms; *corrected in stage 1*: the first plan had Swift send the control message, but the library already has the channel and the rate limit). It never waits on the receive path's lock: the decoder's own thread can call it while the receive thread is inside the decoder.
  - `void nk_xb_set_rtt_hint(nk_xb_session *, double ms)`: the input round trip, used for the NACK timing until NACK answers give a measurement.
  - `int nk_xb_send_microphone(nk_xb_session *, const int16_t *pcm48kStereo, int frames)` (encodes Opus and packetizes)
  - `void nk_xb_stats_get(nk_xb_session *, nk_xb_stats *)` (named `_get` because C can't have a function and a type both called `nk_xb_stats`; a copy the timer thread refreshes, so the main thread never waits on the receive path), `void nk_xb_close(nk_xb_session *)` (blocks until its threads stop; safe to call twice), `void nk_xb_free(nk_xb_session *)`, `uint64_t nk_xb_now_us(void)` (the clock `first_packet_us` is on) and `const char *nk_xb_library_version(void)`.
  - Callbacks: `state(int)`, `channel_open(nk_xb_channel)`, `channel_message(nk_xb_channel, const void*, size_t, bool binary)`, `video_frame(const uint8_t *annexB, size_t, uint32_t rtpTimestamp, bool idr, bool hevc, uint64_t firstPacketUs)` returning whether the decoder took it, `audio_packet(const uint8_t*, size_t)`, `log(const char*)`
- **Self-tests** callable from Swift tests, like `nk_ps_selftest_*`:
  - `nk_xb_selftest_loopback()`: an `nk_xb` session and a fake server on 127.0.0.1. The fake server is built on libdatachannel directly (the `nk_xb` API only makes offers): it answers, echoes on the six channels, sends synthetic H.264 frames with 5% loss, reordering and duplicates across the sequence wrap, RTX for NACKed packets (5% of those lost too), key frames on PLI, and Opus audio. Check every frame is delivered byte-identical or reported lost, NACKs, TWCC feedback and receiver reports are sent, channel messages round-trip with the right subprotocols, audio arrives in order and the microphone arrives at the server.
  - `nk_xb_selftest_depacketize()`: fixed byte fixtures for STAP-A, FU-A, AP and FU, including sequence wrap at 65535.

### 6.2 Core models (`Sources/NokcanduStreams/Core/XboxStreams.swift`)

- `StreamHost.xbox: XboxHost?` (optional, decode-compatible): `kind` (`.cloud` or `.console(serverId: String, consoleType: String)`), `offering` (`xgpuweb`/`xgpuwebf2p`/`xhome`), `regionName: String?` (nil = Microsoft's default). `isPaired` is true when signed in.
- `StreamProfile.xboxTitle: XboxTitleRef?` (`titleId`, `productId`, `name`) and `StreamProfile.Video.xboxResolution: XboxResolution?` (`auto`, `p720`, `p720HQ`, `p1080`, `p1080HQ`, `p1440`; nil = auto).
- `XboxAccountStore` (owner-only `xbox.json`), `XboxAuth` (sections 4.1 and 4.7; injectable `URLSession` for tests), `XboxSessionAPI` (4.4), `XboxCatalog` (4.2), `XboxConsoles` (4.3).
- `XboxInputCodec` (pure, with `Data` builders for every packet in 4.7 and a feedback decoder) and `XboxSignaling` (the SDP-configuration JSON, answer parsing, candidate encoding, Teredo).
- Errors as `NokError` with plain explanations, each followed by the HTTP status and service code.

### 6.3 The session (`Sources/NokcanduStreams/App/XboxSession.swift`)

- `StreamConnection.start` gains `if host.isXbox { try startXbox(); return }`, alongside `startPlayStation`.
  - `startXbox` reports each stage ("Signing in…", "Asking Microsoft for a server…", "In the queue: about N min", "Connecting…") through `report`.
  - It runs 4.4 steps 1–3, then `XboxSession.start`: create the `nk_xb` session, offer, SDP exchange, ICE exchange, the channel start-up of 4.6, then keepalive.
  - On end it calls `DELETE`.
- `XboxSession` holds the channel state machine and the input sender (6.4). It hands video and audio to `connection.video` and `connection.audio`, rumble to `connection.delegate?.streamRumble` and `streamTriggerRumble`, and statistics to the telemetry.
- `StreamWindow` stage text, errors and Copy Log work as for PlayStation.

### 6.4 Controllers: profiles fully working

`StreamGamepads` gets `weak var xbox: XboxSession?`, the way it has `playstation`. When it's set, `send(_ n:)` calls `sendXbox(n)` instead of `LiSendMultiControllerEvent`.

- **Players and indices:** player 1 (the profile's controller) is index 0. Other players follow the existing co-op design (`settings.multipleControllers` / `othersAsPlayers`, player numbers from the Controllers panel, other players as themselves or with their own profiles) and get indices 1–3; at most 4. Send `gamepadChanged` added/removed on `control` when a player's controller connects or disconnects, and when the session starts (after `HandshakeAck`). Unlike PlayStation (one DualSense), **don't merge players**: Xbox has real per-player slots, so local co-op works in games that support it.
- **Mapping** from Nokcandu's `Pad` (GameStream flags, already the output of the profile engine) to Xbox:
  - A/B/X/Y and LB/RB map directly (profile A/B swap is already applied upstream)
  - Back → View, Start → Menu, Guide (`SPECIAL_FLAG`) → Nexus, `MISC_FLAG` → Share, LS/RS clicks and the D-pad map directly
  - Paddles and touchpad click: none in the protocol. Profiles map them to anything else, and the editor already shows that.
  - Sticks map directly (both use y-up); triggers `UInt8 × 257`
  - Physicality from the values
- **Everything the profile engine does keeps working unchanged**, because it happens before `Pad`: layers, gyro → stick (and gyro → mouse in mouse-and-keyboard titles), Steam Controller trackpads as sticks or mouse, macros, sequences, radial menus, turbo, tap/hold, triggers with Pull as a Trigger. Keyboard and mouse outputs of a profile go to the keyboard/mouse path (below).
- **Sending:**
  - Modern mode: a frame on every change, sent at once; resend the newest unacknowledged frame every 16 ms.
  - Legacy mode: a report on every change, plus the same report again every 50 ms while anything is held (Greenlight resends at most every 33 ms; servers expect regular reports on the legacy channel).
  - Never smooth or batch.
- **Rumble:** vibration reports → `streamRumble(controller: index, low: left% × 655, high: right% × 655)` and `streamTriggerRumble(controller: index, left:, right:)`, delayed by `delayMs` and stopped after `durationMs` (repeat `repeat` times). Use one timer source per player. The existing paths apply the profile's game-rumble strength and play on every controller Nokcandu can rumble, including Steam Controller pads and Xbox trigger motors.
- **Motion and touchpad:** not in the protocol. Profiles turn them into stick, mouse or buttons. The editor's notes already say what's used.
- **Keyboard and mouse:** route through a small `StreamInputSink` protocol in `StreamWindow` and `StreamKeyboard`:
  - Replace the direct `LiSendKeyboardEvent`/`LiSendMouseMoveEvent`/`LiSendMouseButtonEvent`/`LiSendHighResScrollEvent` calls (StreamInput.swift ~742, StreamWindow.swift ~990–1038) with calls on the sink. The Moonlight sink keeps today's behaviour exactly.
  - The Xbox sink makes mouse and keyboard reports: Windows VK codes from `StreamKeys.windowsKey`, relative mouse, wheel in 120 units.
  - Send them only when the profile's Input settings send keyboard and mouse **and** the title supports it (`supportedInputTypes` contains mouse-and-keyboard, or the configuration overrides enable it). Otherwise the stream page notes "This game takes a controller only; keyboard and mouse in your profile still work as controller inputs if mapped so".
- **Tests:** byte-exact tests for 4.7 builders; transition counters (press, release, press-release within one sample counts 2); co-op slot assignment; rumble scheduling.

### 6.5 The UI

Copy the PlayStation views' structure and wording style.

- **Sidebar:** **Add Xbox…** next to Connect to Host… and Add PlayStation….
- **Add Xbox sheet:**
  1. **Sign in.** Show the code large and selectable, with **Copy Code** and **Open microsoft.com/link** (opens the default browser). Keep a spinner and "Waiting for you to sign in…" while polling, and show the code's expiry countdown. Cancel works at any time.
  2. **What to add:** "Xbox Cloud Gaming" (if a cloud offering worked; shows the plan, or "Free with ads" for `xgpuwebf2p`), and every console from 4.3 with its power state. Add creates the host or hosts.
  3. For the cloud host, open the **game picker** straight away.
- **Game picker** (sheet): search field, Recently played first, then the full list (alphabetical) with artwork. Unavailable titles are greyed with the reason. Choosing a game makes a stream profile named after it, with its artwork as the icon and the lowest-latency picture. **Add Game…** on the host page opens it again.
- **Host page:**
  - Cloud: gamertag, plan, region picker (when `allowRegionSelection`; "Automatic (Microsoft's choice)" default), **Sign Out**.
  - Console: name, power state, Wake Up, the console settings remote play needs.
  - Both: Remove, **Copy Log**, the Do Not Disturb and Steadier Wi-Fi suggestions (`StreamQuietNotice`, `StreamWiFiNotice`).
- **Profile editor** for Xbox:
  - **Game:** name and Change…
  - **Picture:**
    - Resolution: Automatic (1440p when your plan allows) / 720p (720) / 720p HQ (720HQ) / 1080p (1080) / 1080p HQ (1080HQ) / 1440p (1440). Applies **live** through `userRequestedResolutionUpdate` and shows as applied.
    - Renderer, V-sync, frame pacing, Use Lowest Latency: same as the other streams.
    - Greyed: frame rate, bitrate, codec, HDR, full colour, with the reasons from 5.6.
  - **Controller** (existing section, up to 4 players), **Sound**, **Microphone** (6.6), **Keyboard and mouse**.
- **Stream menu:** Xbox button (Nexus) shortcut ⌃⌥⇧H, the same shortcut as the PlayStation home button, and the microphone mute.

### 6.6 Microphone

- **How it's carried:** CloudNow sends the microphone as an ordinary audio track on the `sendrecv` audio m-line, with nothing on the `chat` channel (`attachMicrophone` adds a track before the offer). Better xCloud turns on `audioConfiguration.enableMicrophone` in the configuration overrides, which only switches Microsoft's web client's own microphone on. So Nokcandu sends Opus RTP on mid 0 from the start of the stream.
  - Encode with `NokcanduOpus`: mono, 24 kHz input (from `chatConfiguration`), 20 ms frames, `OPUS_APPLICATION_VOIP`, in-band FEC on, about 32 kbit/s.
  - RTP clock 48 kHz (RFC 7587), so the timestamp goes up by 960 per frame. SSRC random, PT 111, with the transport-wide sequence extension.
- **Capture:** reuse `PlayStationMicrophone`; generalise it to `StreamMicrophone` and keep PlayStation behaviour identical. That gives the Mac microphone or a USB DualSense's microphone, Apple voice processing, and the mute shortcut ⌃⌥⇧M (the DualSense mute button and light where present). Downmix and resample 48 kHz stereo to 24 kHz mono in the encoder wrapper.
- **When muted, send nothing** (no packets, not silence).
- **Not confirmed by anyone yet:** whether Microsoft's servers forward this to party chat and games. If testing shows no voice:
  1. renegotiate with `{"messageType":"offer","sdp":…,"configuration":{"isMediaStreamsChatRenegotiation":true}}` on `/sdp`, as Greenlight's `sendChatSdp` does, adding a second sendonly audio m-line for the microphone;
  2. if that fails too, show the microphone setting greyed with "Microsoft's servers didn't take the microphone in testing".

  Log which path worked.
- Profile default: microphone off (new options default to current behaviour). The setting says it can be used for party chat and game chat.

### 6.7 Waking, power and the console's own settings

Consoles: Wake Up (4.3) when it's asleep before streaming, waiting up to 45 s and polling `/v6/servers/home` for the power state, like PlayStation's wake loop. Clear messages for "Remote features off" and "console unavailable".

### 6.8 Settings that apply live vs at the next stream

- **Live:** resolution alias, dimensions (window moved to another display), controller profile (existing), rumble strength, microphone on/off and mute, keyboard and mouse on/off, renderer settings the other streams already apply live.
- **Next stream:** game, region, microphone device. Show them as pending, as today.

### 6.9 Logs and privacy

- Log lines for each REST step: method, path **template** (`/v5/sessions/cloud/<session>/state`), status and service code. Also log the state changes, the chosen channel versions, the input mode, codecs, the delivered resolution, NACK/TWCC/keyframe counts, Teredo use and the microphone path.
- **Never log:** tokens, codes, device codes, the SDP body, ICE candidates, gamertag, XUID, uhs, session IDs, or the install ID.
- Add to `ShareableLog`'s secret keys: `userToken`, `gsToken`, `GSToken`, `Token`, `lpt`, `uhs`, `xuid`, `xid`, `gtg`, `gamertag`, `device_code`, `user_code`, `accessKey`, `clientSessionId`. Add tests in `PSNSignInAndLogTests` style with realistic Xbox secrets that must not survive.
- The device code shown to the user is not logged.

### 6.10 Docs, credits and licences

- README: Features gains "Xbox Cloud Gaming and Xbox consoles" (no comparisons, no "free"). Credits list Greenlight, xbox-xcloud-player and xal-node (unknownskl), CloudNow (Owen Selles), Better xCloud (redphx), and libdatachannel, libjuice, usrsctp, libsrtp and plog with their licences. Add: "Not endorsed by Microsoft."
- The About window credits, matching the PlayStation ones.
- `docs/index.md`, `docs/engineering-learnings.md` (what was learned), and this file becomes the record (move the spec to a "Built" section as the PlayStation doc did).
- Release notes `release-notes/v0.17.0-beta.1.md`, VERSION `0.17.0-beta.1`.

---

## 7. Stages (each ends with build, all tests and a log check; commit after each)

1. **Library and loopback.** Vendor libdatachannel and its dependencies, the `NokcanduWebRTC` target, Mbed TLS DTLS-SRTP on, the `nk_xb` API, the section 5 receive path, `nk_xb_selftest_loopback` and `_depacketize`. Also an AddressSanitizer run in the Linux VM like the Remote Play library had. **Done when** every existing test still passes, the loopback test passes with loss and reordering, and the app size grows by under 5 MB.
2. **Sign-in and a first stream.** Account store, device code, tokens, Add Xbox sheet (sign-in part), offerings, regions, `/v2/titles`, create/poll/connect/configuration, SDP/ICE, channel start-up, video and audio into the pipeline, legacy and modern input from player 1, keyframes, statistics, DELETE at the end. **Gate (section 8).**
3. **Controllers in full and rumble.** Co-op slots, `gamepadChanged`, modern transition counters, legacy fallback, rumble with trigger motors, every profile feature checked in the editor test list.
4. **The game picker, host pages and profile editor**, live resolution changes, greyed settings.
5. **Keyboard and mouse** (the `StreamInputSink` refactor; the Moonlight path must behave byte-identically, so test that) **and the microphone.**
6. **Consoles (xHome):** list, wake, stream.
7. **Docs, credits, release notes, 0.17.0-beta.1.**

## 8. The stage 2 gate

A 10-minute stream from Xbox Cloud Gaming on an Apple silicon MacBook Air over 5 GHz Wi-Fi, with 1440p requested, must:

- deliver **at least 1080p and at least 15 Mbit/s** on average, with frames lost under 0.5%;
- show the input round trip in the statistics;
- feel no worse than a Sunshine stream for input.

If the bitrate stays near 5 Mbit/s, first check that TWCC feedback is being sent (statistics) and that the identity headers match section 4.4. **Only if it still fails**, swap in LiveKit's WebRTC behind the same `nk_xb` API, as section 2 describes, and record why in engineering-learnings.

## 9. Risks

- **Unofficial client:** Microsoft can change sign-in, the identity it rewards with 1440p, or the input protocol at any time. Keep every wire value in **one** Swift file (`XboxWire.swift`) so updating means editing one file, and log enough to see what changed. Better xCloud's FAQ reports that xCloud developers said they don't ban people for using third-party clients; still mention in the UI that it isn't endorsed by Microsoft.
- **Facts not yet confirmed by anyone:** the microphone path (6.6), the mouse `relative` value (4.7), whether candidates are sent as strings or objects (4.4 step 5), and whether HEVC is ever offered. Each has a stated fallback, and the log shows which path ran.
- **Testing needs a Microsoft account** with Game Pass Ultimate, Premium or Essential (or the free ad-supported tier for some titles), and an Xbox console for stage 6. Without them the beta ships with stages 1–5 verified only by tests and the loopback, as the PlayStation beta did, and says so in its notes.

## 10. Progress and verification

### Stage 1 (December 5, 2026): library and loopback

Built: `Sources/NokcanduWebRTC` (see its `NOKCANDU-CHANGES.md`), Mbed TLS with `MBEDTLS_SSL_DTLS_SRTP`, the `nk_xb` API, the section 5 receive path (`nk/nk_xb_core.hpp`), the session (`nk/nk_xbox.cpp`) and the self tests (`nk/nk_xbox_selftest.cpp`, run by `XboxWebRTCLibraryTests`).

Verified:
- On the Mac (`swift test`): depacketizing (H.264 single/STAP-A/FU-A and HEVC single/AP/FU across sequence wrap, reordering, duplicates, NACK and recovery, dropping to the next key frame after an unrecovered loss, joining mid-frame, NACK and TWCC packet formats) and the loopback (301 frames, 5% loss: 299 delivered byte-identical, 2 reported lost and recovered by a PLI key frame, 54 packets recovered by NACK/RTX, 30 TWCC feedback packets that parse, 6 receiver reports, audio in order, 25 microphone packets).
- On Linux (aarch64 VM, GCC 11): the same tests under AddressSanitizer and UndefinedBehaviorSanitizer: no errors, no leaks (`~/work/Makefile` in the VM builds the target's files as one library with the same definitions; not part of the repository).
- ThreadSanitizer was tried and isn't usable there: GCC 11's TSan doesn't intercept `pthread_cond_clockwait`, which libstdc++'s `condition_variable::wait_for` uses, so every lock re-taken after a timed wait looks unheld (hundreds of reports, mostly inside libstdc++'s `shared_ptr` and `std::future`, and "double lock" on mutexes that are correctly paired). The reports in Nokcandu's own code were all on state used only under the session's receive lock. Worth repeating with Clang's TSan.
- Every existing test still passes with `MBEDTLS_SSL_DTLS_SRTP` on (Sunshine pairing, PSN, Remote Play crypto): 1146 tests, 0 failures, and the UI check (M4 Mac, macOS 27.2, Xcode 27.2).
- Size: an arm64 binary that makes every `nk_xb` call (not the self tests), stripped, is 1.88 MB larger than an empty one; that includes the Mbed TLS (DTLS, certificates) and Opus encoder code it pulls in, much of which the app already has. The app itself doesn't call the library until stage 2, so its real growth is measured there.

### Stage 2 (December 5, 2026): sign-in and a first stream

Built:
- `NokcanduStreams/Core/XboxWire.swift` (every wire value), `XboxStreams.swift` (`XboxHost` on `StreamHost.xbox`, `XboxTitleRef` on `StreamProfile.xboxTitle`, `XboxResolution` on `StreamProfile.Video.xboxResolution`, all optional so old `streams.json` reads; `XboxAccount` in `Streams/xbox.json`, owner-only), `XboxAuth.swift` (device code, refresh, user token, XSTS, streaming tokens, transfer token; `XboxTokens` keeps tokens in memory and renews one at a time), `XboxSessionAPI.swift` (play, state with `transferUri`, connect, configuration, SDP, ICE with Teredo, keepalive, DELETE, titles and recently played), `XboxInputCodec.swift` (legacy and modern packets, transition counters, feedback).
- `NokcanduStreams/App/XboxSession.swift`: the channel start-up of 4.6, frames to `connection.video.submit` the moment they're complete, Opus to the sound player, player one's controller as Xbox pad 0 (modern frames sent on change and resent every 16 ms until acknowledged; legacy reports on change and every 50 ms while held), the input round trip from acknowledgements (also given to the receive path as its RTT hint), keepalive, statistics every 5 s in Streams.log, DELETE at the end. `StreamConnection.startXbox` (queue, transfer, configuration), `StreamGamepads.xbox`, the stream window's statistics (delivered resolution and codec against what was asked, input round trip, packets lost/recovered, frames lost, TWCC).
- UI (`XboxViews.swift`): **Add Xbox…** (sidebar and empty page): sign in with a code (Copy Code, Open microsoft.com/link, countdown, Cancel), then Xbox Cloud Gaming (Game Pass or free with ads), then a minimal game picker (Microsoft's title IDs, recently played first, search, or a typed ID). Host page: gamertag, plan, region (Microsoft's choice), Add Game…, Sign Out, Remove, Copy Log. Profile editor: Game, Picture (resolution alias; renderer, V-sync, pacing; what Microsoft sets, as a note), Controller, Sound.
- Logs: every REST call as method, path template and status (`XboxHTTP`); `ShareableLog` also takes out Xbox's JSON secrets (`gsToken`, `Token`, `uhs`, `gtg`, `xid`, `userToken`, `lpt`, …), `key=value` forms of them and `XBL3.0 x=…` authorizations.
- Size: the app's executable grew from 46.93 MB to 50.19 MB (+3.26 MB, unstripped, with the Swift side), under the 5 MB limit.
- Tests: `XboxStreamsTests` (models and old files, owner-only sign-in, the device code flow with `authorization_pending`/`slow_down`, declined codes, XSTS errors, streaming login and regions, session calls and headers with `transferUri`, configuration overrides, SDP answers as string or object, ICE bodies, Teredo against RFC 4380's example, legacy and modern packets byte for byte, transition counters, feedback, GameStream flags to Xbox buttons, Xbox secrets in logs).

Left for later stages, as planned: other players and `gamepadChanged` for them, rumble (logged, not played), names and artwork (title IDs for now), the region picker, live resolution changes (the resolution applies at the next stream), greyed controls in place of the note, keyboard and mouse, the microphone, consoles.

### How to run the stage 2 gate

On a MacBook Air on 5 GHz Wi-Fi, with Do Not Disturb and the Steadier Wi-Fi helper on:
1. The dev watcher has installed the `xbox` branch's build as ~/Applications/Nokcandu.app (it still says 0.16.1; to go back, rebuild from `main`). Open Streams, **Add Xbox…** (bottom of the sidebar), Sign In with Microsoft, enter the code at microsoft.com/link, then **Add and Choose a Game…** and pick a game you can play in the cloud.
2. On the new profile: Resolution **1440p (1440)**, a controller profile if you like, Statistics **Detailed** (Window section).
3. Stream for **10 minutes** of real play (not a menu), then end the stream normally (⌃⌥⇧Q or close the window).
4. In Streams, the Xbox host's page: **Copy Log** (or keep `~/Library/Logs/Nokcandu/Streams.log`), and note how input felt compared with a Sunshine stream.

What to check in the log: `Xbox stats:` lines every 5 s (Mbit/s, delivered size and codec, packets lost/recovered, frames lost, TWCC on/off, input round trip), `Video stats` (fps, decode → screen), the channel versions and input mode, and how the session ended.

## 11. Terms of service review (December 5, 2026): why this is on hold

Stage 2 was tested on a MacBook Air. A free-with-ads game first failed with `HTTP 400, code NoEntitlement` (the game had to be claimed on xbox.com first); after claiming it, it streamed, but **the picture froze while ads played**. Microsoft's own client plays those ads; Nokcandu doesn't, so it was using the ad-supported service without its ads. The project requires the feature to stay fully within Microsoft's terms. This is what Microsoft's terms say (Microsoft Services Agreement, published July 30, 2025, effective September 30, 2025, read December 5, 2026). It's an engineer's reading, not legal advice.

- **§8.b, Software License.** You may not enable access to the Services by unauthorized third-party applications (item vii). You may not reverse engineer the software except where copyright law expressly allows it (item ii), and you may not circumvent technological protection measures (item i). Xbox Cloud Gaming and console streaming (xHome) run through Microsoft's servers, so a client Microsoft hasn't authorized is an unauthorized third-party application accessing the Services. That holds even though Nokcandu reimplements the protocol rather than copying Microsoft's code.
- **§3.a.vi, Code of Conduct.** You may not circumvent restrictions on access to, use of, or availability of the Services. Two parts of this design run into that: presenting Nokcandu as Microsoft's web client (`www.xbox.com`, version 29.19.17, the browser user agent, the web client's access key) so the service gives it 1440p, and streaming the ad-supported tier without its ads.
- **Enforcement (§4.b.iv).** Microsoft may limit features, stop providing Services, or close the Microsoft account. The risk falls on each user's account, and the project would be distributing a tool whose purpose is to break those terms.
- **What the borrowed projects say doesn't change this.** Better xCloud's FAQ reporting that xCloud developers don't ban third-party clients is hearsay, not a licence. Greenlight, xal-node and CloudNow being public isn't authorization either.

**Conclusion:** neither native route is within Microsoft's terms. That covers cloud games (Game Pass and free with ads) and a user's own console, since console streaming uses the same servers and the same restricted access.

**What is within the terms:** Microsoft's own web client. Cloud gaming runs at xbox.com/play in Edge, Chrome or Safari (mouse and keyboard only in Edge or Chrome on a Mac), and console remote play runs at xbox.com/play/consoles. Nokcandu could open those in the user's browser. It can't take over or feed that stream the way it does for Sunshine and PlayStation, so controller profiles reach it only as keyboard and mouse, or through a controller the browser sees directly. The other legitimate route to a native client is Microsoft's permission (an agreement like those it makes with TV and device partners).

**State:** stage 1 (`3959ede`) and stage 2 are committed on the local `xbox` branch only. Nothing is pushed, tagged or released. `main` is untouched.

