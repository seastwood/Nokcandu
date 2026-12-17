# Controller capability and validation matrix

November 18: opt-in absolute pad regions, recorded/drawn gestures, trigger modes, alternate menus and
local DSU motion are implemented. See [setup, scope, migration and verification limits](advanced-controller-remapping.md).

November 17 ownership update: Controls → Controller Settings now offers exclusive **Steam Controller**
access, on by default when no preference is saved. The direct reader requests IOHID seizure for original
and 2026 Steam Controllers across its supported transports, stays alive while Nokcandu runs (including with
mappings off), reports refused access, and releases/restores on quit or opt-out. Native Steam exit retries
paused capture. Hardware coexistence/shutdown acceptance remains pending. Other controller paths remain
shared; this supersedes earlier blanket statements that no device-seizure path exists, without certifying
universal suppression or native virtual-controller output. [Implementation, checks and Undo](investigations/controller-ownership-and-picture-2026-11-17.md).

The 2026 picture now reserves non-overlapping callout lanes, mirrors ABXY/D-pad positions, leans the pad
surfaces inward and places gyro below the body. **Pad angle** is available in every Steam pad behavior,
including circular scrolling and Existing mappings; its left-pad default is 0° and explicit values survive.

Original receiver follow-up: empty-slot discovery now uses a single serial background probe instead of
blocking the main thread with repeated HID timeouts while the remote is off. Mode/identity/lease checks
still gate capture and input; stale results are cancelled on stop. Concurrency regressions pass. The user
installed the candidate and confirmed the reported no-controller streaming freeze is fixed. See the
[stream investigation](investigations/stream-stalls-and-statistics-2026-11-17.md#follow-up-activity-protection-did-not-stop-the-freezes).

November 17, 2026 follow-up: [receiver stalls and report-rate audit](investigations/controller-receiver-stalls-and-rates-2026-11-17.md).
The original receiver now retains verified capture through short input gaps while releasing stale holds;
repeated missing feature replies alone no longer interrupt live input. Physical improvement is pending.
Opt-in diagnostics show per-reader arrival rates and gaps, with raw reports distinguished from changed-value
callbacks. This does not certify a controller's maximum hardware polling rate. Later findings below supersede
the initial November 10 matrix where noted.

November 10, 2026. A channel exposed by an API is not verified game support. Update a row only with observed hardware/connection and target evidence. Source research and architecture are in the [investigation](investigations/controller-overhaul-2026-11-10.md).

| Device | Connection | Current path / evidence | Remaining verification |
| --- | --- | --- | --- |
| Original Steam Controller (2015) | Micro-USB | No dedicated protocol reader added; generic HID recognition is insufficient for its full feature set | Physical discovery, report format/lizard/Steam mode, both trackpads, rear grips, stick/triggers and motion; Steam and streaming comparison |
| Original Steam Controller (2015) | Original wireless receiver | Receiver-off 28DE:1142 inventory verified; research-only vendor HID bridge exposes four slots to Windows, not shipped | Controller-on Windows Steam discovery/feature transfers, reports, both pads/grips/motion and ownership |
| Original Steam Controller (2015) | Bluetooth on supported firmware | Not tested; availability firmware-dependent | Firmware/configuration and report channels, Steam mode transition |
| Nintendo Switch Pro Controller | Session connection not independently identified | GUI GameController probe observed vendor “Pro Controller”, extended gamepad and motion object, continuous motion callbacks while Steam/Nokcandu ran | Confirm exact model/transport; nonzero stick/gyro values, transformed output, duplicates, capture and target acceptance |
| Nintendo Switch 2 Pro | USB / Bluetooth separately | No physical test; existing adapters preserved | OS exposure, capabilities, reports and known-good-controller regression |
| 8BitDo models, including Ultimate 2C | Each supported USB/receiver/Bluetooth and device mode separately | No physical test; generic HID/GameController paths only where exposed | Exact model/VID/PID/mode, layout/triggers/motion, duplicates and Steam coexistence. Firmware toolkit is model-specific context, not a support guarantee |
| Xbox | USB / receiver / Bluetooth separately | Existing adapters preserved; no new connection certification | Model-specific visibility, trigger/axis and disconnect regressions |
| PlayStation | USB / Bluetooth separately | Existing adapters/touch/tilt paths retained; engine policies tested, hardware not tested | Touch/click/motion, output/Steam and disconnect regressions |
| Compatible AirPods/headphones | Documented macOS headphone motion API | Experimental capability-gated profile source through Add Device; existing profiles opted out; math/storage tested | Exact model, permission, nonzero yaw/pitch, recenter, simultaneous controller and uninterrupted audio |

## Output boundaries

| Output / target | Status |
| --- | --- |
| macOS generated keyboard/mouse | Event construction and source/cleanup tests passed. Native isolated test window received ordinary UI clicks/key events; actual controller-generated receipt remains a user test |
| Wine controller route | Existing SDL/Xbox-style profile output, new value-routing policies tested in C. Not a newly created virtual device or guaranteed original-device identity |
| Fixed-anchor mapped mouse to native app | Implemented opt-in process routing; target acceptance pending |
| Fixed-anchor mapped mouse to Wine game | Implemented; Overwatch/BF1942 before/after acceptance pending |
| Fixed-anchor mapped mouse to Moonlight/VoidLink/other streaming client | Selectable direct target; actual acceptance and duplicate-input checks pending |
| macOS physical-device suppression / physical mouse seizure | Steam Controller direct-reader exclusive HID access implemented November 17. DualShock 4, DualSense, Xbox Wireless (Bluetooth, firmware 5+) and Switch Pro taken over while a Mac app has a mappings-only or emulated-controller profile (November 26, `ControllerTakeover`; physical acceptance pending). Physical mouse seizure is unavailable |
| New Xbox-/DS4-/Nintendo-like virtual controller | No backend. Tested November 13, 2026 (macOS 27.2): CoreHID `HIDVirtualDevice(properties:)` returns nil without the `com.apple.developer.hid.virtual.device` entitlement, and an ad-hoc/self-signed binary claiming it is killed at launch (exit 137, restricted entitlement without a provisioning profile). `IOHIDUserDevice` isn't in the public SDK. A system-wide virtual controller needs an Apple-issued profile (paid Developer Program, Developer ID signing); inside Wine, the presented controller is Nokcandu's own and could carry another identity without it |

The virtual-device candidate matrix remains **not run** for native monitor/game, Nokcandu Wine title and external streaming client. CoreHID SDK presence on newer macOS, or a logical layout preset, does not satisfy the target-recognition gate. No unsupported identity is offered in the UI. No controller firmware, pairing, Steam device ownership or system entitlements were modified.

## Repeatable observation

Use Controls → Controller Settings → Controller diagnostics for receipt age, readers, focus/profile/capture and Steam presence. Keep connection/model and test conditions with each result. The temporary `Tools/controller-probe` sources observe callbacks without injecting events or changing sensor activation; command-line execution observed no devices while the GUI context did, so do not treat CLI absence as incompatible hardware. The later GUI engine probe emitted no mouse output while idle; the user was unable to rotate the controller for an active check. No real-game compatibility conclusion follows from these idle observations.


November 10 native-routing update: the installed shared Steam Wine environment and
its actual Windows panel now enumerate the connected Pro Controller as native
Nintendo 057e:2009 through DirectInput. The shared SDL lookup recursion and routing
precedence/registry defects are fixed. An isolated SDL/Xbox comparison also sees
XInput slot 0. This supersedes earlier enumeration-pending notes for this specific
Pro Controller/engine observation; button, motion, game and other transport
certification remain pending. Original Steam Controller vendor/keyboard interfaces
still lack verified Windows enumeration. [Controlled evidence](investigations/signing-routing-sidebar-drives-2026-11-10.md#real-installed-prefix-acceptance-result).

## USB Pro descriptor acceptance (November 10 follow-up)

An exact USB 057e:2009 descriptor was independently inspected. Its full-state
counter/battery bytes were mislabeled as buttons, explaining stable host fields
versus hundreds of generic Windows button transitions. The shared Wine 11.0 r1
correction preserves raw packets and exposes the actual 18 buttons (reserved
bits constant) plus packed 12-bit sticks. It has bounded native DirectInput idle
acceptance and migration/Undo tests; physical button/stick calibration, Steam
protocol use, WGI, games and Bluetooth remain unverified. This supersedes only
those earlier generic connection/idle-decoding gaps, not gameplay acceptance.
[Evidence and current status](investigations/controller-field-tests-2026-11-10.md).

## Presenting a controller as another one (Windows games)

Added November 13, 2026. A controller profile's **Emulated controller** setting (`Profile.presentAs`, inherited like other profile settings) makes games see another controller, whatever controller is held. One choice applies everywhere Nokcandu can present it: Windows games, streams, and Mac apps (below). The compiled profile (`pad-map`) gets a `present <id>` line, which the mapping engine skips. Inside the environment's controller driver, `padmap.m` answers Wine's SDL lookups (`SDL_JoystickGetVendor`, `SDL_JoystickGetProduct`, `SDL_JoystickGetProductVersion`, `SDL_JoystickName`, `SDL_GameControllerName`) with that controller's IDs and name, for gamepads only (SDL type game controller; wheels and flight sticks keep theirs). Wine 11's `bus_sdl.c` reads exactly those when it creates the Windows device. It is read once, when Wine first asks, so a change applies from the next start; it is off with `pad-driver-off` or with all controller profiles off.

- **Xbox controller** (045E:02EA, "Xbox Wireless Controller"): available. Wine's SDL gamepad reports are already Xbox-shaped (`hid_device_add_gamepad`, Y axes flipped to match XUSB), so the identity and the reports agree. Verified in Wine 11 (OpenUA, temporary `present xbox`): both controllers appeared as 045e:02ea "Controller (Xbox One For Windows)", usage 1:5. The helper renames only for Xbox; DualShock 4 and Switch Pro IDs come only from Nokcandu's controller driver, so with Wine 10 or the stock module those controllers stay as they are instead of getting IDs their reports don't match. Wine 10 support for the DualShock 4 and Switch Pro isn't planned (decided November 13, 2026: Nokcandu has moved to Wine 11).
- **Routing**: with an identity for Windows games, a game set to "As itself" is given Wine's SDL route (`Controllers.effective` returns Xbox for it), because the imitation is built there; "Not at all" still wins.
- **Switch Pro Controller** (057E:2009): available, emulated by Nokcandu's controller driver (`Engine/controller-hid/controller-emulation.h`, wired in by `0004-controller-emulation.patch`). When `nokcandu_presented_controller` (exported by the helper) says 3 for an SDL game controller, the driver creates a raw HID device with the Pro's descriptor (the full-state variant from `pro-hid-descriptor.h`, so plain HID/DirectInput parsing sees buttons and sticks) instead of Wine's generic gamepad. It sends 64-byte 0x30 full-state reports about every 8–10 ms built from the controller's events (so profile remapping applies), and answers USB commands 0x80 01/02/03 (status with type Pro and an address, handshake, high speed) and subcommands: 0x02 device info (firmware 3.72, Pro), 0x10 SPI reads from a virtual flash (factory stick calibration centred at 2048 ± 1792, IMU calibration 0x4000/0x343b, colours, stick parameters; user calibration erased), 0x03 report mode, 0x40 IMU, 0x48 vibration and the rest acknowledged. HD rumble is approximated as SDL rumble. Buttons are positional (SDL south/east/west/north = Pro B/A/Y/X; triggers past half = ZL/ZR). Like a real Pro it is HID, not XInput (`is_gamepad` false), so XInput-only games won't see it. Each imitated Pro has its own address. "As itself" would set `Devices\057e` `Hidraw`=1 and make Wine drop the SDL-created Pro, so a game with an emulated controller is given the SDL route (see Routing below).
- **DualShock 4** (054C:05C4): available, emulated the same way (`controller-emulation.h`). A DS4-shaped descriptor (report 0x01: sticks, hat, 14 buttons, counter and analog triggers in standard usages, then a vendor block), 64-byte input reports about every 4–10 ms with motion (15.17 per °/s, 8192 per g, matching its calibration), battery/cable and two touchpad fingers from SDL touchpad events; feature reports 0x02 (motion calibration, USB layout), 0x12 (address, unique per controller) and 0xa3 (firmware); output report 0x05 rumble (left strong, right weak) and light bar passed to SDL. Positional buttons: SDL south/east/west/north = cross/circle/square/triangle. HID, not XInput. Wine prefers the raw device for a real DS4's IDs; a game using a profile has `Devices\054c` `Hidraw`=0, which keeps the imitation.
- **No double input**: the imitation replaces Wine's own gamepad for that controller (the SDL device returns before Wine's generic one is made), and with a profile in use the raw copies of PlayStation, Nintendo and Steam controllers are off. Seen in Wine: with an identity on, Windows listed only the imitated controllers. (Why a real emulation and not a rename: games and SDL on Windows that support these controllers read their own report formats and send them commands, and Wine's generic reports under those IDs would be misread.)
- **Streams**: a stream with Emulated controller type set to Automatic sends the profile's identity to the host (`LI_CTYPE_XBOX`, `_PS`, `_NINTENDO`). The host creates the real virtual controller itself, so all three work there.

DualShock 4 verified November 13, 2026 the same way: both controllers appeared as "Wireless Controller" 054c:05c4, usage 1:5, 64-byte input and 32-byte output; feature 0x02 and 0x12 read back (distinct addresses); 120 input reports in about 1 s, with live sticks from the second controller; accelerometer at rest 8192 on y. Switch Pro verified November 13, 2026 inside Wine 11 (OpenUA's environment, its compiled profile temporarily given `present switchpro`, then restored byte for byte), with `Tools/controller-probe/switch-pro-windows-hid.c`: both connected controllers (a real Pro and an original Steam Controller) appeared to Windows as "Pro Controller" 057e:2009, usage 1:4, 64-byte input and output reports; each answered the USB status (type 03), handshake and device-info subcommand (ack 0x82) and sent 60 full-state reports in about 0.6 s, the Steam Controller's with live stick values. Without the line the same controllers were Wine's generic 15-byte gamepads ("Nintendo Switch Pro Controller", "Steam Controller") answering none of those. The protocol is also checked byte by byte by `Tests/BuildScripts/test_switch_pro_emulation.py`. Also verified: the compiled profile line, the engine accepting it, inheritance, old profiles decoding, and the Streams type. **Not verified yet**: an actual Pro-aware Windows program (SDL's HIDAPI driver in a game or emulator) using it, motion axes and rumble feel, and the Xbox identity in a game. A system-wide identity for Mac apps isn't possible; see the virtual-controller row above.

## Presenting a controller to Mac apps (built, waiting for Apple's entitlement)

Added November 13, 2026. The same **Emulated controller** choice applies to Mac apps. While a Mac app is in front (not a Nokcandu Windows game, whose Wine driver presents it, and not a stream), `MacVirtualControllers` makes a CoreHID `HIDVirtualDevice` (macOS 15+) with that controller's IDs, name and descriptor, sends its input reports from the profile's mapped controller output (the pad engine's controller sink, which on the Mac was otherwise unused) plus the controller's motion, answers its output and feature reports (Switch Pro handshake and subcommands, DS4 calibration/address, rumble passed to the profile's controller), and removes it when the profile stops applying. Reports and replies come from the shared core `Sources/NokcanduPadEngine/virtualpad.c` (Xbox Wireless Controller over Bluetooth 045e:0b13, DS4 054c:05c4, Pro 057e:2009), the same code the Wine driver builds in (one copy since November 13, 2026, re-verified in Wine after the merge); `VirtualPadTests` and `test_switch_pro_emulation.py` check it.

**Not available yet**: macOS refuses `HIDVirtualDevice` without the `com.apple.developer.hid.virtual.device` entitlement and kills an app that claims it without an Apple provisioning profile granting it (tested: exit 137). So the app checks its own signature (`MacVirtualControllers.entitled`) and, without the entitlement, never calls CoreHID and shows why in the profile editor. To enable it: an Apple Developer Program membership, the entitlement granted by Apple in a Developer ID provisioning profile, then `NOKCANDU_PROVISIONING_PROFILE=/path/to/profile.provisionprofile NOKCANDU_HARDENED=1 ./build-app.sh` with a Developer ID signing identity (`build-app.sh` embeds the profile and adds the entitlement only when the profile grants it, refusing otherwise).

**Unverified until then**: whether macOS's GameController framework and SDL games treat each virtual device as that controller (the Xbox descriptor follows the Bluetooth report as Linux documents it; the DS4 and Pro reports are the ones verified in Wine), input latency, and double input: shared real-controller paths remain visible to Mac games, so games that read every controller may see both. The November 17 Steam direct-reader exclusive access is a separate limited suppression path with physical acceptance pending; it does not replace other GameController-backed readers.

### Turning it on with an Apple Developer account

The secure way: Apple grants the entitlement, and Nokcandu is signed with Developer ID and notarized. Steps, in order:

1. **Enrol** in the Apple Developer Program (developer.apple.com/programs, paid yearly) with the Apple ID you'll sign with.
2. **App ID**: in Certificates, Identifiers & Profiles → Identifiers, register the bundle ID `io.github.seastwood.nokcandu` (explicit, not a wildcard).
3. **Request the entitlement**: Apple lists `com.apple.developer.hid.virtual.device` as a capability that has to be requested for an App ID. Ask for it, explaining the use (presenting a user's own controller, remapped by their profile, as a standard gamepad). Apple decides; until it's granted the steps below can't include it. **Do this on day one**: in Certificates, Identifiers & Profiles → Identifiers → the App ID → Capability Requests → "HID Virtual Device". Requests have been taking months (a developer's request filed June 30, 2026 was still "Submitted" 2.5 months later; Apple DTS said the queue is active but slow, Apple Developer Forums thread 845599). Everything else (Developer ID signing, notarization, stable permissions) works without waiting for it.
4. **Developer ID Application certificate**: create one (Certificates → +), install it in the login keychain. Its name looks like `Developer ID Application: <name> (<team ID>)`.
5. **Provisioning profile**: Profiles → + → Developer ID, for the App ID above, with the granted capability; download the `.provisionprofile`.
6. **Build** (`build-app.sh` copies the App ID and team from the profile into the signature, since macOS only honours a restricted entitlement when they match, and refuses a profile for another bundle ID, an expired one or a non-Developer ID one; `Tools/signing/entitlements.py`, tested by `Tests/BuildScripts/test_entitlements.py`. A hardened build always declares the microphone, which the hardened runtime otherwise denies to Nokcandu and the games it starts): `NOKCANDU_SIGN_IDENTITY="Developer ID Application: <name> (<team ID>)" NOKCANDU_HARDENED=1 NOKCANDU_PROVISIONING_PROFILE=/path/to/Nokcandu.provisionprofile ./build-app.sh`. The script embeds the profile and adds the entitlement only if the profile grants it; check with `codesign -d --entitlements - build/Nokcandu.app`.
7. **Notarize** the DMG (`xcrun notarytool submit … --wait`, then `xcrun stapler staple`), so it opens without warnings on other Macs.
8. **Releases**: the release workflow signs with the self-signed "Nokcandu Signing" identity today. For Developer ID releases add the repository secrets `DEVELOPER_ID_P12` (base64 of the exported certificate and key) and `DEVELOPER_ID_PASSWORD`, `NOTARY_APPLE_ID`, `NOTARY_TEAM_ID` and `NOTARY_PASSWORD` (an app-specific password), and, once Apple grants virtual controllers, `DEVELOPER_ID_PROVISIONING_PROFILE` (base64 of the .provisionprofile). The workflow uses each only when it's set. Locally, the first Developer ID install needs `NOKCANDU_ALLOW_SIGNING_CHANGE=1` (the install guard otherwise refuses a new identity).

Things to expect when switching: macOS ties privacy permissions (Accessibility, Input Monitoring, Microphone, Local Network) to the signing identity, so after the first Developer ID build Nokcandu asks for them once more. The hardened runtime (needed for notarization) must keep the helper library loadable in Wine (it's injected into Wine processes, not into Nokcandu) and Nokcandu's own launching of Wine; test a game, streams and controller profiles on the first such build before releasing it.

What to expect from the virtual controller (researched November 26, 2026):

- **Wine, CrossOver and SDL games** read controllers through IOKit HID (and SDL's HIDAPI drivers), so they should see the virtual Xbox, DualShock 4 or Switch Pro and send it rumble, which Nokcandu passes to the real controller. SDL only treats a virtual HID device specially when it carries Steam's virtual-gamepad IDs, which Nokcandu doesn't use.
- **Games that only use Apple's GameController framework** may not see it: Apple says the framework has checks that ignore virtual HID devices, to stop controller input looping back into the OS (Apple Developer Forums thread 812774), and that its matching depends on undocumented hardware details (thread 845599). Steam's own virtual gamepads on the Mac aren't GameController controllers either. Those games keep working with keyboard and mouse mappings; whether a carefully matched descriptor gets past the check is the first thing to test.
- **Double input**: macOS has no HidHide. Since November 26, 2026 Nokcandu takes the real controller over (below) while the virtual controller is up, so games see only the virtual one.

Then check, with the entitled build: a Mac game or `GCController` test app sees the emulated controller as that kind (Xbox is the least certain, since only its DualShock 4 and Switch Pro counterparts were verified, in Wine); rumble and motion; and double input from the real controller (macOS can't hide it from games).


- **Stick choices name the stick** (November 13, 2026): a stick's "Works as" menu said "Stick" and "The other stick", which read as ambiguous. It now says "Left stick" / "Right stick (swapped)" on the left stick's page and the reverse on the right's (`StickMode.title(forStick:)`). Wording only: saved profiles are unchanged.

- **Profiles survive an unreadable value** (November 13, 2026): see engineering-learnings, "One bad value must not empty the controller library". A trackpad tap set to Tap/Hold now starts with Nothing as its tap.

- **The controller route names its scope** (November 13, 2026): a game's Controls → Controllers setting was titled "Controllers reach games", though it belongs to the Windows environment. It is now "Controllers in this game", "in Steam games", "in Battle.net games" or "in this launcher's games", matching where it applies.

### Rumble on controllers SDL can't rumble (November 13, 2026)

Wine enables rumble for a controller only when a test `SDL_JoystickRumble(0, 0, 0)` succeeds as it opens it (`dlls/winebus.sys/bus_sdl.c`), and SDL has no rumble for some controllers: the original Steam Controller's haptics are its trackpads, which SDL's driver leaves to Steam Input. So a Steam Controller passed to games as an Xbox controller never rumbled. The Wine helper (`padmap.m`) now hands Wine's driver its own `SDL_JoystickRumble`: SDL plays what it can; when SDL can't, the request (controller IDs and name, both motors, duration) goes to Nokcandu over `~/Library/Application Support/Nokcandu/controller-rumble.sock`, and the call reports success so Wine keeps rumble on. The emulated DualShock 4 and Switch Pro send their rumble through the same call, so every route and every emulated type is covered. Nokcandu (`ControllerRumbleRouter`) plays it with the controller's own haptics: the original Steam Controller as pulses on both trackpads (through Nokcandu's own connection when it reads the controller, otherwise its vendor interface opened without taking it over; receiver slots that answered are remembered), other controllers through macOS's controller haptics (matched by name, or the only haptic controller connected). A request runs for its duration, at most 5 s without renewal, and a stop ends it at once. Tests: `Tests/BuildScripts/test_controller_rumble.py` (the built helper with a fake SDL and Wine driver: Wine's probe succeeds, an unplayable rumble is forwarded, a playable one stays with SDL), `ControllerRumbleTests`. **Not yet felt in a game.** Applies after Nokcandu restarts (new helper) and the game or launcher restarts.

### A profile used everywhere reaches Windows games' controller (November 13, 2026)

"Use a Profile Everywhere" used to switch Wine's controller driver off in every game, so only the profile's keys and mouse reached Windows games; what it made of the controller (remapped buttons, gyro as a stick, the emulated controller type) didn't. Found when a Steam Controller profile used everywhere (LT = RT plus gyro on, gyro as the right stick, emulated Xbox) gave Trackmania no gyro: the game saw the controller as Wine converts it, and the driver's status file was never written. Nokcandu now compiles the everywhere profile to `controller-profiles-everywhere.map` (before writing the flag, and whenever profiles are refreshed), and a game coming to the front names that map in `pad-active` instead of its own. Turning Everywhere off removes the map and games return to their own profiles. `pad-driver-off` and all profiles off still turn the driver off. A change applies when the game next comes to the front; an emulated controller type, when the game or launcher next starts. Test: `EverywhereProfileMapTests`. **Not yet tried in a game.**

### A profile that reads the controller itself is the controller games get (November 13, 2026)

With "Steam Controller, read directly" (formerly "Input controller → Steam Controller (2015 · USB / receiver)") Nokcandu reads the original Steam Controller itself, but its controller output (buttons, sticks, triggers, gyro as a stick, trackpads as sticks) only went to streams and Mac virtual controllers. Windows games got the raw controller as Wine converts it; after the Everywhere change above, Wine's driver also ran the same profile on that raw controller, which sees different inputs (no trackpad zones), so a carefully built profile came out mapped differently (reported in Trackmania). Rule now: a profile that reads the controller itself is the only source of that controller in games. Its compiled map carries `source steam`; Wine's driver (`padmap.m`, "Fed by Nokcandu") then opens `/tmp/nokcandu-padfeed-<uid>-<pid>.sock`, names it in the environment's `pad-feed`, drops the raw input of the Valve controller, and turns what Nokcandu sends (`PadFeed`: button/axis datagrams from the profile's engine while that Windows game is in front) into that controller's events, so the game sees the emulated controller (Xbox, DualShock 4 or Switch Pro) with exactly the profile's inputs. Nokcandu lets go of held buttons and axes when the game loses focus. Rumble from the game still reaches the trackpads (above). Tests: `Tests/BuildScripts/test_pad_feed.py` (the built helper as Wine's driver with a fake SDL: raw input dropped, a fed button delivered on the same device), `PadFeedProfileTests`. **Not yet tried in a game.** Applies after Nokcandu restarts and the game or launcher restarts.

**Game rumble** (Feedback in the profile editor): how strongly games' own vibration plays when Nokcandu plays it, 0–100 %, default 60 % (`Profile.gameRumble`); full strength on the Steam Controller's trackpads was reported as too aggressive.

### Controls tab: one sentence for what the game gets (November 13, 2026)

Four settings decided what a Windows game received (the environment's route, the profile's Emulated controller, Use a Profile Everywhere, the profile's controller input) and no screen showed the result. A game's Controls → Controllers now starts with **This game gets**: the connected controllers, what games see them as, the profile in effect (and whether it is used everywhere), the gyro, and rumble on the trackpads (`ControllerSummary`, tested by `ControllerSummaryTests`). When the profile sets an Emulated controller, the route row shows it ("Xbox controller, set by profile …" with Change…) instead of a choice it would override. A profile used everywhere is named on the game's Controllers and Controller Profile sections with **Stop Using Everywhere**. Device rows say what games see in plain words, and an original Steam Controller passed through as itself outside Steam Input offers **Use as an Xbox Controller**. Turning Everywhere on or off now also re-applies the environments' controller routes, and a profile used everywhere counts for the route (its emulated controller needs Wine's conversion).

- **The picture shows everything a button does** (November 13, 2026): a button with several outputs (LT as "Gyro on while held" + "LT") showed only the first; it now reads "Gyro + LT" (two at most, then "+n"). Steam trackpad zones show what their tap (or click) does instead of a dot, and directions set in a pad's existing behaviour (keys) show around its rim.

## Taking controllers from macOS (November 26, 2026)

`ControllerTakeover` opens DualShock 4 (054c:05c4/09cc/0ba0), DualSense (0ce6/0df2), Xbox Wireless by Bluetooth with firmware 5+ (045e:0b13/0b20/0b22) and Switch Pro (057e:2009) through its own `IOHIDManager` with `kIOHIDOptionsTypeSeizeDevice`, and reads their reports itself (`TakeoverPadDecoder`, `Sources/NokcanduCore/TakeoverPads.swift`; layouts from SDL's HIDAPI drivers). They are published to the profile as `owned:<id>` sources (`MappedGamepads`), and the GameController copies of those kinds are left out of `mainControllers()`, so nothing is read twice.

- **When**: a profile applies to a Mac app in front (a native Nokcandu game counts; Nokcandu's Windows games, streams, Nokcandu itself and profiles reading the Steam Controller directly don't), Accessibility is granted, and the profile either presents an emulated controller that's running or routes "Only what this profile maps". Without a virtual controller, any other routing still needs the real controller to reach the game, so it isn't taken. Released (`IOHIDManagerClose`) the moment that stops being true.
- **Start-up**: DualShock 4 / DualSense read feature 0x02 / 0x05 (their full Bluetooth reports). Switch Pro: USB handshake (0x80 02, 03, 02, 04), then subcommands 0x03 0x30 (full reports), 0x40 01 (motion), 0x48 01 (rumble) and an 18-byte flash read at 0x603D for the factory stick calibration (defaults: centre 2048, reach 1600), 60 ms apart.
- **Rumble**: DS4 USB 0x05 / Bluetooth 0x11 (78 bytes, CRC-32 over 0xA2 + report); DualSense USB 0x02 / Bluetooth 0x31; Xbox 0x03 (0–100); Switch Pro 0x10 with SDL's fixed rumble pattern (the Pro's amplitude coding isn't linear; strength only turns it on). Through `MappedGamepads.rumble`, so game rumble from the virtual controller and layer/gyro rumble reach it.
- **Motion**: Switch Pro's newest IMU sample (report axes to SDL's (−y, z, −x); 4096 a g, 14.2857 a °/s); PlayStation as before. Also fed to the virtual controller (GameController axes).
- **Tests**: `TakeoverPadTests` decode the virtual controller's own Xbox and Switch Pro reports (virtualpad.c) back to the same buttons and axes, check the calibration reply, the start-up sequence and every rumble report (CRC-32 check value 0xCBF43926).
- **Not verified on hardware yet**: whether macOS grants the exclusive open for each controller and connection, and that games (GameController, SDL in CrossOver) then stop seeing it; older Xbox firmware (02e0, 02fd) is left to macOS. **Undo**: Controller Settings → Controller ownership → turn off "Hide other controllers from Mac games while a profile maps them" (key `controllerTakeover`).

Follow-up, same day (first hardware test, Switch Pro by USB and Bluetooth with Noita (mina4mac)):
- **Turning read as rolling once the Pro was taken over**: `MappedGamepads` passed decoders' motion (Nokcandu's axes, the original Steam Controller's own: SDL's x, z, y) straight to the pad engine, which takes SDL's axes. Listeners now get SDL's axes (`MotionAxes.sdl`, as `SteamControllerReport.sdlGyro` does); the stream and the virtual controller convert to GameController's. This also corrects every other report-read controller's gyro (Switch 2, 8BitDo, GameSir, HORI and the like), which had the same swap.
- **Gyro stopping**: something else turning the Pro's motion off (SDL in a game turns it off unless the game asks for motion). While taken over, a full report whose motion block is all zeros for 0.5 s, or a simple 0x3F report, now resends 0x40 01 (and 0x03 0x30), at most once a second, and logs it.
- **Random presses after giving it back**: until macOS picked the Pro up again, `MappedGamepads` read it with the generic community mapping, which misreads its full reports. The four takeover kinds are now never read with a community mapping.
- **Buttons by printed letters**: the Pro is read as macOS reads it (A = A), not positionally, so a profile behaves the same whether or not the controller is taken over.

## Routing per layer (November 26, 2026)

A layer can have its own routing (`Layer.routingMode`; whole-controller choices only: Standard, Only what this profile maps, Mappings and the controller itself, The controller itself). `PadProfiles.compile` writes a full route table for each such layer (`route <input|control> <route> layer=N`, `standard` for 0); the pad engine keeps a table per layer (`route_cfg`, `control_route_cfg`) and `apply_layers` switches to the top active layer's table, else the profile's. A button's release follows the route its press started under (`route_press`), so a hold pressed in a mapped layer still ends in a layer that passes the controller on, and nothing is left held. In a layer routed "The controller itself", every button that changes layers anywhere in the profile stays `standard` (its mapping), so there's always a way back. A profile routed "The controller itself" with a layer that routes otherwise now compiles its bindings (base layer native, layer-switch buttons standard).

Where the controller's own input goes is unchanged, so the same table serves every target: Nokcandu's Wine driver (built from the same padengine.c), streams, and the Mac virtual controller once it exists. On the Mac without one, `DesktopPad.updateTakeover` decides per active layer: taken from macOS while that layer routes "Only what this profile maps", given back otherwise so the game reads the real controller (a reconnect the game has to notice; hardware timing unverified). With the virtual controller running, the controller stays taken and the virtual controller carries the controller's own input for layers that pass it on, so switching is instant and nothing reconnects. Tests: `LayerRoutingTests`. Undo: set the layer's routing back to "As the profile".

Fix, November 26, 2026 (evening): switching to a layer that hands the game the controller crashed Nokcandu (EXC_BREAKPOINT, "Unlock of an os_unfair_lock not owned by current thread" in `-[IOHIDDeviceClass valueAvailableCallback:]`). The button press that changed the layer arrives inside the taken-over controller's report callback, and giving the controller back closed its `IOHIDManager` right there. `ControllerTakeover` now opens and closes on the next run-loop turn, never inside a callback.

Steam Input (November 26, 2026, confirmed on hardware): with Steam running and Steam Input reading the Switch Pro, a Standard layer did nothing in Stardew Valley (Steam). Steam reads the controller itself and gives the game its own copy; when Nokcandu takes the controller Steam loses it, and it doesn't pick it back up when Nokcandu hands it back. Turning Steam Input off for the game fixed it. `SteamInputSupport` reads Steam's config.vdf (`SteamController_PSSupport`, `_SwitchSupport`, `_XBoxSupport`; Steam's defaults when unset), and while Steam runs Nokcandu logs once and shows in Controller Settings → Controller ownership what to turn off.

## Local co-op (November 26, 2026)

`Profile.players` (players 2–4; later players follow player 4): `.asIs` (default), `.same`, or `.profile(id)`. `PadProfiles.compile` appends `player N asis|same` for N = 2…8, or that player's profile compiled between `player N begin` and `player N end` (`compileOne`, without players of its own). The pad engine skips player lines and other players' blocks. Nokcandu's Wine controller driver (padmap.m) numbers controllers in the order they open (`pad_seen`), gives player 1 the map, later players an engine with player 1's text, their own block, or none (as it is: events pass through untouched), and presents only players with a profile as the profile's emulated controller; as-is players keep their own type. A removed controller leaves the order. Maps written before this have no player lines and keep the old behaviour (every controller gets the profile). Not yet: streams (other players are sent as they are) and Mac apps (one keyboard and mouse; separate players need the Mac virtual controller). Tests: `CoopPlayersTests`.

## Updating across the move to Developer ID (November 26, 2026)

The in-app updater only installs an update signed like the running app (`AppSigner`), so a self-signed build would refuse the first Developer ID release. A build made with `NOKCANDU_TEAM_ID` (the release workflow takes it from the `NOTARY_TEAM_ID` secret) carries `NokcanduTrustedTeamID` in its Info.plist and also accepts an update that satisfies `anchor apple generic … certificate leaf[subject.OU] = "<team>" and notarized` (Developer ID by that team, notarized). Order: add the team secret and release one self-signed build with it, then the Developer ID release updates in place. Builds without the key behave as before.

## Controllers panel and players (November 27, 2026)

`ControllerRoster` (NokcanduCore) remembers controllers in `controllers.json`: key, product and custom name, `Seat` (`.auto` or `.player(n)`), own (fallback) profile. The key is vendor:product plus the serial normalised to lowercase letters and digits (macOS gives Bluetooth addresses as "a4-ae-…", SDL may give "a4ae…"), or without a usable serial (none, all zeros, one repeated character, "000000000001") the place among identical models (`:n:<k>`), which can swap if twins are reconnected the other way round. `players(connected:)`: explicit seats first (shared seats allowed), Auto ones take the lowest free numbers in connection order; with nothing set this is exactly the previous open order.

`ControllerDevices` (app) joins every way a controller reaches Nokcandu: HID devices (`HIDDevices`, now with serial, transport and location), community-mapped, taken-over and report-read pads (`hidmap:`/`owned:`/`report:` + registry id), the Steam Controller reader (`steam`; listed but never opened by the panel when Nokcandu isn't already reading it, since reading takes it out of its keyboard-and-mouse mode), and Nokcandu's own USB drivers (`usb:<name>:n:<k>`). A GameController controller is matched to its HID device by name, and identical ones by which HID device sent a value within 80 ms of the GameController change (`HIDDevices.lastActivity`); until a press tells twins apart, the panel says so and Ping is off. `cachedKey(forSource:)` keeps the input path at a dictionary lookup. Live input is read only while the panel is visible (GameController polled at 20 Hz; everything else from existing listeners), so nothing is added to the mapping path.

Windows games: Nokcandu writes `controller-players` ("c <registry id> <vendor> <product> <serial|-> <nth> <seat> <key>"). padmap.m identifies each opened controller from SDL (`SDL_JoystickPath`'s `DevSrvsID:<registry id>`, which is the IORegistry entry id macOS uses, then `SDL_JoystickGetSerial`, then model and place), numbers players by seat then Auto, re-reads the file on change (engines restart with the new players), shares one engine between controllers set to the same player, and writes `pad-players-seen` ("pid", then "<key> <player>") next to the driver for the panel. A game's per-controller profiles (`pad-profile-controllers`) compile after the map as `controller <key> begin … end`; the pad engine skips those blocks like other players'; the driver gives a block to its controller. Mac side: `DesktopPad` feeds only player 1's sources into the profile (in a Windows game, the ones that are player 1 there: before this, player 2's presses also typed player 1's keyboard mappings), switches profile when a controller with another profile here is pressed (`controllerUsed`), and `ControllerTakeover` leaves controllers set to player 2 and up alone by matching the others by location. Unverified on hardware so far: SDL's serial and path formats for each controller family in Wine (the driver logs what it matched: "controller vvvv:pppp (registry …, serial known/none) is <key>"). Tests: `ControllerRosterTests`.

Follow-up the same night (verified with `Tests/BuildScripts/test_pad_players.py`, which runs the built driver as Wine's with a fake SDL holding a Pro and a Steam Controller; not yet in a game): this Wine build's controller driver creates devices without `SDL_GameControllerOpen`, so identification now happens the first time Wine asks about a joystick (`pad_presents`, from its vendor/product/name queries) as well as on open, and players are numbered over every connected game controller in SDL's order (`SDL_IsGameController`), not only those asked about so far; under Auto the Steam Controller a profile reads (`source steam`) comes first. The presentation (`present …`) was read only from the environment's `pad-map`; it now follows the same choice as the game half (`controller-profiles-everywhere.map` when that flag exists, then the environment's map, then the active game's), and the reader no longer stops at the `present` line, so `player N asis` lines are honoured (before, as-is players were presented too; maps without player lines still present everyone). On the Mac side, a Windows game's players only narrow which controllers type player 1's keys once its driver has reported them (`pad-players-seen`); until then every controller drives as before.

**Steam Controller stand-in (November 27, 2026).** Since the November 17 exclusive access (on by default), Wine's SDL never sees the original Steam Controller, so the fed path above (which injects into the Steam Controller as Wine sees it) had nothing to feed: the game got no Steam Controller at all, while the profile switched correctly (reported in Broforce under shared Steam; the driver log listed only the Pro Controller). The driver now attaches an SDL virtual joystick with the Steam Controller's IDs (`SDL_JoystickAttachVirtualEx`, 28de:1102, "Steam Controller") when no real one is visible, at the driver's start if any map that could apply has `source steam` (the everywhere map, the environment's, or any in `pad-map.tsv`), and feeds it; it's presented and numbered like any controller (player 1 under Auto), and game rumble reaches Nokcandu through the existing fallback by its IDs. A real Steam Controller Wine can see (exclusive access off) is fed as before; one appearing after the stand-in is never added. Tests: `test_pad_players.py` (stand-in fed with only a Pro visible; the real one fed when visible). Applies after the environment (Steam) restarts. Not yet confirmed in a game.

Second try the same morning: the stand-in was made and opened in Broforce under shared Steam, but as a plain Steam Controller, which the game ignored: Steam's driver starts before any game, the launcher has no map of its own, and the presentation was read once. The presentation now comes from the profile in front (pad-active), else the one used everywhere, else the environment's, else a launcher game's map that reads the Steam Controller (`pad-map.tsv`); the stand-in is player 1 under Auto from the start; when the profile in front asks for a different presentation than the stand-in was made with, it's detached and attached again (the game sees it unplugged and plugged back in). The stand-in is matched to Nokcandu's listed Steam Controller (players, Controllers panel). Tests: `test_pad_players.py` (launcher before a game: stand-in is Xbox and player 1; same presentation keeps it; a DualShock 4 game remakes it and the feed follows).

## PlayStation touchpad as a trackpad (December 11, 2026)

The DualSense and DualShock 4 touchpad has every Steam Controller trackpad behavior: trackpad and trackball mouse,
analog stick and mouse-like stick (left or right stick, `touchpadRightStick`), four directions, buttons (zones you
set), scroll wheel, absolute mouse region and drawn gestures, with tap and click zones, the edge and keeping moving
at it, touch-to-aim gyro, and the sensitivity, acceleration and smoothing settings. It uses the left trackpad's
settings and inputs (`steamLeftTrackpad`, `lp…`), which were always the touchpad's (the Steam Controller's left
trackpad click is Touchpad click); on PlayStation labels they read "Touchpad up", "Touchpad edge" and so on. The
simple settings (just its click, scrolling, the original mouse with two-finger scrolling, and the older four zones)
stay, in the engine (`touch mode=…`); the editor offers both in one **Works as** list and keeps one in charge.

`PadTouchpadSurface` (Core) runs a touchpad finger through the trackpad pieces (`PadSteamTrackpad`,
`PadSteamPadZones`, `PadSteamTap`, `PadSteamZoneRouter`, `PadEdgeGlide`, `PadSteamDial`, `PadVelocityStick`,
`PadGestureRecognizer`) and returns what to press, move, scroll and push; `DesktopPad` and the editor's live test
send it. The touchpad is a rectangle: positions are −1…1 across and −0.52…0.52 up and down (`touchpadAspect`), so
equal finger movement is equal pointer movement either way, and the edge is a band along the sides
(`rimDistance`). The picture draws the zones, edge band, directions and stick area on the touchpad
(`TouchpadFace`) and lights each while held. Haptics and the pad angle are Steam Controller only and hidden.

Touch now reaches profiles from every source: GameController's touchpad elements, or (a DualShock 4, which macOS
gives none) its two finger direction pads, and the controller's own reports when Nokcandu reads it itself (taken
from macOS, or a licensed PlayStation controller): `PlayStationPad.touches` (counter byte with bit 7 set while a
finger is up, 12-bit x and y; 1920 × 942 or 1080), published before the report's buttons so a click lands in the
zone under the finger. Before this, a touchpad read from its reports had no touch, so zone clicks were plain
Touchpad clicks (GitHub issue 12). Tests: `PlayStationTouchpadTests`.

## Buttons macOS keeps for itself (December 11, 2026)

Home/PS/Guide opens macOS's game overlay or Launchpad, Create/Share takes screenshots: system gestures. While the
profile in use maps one of those buttons (`pe_input_bound`), Nokcandu sets that element's
`preferredSystemGestureState` to `.disabled` (and back to `.enabled` otherwise), so the press reaches the profile
(`PadGC.systemGestures`). macOS may still keep a gesture while another app is in front; a controller Nokcandu takes
from macOS never reaches its gestures. Not yet verified on hardware.

## Touchpad read as it is (December 11, 2026)

GitHub issue 12, follow-up: with Nokcandu behind another app, GameController called a touchpad's touch handlers
with a position of 0, 0 (the middle), so every touch counted in the bottom-right zone; the editor's test, which
reads the elements' values, was right. `PadGC.touches` now reads both fingers from the elements (touch state and
surface, or a DualShock 4's finger direction pads), and the handlers only say that something changed.
`DesktopPad.sampleTouchpad` passes on what changed: on the handlers, before each button report (so a click lands
in the zone under the finger) and on the 4 ms timer. Streams read the touchpad the same way.

## Hints (December 11, 2026)

GitHub issue 15. `PadProfiles.Binding.hints` holds a short text per action (`HintPart`: press, tap, hold, double,
long hold, release, together, cycle; at most 40 characters). A binding with only hints is kept (`hasContent`) but
compiles to nothing, so a button left as itself can say what it does. `PadProfiles.LabelMode` chooses what's
written: hints in place of the keys (the default; keys where there's none), mapped keys only, or both. The profile editor's **Show** (app-wide,
`pictureLabelMode`) applies to the controller picture and touchpad zones; the 3D overlay's **Mappings → Write**
(`ControllerOverlaySettings.mappingLabels`) to the overlay, where a hint shows even on a button left as itself.
`PadLabel.text(_:mode:)` writes both: the hint on the cap with the keys under it. Tests: `MappingHintTests`.

Icons (same day): a hint may contain `{sf:<symbol>}` (an SF Symbol name: lowercase ASCII, digits, dots) and
`{img:<id>}` (16 hex digits) codes; anything else, including emoji, is text. `HintText.segments` parses them (an
invalid code stays text); the hint limit is 80 characters so codes fit. Images of your own live in
`Profile.hintIcons` (`HintIcon`: PNG at most 128 px on its longer side and 96 KB, `tinted` when one colour; id = first
16 hex digits of the PNG's SHA-256). `HintIconStore` holds every loaded profile's valid icons (an entry whose id
doesn't match its content is ignored); the editor drops images no hint uses. Drawing: `Text(hint:size:)` for the
SwiftUI labels (picture, touchpad, Steam Controller diagram) and `HintGlyphs.attributed` (text attachments sized to
the font's cap height) for the 3D overlay, whose fitting loop shrinks icons with the text. The picker
(`HintIconPicker`) inserts codes at the end of the hint; import (`HintIconImport`) rejects files over 8 MB.
Tests: `HintTextTests`.

## Layer colours on DualShock 4 light bars

A layer's colour is sent through GameController and also as the DualShock 4's own light-bar output report. The report
keeps the colour while another app is in front, where macOS 27 otherwise turns the light white, and reaches
controllers Nokcandu has taken over (GitHub issue 21). Status: implemented, awaiting verification on hardware. See
[engineering learnings](engineering-learnings.md).
