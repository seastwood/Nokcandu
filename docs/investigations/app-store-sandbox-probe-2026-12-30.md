# App Store feasibility: sandbox probe (December 30, 2026)

Question from [Addons, connectors and plugins §9](../plugin-architecture.md#9-app-store): can a sandboxed app read
a controller, post keys, held keys and relative mouse movement to another app, and talk to an unsandboxed connector
(what the Tsuki link needs)? If it can, an App Store remapper is worth considering; if not, it isn't.

Tool: [`Tools/sandbox-probe`](../../Tools/sandbox-probe/README.md). A sandboxed probe app in three entitlement
variants (`bare`: sandbox only; `full`: plus USB and Bluetooth device access; `exception`: plus temporary exceptions)
and an unsandboxed target app that records what it receives. Run on a test Mac (MacBook Air M4, macOS 27.3.1),
signed with the project's local signing identity (no Apple team ID), launched through LaunchServices so each app is
its own responsible process for privacy permissions.

## Results

### Verified

| Check | `bare` | `full` | `exception` |
| --- | --- | --- | --- |
| Runs in the App Sandbox (`APP_SANDBOX_CONTAINER_ID` set, home is the container) | yes | yes | yes |
| `IOHIDManagerOpen` with GamePad/Joystick/MultiAxis matching | succeeds (no devices attached) | succeeds | succeeds |
| `IOHIDDeviceOpen` one by one on the non-keyboard HID devices present (15 of 17; keyboards and mice never opened, and the manager itself not opened) | **all refused**, `kIOReturnNotPermitted`; sandbox log: `deny iokit-open-user-client IOHIDLibUserClient` | **all opened** | all opened |
| Unsandboxed peer serving a unix socket in `/tmp/nokcandu-<uid>/`; probe connects | refused, `EPERM`; `deny network-outbound /private/tmp/nokcandu-<uid>/…` | refused, same | **still refused**: the read-write file exception and `network.client` don't cover connecting to a unix socket |
| Probe serves a unix socket in its own container (`~/Library/Containers/<id>/Data/l.sock`); unsandboxed peer connects | works | works | works |
| … and the probe reads the peer's uid (`getpeereid`) and pid (`LOCAL_PEERPID`) | yes | yes | yes |
| … and checks the peer's code signature (by pid or by `LOCAL_PEERTOKEN` audit token) | peer in the build folder under `/tmp`: fails (`SecCodeCopyGuestWithAttributes` 100001, i.e. `EPERM`: `deny file-read-data` on the peer's bundle) | same; peer copied to `/Applications`: **works** (identifier read, signature valid) | same as `full` |
| XPC (`NSXPCConnection(machServiceName:)`) to an unsandboxed launchd agent's Mach service | refused, `deny mach-lookup` (error 4099) | refused | **works** (reply received) |
| No privacy prompt appeared for the peer connecting into the probe's container | — | yes | yes |

### Not yet verified (needs a person)

- **Posting events.** `CGPreflightPostEventAccess` is `false` until the user allows the probe in System Settings ›
  Privacy & Security › Accessibility; that approval can't be given by a script. The probe and target are ready:
  B posted to the target's process (`CGEventPostToPid`), A tapped, S held with auto-repeat events, D held one second
  without repeats (with `CGEventSource.keyState` sampled while held), shift+F, 50 absolute-plus-delta mouse moves
  with a free cursor and 50 delta-only moves while the target holds the cursor still
  (`CGAssociateMouseAndMouseCursorPosition(false)`, as games do). Steps in the probe's README.
- **A real controller.** No controller was attached during the runs, so `inputValues` from a pad (USB and
  Bluetooth) is unverified; the device-open result above is for the Mac's other HID devices.
- **App groups.** The local signing certificate has no Apple team ID, so the group-container socket was not tested.
- **App Review.** Whether Apple accepts a remapper that asks for the Accessibility/post-event permission. Other
  controller-to-keyboard mappers are sold in the Mac App Store (**hypothesis** that they use the same permission;
  not checked).

## What it means

- **Reading controllers:** the USB and Bluetooth device entitlements are necessary (without them every HID device is
  refused) and, for the non-keyboard devices tested, sufficient; a real controller is still to be confirmed. Nokcandu's controller paths that open HID devices can work
  sandboxed. Those that use `/tmp/nokcandu-<uid>/` can't.
- **Link protocol transport for a sandboxed Nokcandu:** reverse the direction. Nokcandu listens on a socket inside
  its own container, and connectors (Tsuki, game hosts) connect to it. This works without any exception or prompt,
  and the uid/pid checks from §5 work. The code-signature check works only when the connector's host app is in a
  place the sandbox can read (`/Applications` works, a build folder under `/tmp` doesn't; the user's home folder is
  expected to fail too, a **hypothesis** not tested). So the trust rule needs a fallback (uid match plus the user's
  Allow) for hosts installed elsewhere. No tested exception reaches a `/tmp` socket (the read-write absolute-path
  exception plus `network.client` doesn't); XPC to a connector's own Mach service needs a temporary exception, which
  App Review generally refuses.
- **Launcher connection:** it uses `/tmp/nokcandu-<uid>/` sockets, so it doesn't work in a sandbox as built. This was
  already expected (§9); the launcher stays on the direct download.
- **Verdict so far:** reading controllers and the connector transport don't rule out an App Store remapper. The
  decisive check is still open: posting keys and relative mouse movement under the post-event permission.

## Avoid

- Don't judge the code-signature check from a peer in a build folder: the sandbox can't read it, and the failure
  (`100001`) looks like a Security framework error rather than a sandbox denial.
- Launch both apps through `open`, not by running the executables from a shell: a shell-launched app's privacy
  permissions are attributed to the terminal, which hides what the app itself would be granted.
- Signing with an Apple Development identity from a non-interactive shell fails with `errSecInternalComponent`
  while the login keychain is locked, so `build.sh` uses the project's signing keychain (no team ID) unless
  `PROBE_SIGN_ID` names another identity.

## Undo

Nothing is installed by the scripts. Delete `/tmp/nokcandu-sandbox-probe`, `/tmp/nokcandu-swift-cache` and the
containers `~/Library/Containers/io.github.nokcandu.sandbox-probe.*`; delete any copy of the target placed in
`/Applications` for the signature check (the one used here was removed after the run); and remove every
`Probe-<variant>` from the Accessibility list if `--request-post` was used. `run.sh` creates `/tmp/nokcandu-<uid>/`
only when it doesn't exist; Nokcandu uses and checks that folder itself, so it can stay.
