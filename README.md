<p align="center">
  <img src="Resources/AppIcon.png" width="140" alt="Nokcandu icon: a Roman cornu wrapped around a controller">
</p>

<h1 align="center">Nokcandu</h1>

<p align="center">
  <strong>A controller remapper and game-streaming client for Apple silicon Macs.</strong>
</p>

<p align="center">
  <a href="https://github.com/seastwood/Nokcandu/releases/latest"><img alt="Latest release" src="https://img.shields.io/github/v/release/seastwood/Nokcandu?label=download&color=e0a46b"></a>
  <a href="https://discord.gg/FDZMVgPD2S"><img alt="Discord" src="https://img.shields.io/badge/discord-join-5865F2?logo=discord&logoColor=white"></a>
  <img alt="Apple silicon, macOS 14 or newer" src="https://img.shields.io/badge/macOS-14%2B%20%C2%B7%20Apple%20silicon-555">
  <a href="LICENSE"><img alt="GPL v3" src="https://img.shields.io/badge/license-GPL%20v3-555"></a>
</p>

<p align="center">
  <a href="https://github.com/seastwood/Nokcandu/releases/latest"><strong>Download the latest release</strong></a> · <a href="https://discord.gg/FDZMVgPD2S">Discord</a> · <a href="docs/index.md">Docs</a>
</p>

<table>
  <tr>
    <td colspan="2"><img width="100%" src="docs/gallery/controller-overlay.gif" alt="The controller overlay in a game stream, showing each button's mapping, with the head-motion radial beside it"></td>
  </tr>
  <tr>
    <td colspan="2" align="center"><em>The controller overlay in a stream: live mappings on the controller, and the head-motion radial</em></td>
  </tr>
  <tr>
    <td width="50%"><a href="docs/gallery/steam-controller-profile.png"><img width="100%" src="docs/gallery/steam-controller-profile.png" alt="A Steam Controller profile: the controller picture with every mapping, and the right trackpad set to Mouse-like stick"></a></td>
    <td width="50%"><a href="docs/gallery/steam-controller-2026-profile.png"><img width="100%" src="docs/gallery/steam-controller-2026-profile.png" alt="A Steam Controller 2026 profile"></a></td>
  </tr>
  <tr>
    <td align="center"><em>Steam Controller profile</em></td>
    <td align="center"><em>Steam Controller 2026 profile</em></td>
  </tr>
  <tr>
    <td width="50%"><a href="screenshot DS4 profile"><img width="100%" height="980" src="https://github.com/user-attachments/assets/f944cd04-9f07-47cd-9a0f-61229d4d36eb" alt="image"></a></td>
    <td colspan="2"><a href="docs/gallery/streams.png"><img width="100%" src="docs/gallery/streams.png" alt="A stream profile while streaming: app, picture, codec, frame pacing and statistics settings"></a></td>
  </tr>
  <tr>
    <td align="center"><em>DS4 profile</em></td>
    <td align="center"><em>Streaming from your PC</em></td>
  </tr>
</table>

## Features

- **Remap any controller:** every button, stick, trigger, paddle and trackpad can be a button, key, mouse, scroll, macro or layer switch. Tap, hold, double tap, turbo and combos.
- **Layers** you hold or toggle, each with its own sticks, trackpads and gyro.
- **Gyro aiming** as mouse or stick, with automatic calibration and drift correction.
- **Steam Controller (2015 and 2026), read directly:** both trackpads (mouse, trackball, stick, mouse-like stick, scroll wheel, zones), back grips, gyro and haptics. No Steam needed.
- **DualSense adaptive triggers** set per profile or layer (resistance, trigger wall, vibration and more), and DSX effects from game mods (experimental, off by default).
- **3D controller overlay** over games and streams, with saved styles and buttons to show it, show your mappings or switch styles.
- **Routines:** record or build sequences of keys, clicks, mouse paths and controller buttons, and run them once, a number of times or until stopped, in any app or just one, started from a key, the menu bar or a controller button. Many online games ban automation; check each game's rules.
- **Emulated controllers:** present any controller as an Xbox, DualShock 4 or Switch Pro Controller, with your mappings applied.
- **Streaming client** for Sunshine, Apollo and GameStream hosts: H.264, HEVC and AV1 up to 120 fps, optional MetalFX upscaling and frame generation, Fit/Fill/Stretch picture shape, your controller profile, keyboard, mouse and Mac microphone sent to the PC.
- **PlayStation streams:** play your PS5 or PS4 with Remote Play on your home network, with your controller profiles sent as a DualSense, adaptive triggers, haptics and voice chat. Not made or approved by Sony: Sony's terms allow it to act against a PSN account or console for unauthorized software, so use it at your own risk. To keep that risk low it never streams through Sony's servers (no Remote Play over the internet).

Looking for Windows games? They moved to **[Nokcanlaunch](https://github.com/seastwood/Nokcanlaunch)**, a separate app, in Nokcandu 0.17. Nokcandu's profiles still work in its games. See [Windows games moved to Nokcanlaunch](docs/windows-games-moved.md).

## How the remapper works

Nokcandu reads your controller, applies your profile, and hands the result to whatever you're playing. Where it goes decides what the game sees:

| Where you play | What the game gets |
| --- | --- |
| **A stream from your PC** | Your mapped controller, sent to the PC as the controller type you chose, plus keys and mouse. |
| **A Mac app or game** | Buttons mapped to keys and mouse work everywhere (macOS asks once for Accessibility access). Buttons left as controller buttons reach the game as your real controller: macOS lets only apps Apple has approved create a virtual controller. |
| **A game from a game launcher such as Nokcanlaunch** | Keys and mouse go straight to the game, and the launcher's controller driver presents your controller ([launcher connection](docs/launcher-connection.md)). |

**Why build the remapper into streams?** Because Nokcandu runs both ends: it reads the controller *and* delivers to the host. There's no virtual device to install, no driver, and no second app fighting over the controller, so the game sees one controller, never two. Profiles switch by themselves as you change apps or start a stream, and turning a profile off gives you the controller back as it is.

## Install

1. Download `Nokcandu-<version>.dmg` from [Releases](https://github.com/seastwood/Nokcandu/releases/latest) and drag **Nokcandu** into **Applications**, or install it with [Homebrew](https://brew.sh):

   ```bash
   brew install --cask seastwood/tap/nokcandu
   ```

2. The first time, macOS says it can't verify the app: click **Done**, then **System Settings → Privacy & Security → Open Anyway**. Only once; Nokcandu updates itself after that (with Homebrew, `brew uninstall --cask nokcandu` removes it).
3. Controller profiles and streams work right away. Nokcandu doesn't need Rosetta 2.

## Good to know

- Nokcandu doesn't include or download games.
- Problems? [Open an issue](https://github.com/seastwood/Nokcandu/issues), or use **Help → Report a Problem** in the app.
- Problems with a Windows game go to [Nokcanlaunch](https://github.com/seastwood/Nokcanlaunch/issues).
- Security problems: please report them privately, as described in [SECURITY.md](SECURITY.md).

## Build from source

```
./build-app.sh --test --install   # test, build, install to ~/Applications/Nokcandu.app
./make-dmg.sh                     # release DMG in build/
```

Needs Xcode or the Command Line Tools (Swift 5.9+). To release, bump `VERSION`, add `release-notes/v<version>.md` and push a `v<version>` tag. More in [docs/DEVELOPMENT.md](docs/DEVELOPMENT.md) and the [documentation index](docs/index.md).

## Credits & licenses

Nokcandu is licensed under the GNU General Public License, version 3 (see [LICENSE](LICENSE)). Releases up to and including 0.12.18 were published under the MIT license, and those copies keep it.

- Streams is built on [Moonlight](https://moonlight-stream.org)'s streaming core, [moonlight-common-c](https://github.com/moonlight-stream/moonlight-common-c) (GPL-3.0), by Cameron Gutman and the Moonlight contributors.
- PlayStation streams (PS5 and PS4 Remote Play) use the library from [chiaki-ng](https://github.com/chiaki-ng/chiaki-ng) (AGPL-3.0 with an OpenSSL exception), by Street Pea and contributors, continuing Chiaki by Florian Märkl, with nanopb (zlib) and Jerasure/GF-Complete (BSD 3-Clause). Not endorsed or certified by Sony Interactive Entertainment.
- Controller button layouts from the community [SDL_GameControllerDB](https://github.com/mdqinc/SDL_GameControllerDB) (zlib).

**Settings → Credits** in the app lists every open-source project Nokcandu uses, with links to support them. Nokcandu isn't affiliated with Apple, Microsoft, Sony, Valve or Nintendo.
