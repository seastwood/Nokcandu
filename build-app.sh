#!/bin/bash
# Builds build/Nokcandu.app from this Swift package (needs Xcode or the Command Line Tools).
#   ./build-app.sh            build only
#   ./build-app.sh --install  also copy to ~/Applications/Nokcandu.app
#   ./build-app.sh --test     run unit tests first
set -euo pipefail
# Restricted build environments can opt out of SwiftPM manifest sandboxing only.
SWIFT_OPTIONS=()
if [ "${NOKCANDU_SWIFTPM_DISABLE_SANDBOX:-0}" = 1 ]; then SWIFT_OPTIONS+=(--disable-sandbox); fi
if [ -n "${NOKCANDU_SWIFTPM_SCRATCH_PATH:-}" ]; then SWIFT_OPTIONS+=(--scratch-path "$NOKCANDU_SWIFTPM_SCRATCH_PATH"); fi
if [ -n "${NOKCANDU_SWIFTPM_BUILD_SYSTEM:-}" ]; then SWIFT_OPTIONS+=(--build-system "$NOKCANDU_SWIFTPM_BUILD_SYSTEM"); fi
cd "$(dirname "$0")"
# Development only: `touch .run` (with .rebuild) runs ./run.sh instead of building; output in run.log.
if [ -e .run ]; then rm -f .run; { echo "== $(date)"; /bin/bash ./run.sh; echo "EXIT=$?"; } > run.log 2>&1; exit 0; fi
# Development only: `touch .sample` to capture what a running Nokcandu is doing (sample.txt) instead of building.
if [ -e .sample ]; then rm -f .sample; /usr/bin/sample Nokcandu 2 -file sample.txt >/dev/null 2>&1 || true; exit 0; fi

# Development only: `touch .install-agent` to run the watcher at login (launchd) instead of a Terminal window.
if [ -e .install-agent ]; then
  rm -f .install-agent
  PL="$HOME/Library/LaunchAgents/io.github.seastwood.nokcandu.devwatch.plist"
  mkdir -p "$HOME/Library/LaunchAgents"
  cat > "$PL" <<AGENT
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>io.github.seastwood.nokcandu.devwatch</string>
  <key>ProgramArguments</key><array><string>$(pwd)/dev-watch-agent.sh</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>StandardOutPath</key><string>$(pwd)/watch-agent.log</string>
  <key>StandardErrorPath</key><string>$(pwd)/watch-agent.log</string>
</dict></plist>
AGENT
  launchctl bootout "gui/$(id -u)/io.github.seastwood.nokcandu.devwatch" 2>/dev/null || true
  OLD_PL="$HOME/Library/LaunchAgents/local.$(id -un).nokcandu.devwatch.plist"   # earlier dev label
  if [ -f "$OLD_PL" ]; then launchctl bootout "gui/$(id -u)/local.$(id -un).nokcandu.devwatch" 2>/dev/null || true; mv -f "$OLD_PL" "$HOME/.Trash/" 2>/dev/null || true; fi
  launchctl bootstrap "gui/$(id -u)" "$PL" && echo "Installed login watcher: $PL"
fi

RAN_TESTS=""
if [ "${1:-}" = --test ]; then swift test ${SWIFT_OPTIONS[@]+"${SWIFT_OPTIONS[@]}"}; RAN_TESTS=1; shift || true; fi

# Resolve signing before spending time on compilation. Never silently discard a configured identity.
source scripts/select-signing-identity.sh
nokcandu_select_signing_identity

swift build ${SWIFT_OPTIONS[@]+"${SWIFT_OPTIONS[@]}"} -c release --product Nokcandu
swift build ${SWIFT_OPTIONS[@]+"${SWIFT_OPTIONS[@]}"} -c release --product nokcandu-settings
# Streams: a library loaded only when it's installed, packaged below as Streams.nokaddon in a separate download.
swift build ${SWIFT_OPTIONS[@]+"${SWIFT_OPTIONS[@]}"} -c release --product NokcanduStreams
BIN="$(swift build ${SWIFT_OPTIONS[@]+"${SWIFT_OPTIONS[@]}"} -c release --show-bin-path)"
# The updater and the recovery copies run nokcandu-settings from outside the app, away from Contents/Frameworks.
if otool -L "$BIN/nokcandu-settings" | grep -q libNokcanduCore; then
  echo "nokcandu-settings must not need libNokcanduCore.dylib (it runs outside the app as the update helper)."; exit 1
fi

# Screen check: the main window laid out at its smallest size with worst-case content must fit (see UICheck.swift).
# Runs the bare executable (its settings domain is separate from the installed app's) with an inert model.
if [ -n "$RAN_TESTS" ]; then
  if /usr/bin/perl -e "alarm 180; exec @ARGV" "$BIN/Nokcandu" --ui-check "$(pwd)/ui-check.log"; then
    tail -1 ui-check.log
  else
    cat ui-check.log 2>/dev/null; echo "UI check failed: not building or installing this version."; exit 1
  fi
fi

# Mapping check: the profile editor's compact and schematic pictures for every controller family (nothing may
# overlap; schematic lines never cross and only turn at 45° or 90°; see MappingCheck.swift). Pictures: build/mapping-check.
if [ -n "$RAN_TESTS" ]; then
  if /usr/bin/perl -e "alarm 180; exec @ARGV" "$BIN/Nokcandu" --mapping-check "$(pwd)/build/mapping-check" > mapping-check.log 2>&1; then
    tail -1 mapping-check.log
  else
    cat mapping-check.log; echo "Mapping check failed: not building or installing this version."; exit 1
  fi
fi

APP="build/Nokcandu.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/Nokcandu" "$APP/Contents/MacOS/Nokcandu"
# The code the app, nokcandu-settings and the Streams addon share: one dynamic library, so each singleton exists once.
mkdir -p "$APP/Contents/Frameworks"
cp "$BIN/libNokcanduCore.dylib" "$APP/Contents/Frameworks/libNokcanduCore.dylib"
# The Streams addon (docs/plugin-architecture.md, section 6): not part of the app. It's zipped as
# build/Nokcandu-Streams-<version>.zip, published next to the DMG, and the app records the zip's SHA-256 and size
# (NokcanduStreamsSHA256, NokcanduStreamsSize) so it installs only that file. It's loaded only if it was built with
# this app (NokcanduAppVersion and NokcanduAppBuild below) and signed by the same signer.
ADDON_STAGE="build/addon-stage"
rm -rf "$ADDON_STAGE" build/Nokcandu-Streams-*.zip
ADDON="$ADDON_STAGE/Streams.nokaddon"
mkdir -p "$ADDON/Contents/MacOS"
cp "$BIN/libNokcanduStreams.dylib" "$ADDON/Contents/MacOS/Streams"
cp "$BIN/nokcandu-settings" "$APP/Contents/Resources/nokcandu-settings"
# SwiftPM adds the build folder's absolute path as a search path for its libraries; the app finds them in
# Contents/Frameworks instead, and the build machine's paths don't belong in a release.
for f in "$APP/Contents/MacOS/Nokcandu" "$APP/Contents/Resources/nokcandu-settings" "$APP/Contents/Frameworks/libNokcanduCore.dylib" "$ADDON/Contents/MacOS/Streams"; do
  otool -l "$f" | awk '/cmd LC_RPATH/ { getline; getline; print $2 }' | while read -r rp; do
    case "$rp" in "$(pwd)"/*) install_name_tool -delete_rpath "$rp" "$f" 2>/dev/null ;; esac
  done
done
cp Resources/MenuBarIcon.png "$APP/Contents/Resources/"   # menu-bar icon (in colour, from the app icon)
# Developer ID builds need hardened runtime and a secure timestamp for notarization.
HARDEN=()
if [ "${NOKCANDU_HARDENED:-0}" = 1 ]; then HARDEN=(--options runtime --timestamp); fi
[ "$SIGN_ID" = "-" ] && echo "Signing: ad-hoc (macOS will re-ask for permissions after each build)" || echo "Signing: $SIGN_ID"
# App icon (original artwork: Resources/AppIcon.svg, rendered to Resources/AppIcon.png)
ICONSET="$(mktemp -d)/AppIcon.iconset"
mkdir -p "$ICONSET"
for s in 16 32 128 256 512; do
  SRC=Resources/AppIcon.png
  sips -z $s $s "$SRC" --out "$ICONSET/icon_${s}x${s}.png" >/dev/null
  d=$((s * 2)); sips -z $d $d "$SRC" --out "$ICONSET/icon_${s}x${s}@2x.png" >/dev/null
done
iconutil -c icns "$ICONSET" -o "$APP/Contents/Resources/AppIcon.icns" || echo "warning: icon not built"

VERSION="$(tr -d '[:space:]' < VERSION)"
# What's New: this version's release notes, shown once after an update.
[ -f "release-notes/v$VERSION.md" ] && cp "release-notes/v$VERSION.md" "$APP/Contents/Resources/WhatsNew.md"
# Every version's notes too: someone updating across several versions is shown each one they missed.
mkdir -p "$APP/Contents/Resources/ReleaseNotes"
cp release-notes/v*.md "$APP/Contents/Resources/ReleaseNotes/"
BUILD_NUMBER="${BUILD_NUMBER:-$(git rev-list --count HEAD 2>/dev/null || echo 1)}"
cat > "$ADDON/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>Streams</string>
  <key>CFBundleIdentifier</key><string>io.github.seastwood.nokcandu.streams</string>
  <key>CFBundleName</key><string>Streams</string>
  <key>CFBundlePackageType</key><string>BNDL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
  <key>NSPrincipalClass</key><string>NokcanduStreamsAddon</string>
  <key>NokcanduAppVersion</key><string>${VERSION}</string>
  <key>NokcanduAppBuild</key><string>${BUILD_NUMBER}</string>
</dict>
</plist>
PLIST
codesign --force ${HARDEN[@]+"${HARDEN[@]}"} ${SIGN_KC[@]+"${SIGN_KC[@]}"} --sign "$SIGN_ID" "$ADDON"
STREAMS_ZIP="build/Nokcandu-Streams-$VERSION.zip"
ditto -c -k --sequesterRsrc --keepParent "$ADDON" "$STREAMS_ZIP"
STREAMS_SHA="$(shasum -a 256 "$STREAMS_ZIP" | awk '{ print $1 }')"
STREAMS_SIZE="$(stat -f %z "$STREAMS_ZIP")"
(cd build && shasum -a 256 "$(basename "$STREAMS_ZIP")") > "$STREAMS_ZIP.sha256"
cat > "$APP/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
  <key>CFBundleExecutable</key><string>Nokcandu</string>
  <key>CFBundleIdentifier</key><string>io.github.seastwood.nokcandu</string>
  <key>CFBundleName</key><string>Nokcandu</string>
  <key>CFBundleDisplayName</key><string>Nokcandu</string>
  <key>CFBundleIconFile</key><string>AppIcon</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>${VERSION}</string>
  <key>CFBundleVersion</key><string>${BUILD_NUMBER}</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
  <key>LSApplicationCategoryType</key><string>public.app-category.games</string>
  <key>LSSupportsGameMode</key><true/>
  <key>NSHighResolutionCapable</key><true/>
  <key>CFBundleURLTypes</key>
  <array><dict>
    <key>CFBundleURLName</key><string>Nokcandu controller profiles</string>
    <key>CFBundleURLSchemes</key><array><string>nokcandu</string></array>
  </dict></array>
  <key>NSMotionUsageDescription</key><string>Use compatible headphone head motion as an optional controller input.</string>
  <key>NSMicrophoneUsageDescription</key><string>Streams you choose to send it to can use your microphone for voice chat.</string>
  <key>NSLocalNetworkUsageDescription</key><string>Streams finds and connects to computers and consoles on your network that stream games to this Mac, and head motion can come from a head-tracking app on a phone on your network.</string>
  <key>NSBonjourServices</key><array><string>_nvstream._tcp</string></array>
  <key>NokcanduStreamsSHA256</key><string>${STREAMS_SHA}</string>
  <key>NokcanduStreamsSize</key><integer>${STREAMS_SIZE}</integer>
${NOKCANDU_TEAM_ID:+  <key>NokcanduTrustedTeamID</key><string>${NOKCANDU_TEAM_ID}</string>}
</dict>
</plist>
PLIST

# Signed with the identity chosen above (not notarized), innermost code first.
codesign --force ${HARDEN[@]+"${HARDEN[@]}"} ${SIGN_KC[@]+"${SIGN_KC[@]}"} --sign "$SIGN_ID" "$APP/Contents/Frameworks/libNokcanduCore.dylib"
codesign --force ${HARDEN[@]+"${HARDEN[@]}"} ${SIGN_KC[@]+"${SIGN_KC[@]}"} --sign "$SIGN_ID" "$APP/Contents/Resources/nokcandu-settings"
# The app's entitlements. With the hardened runtime (Developer ID, needed for notarization), macOS denies the
# microphone unless the app declares it: streams use it for voice chat.
# Virtual controllers on the Mac (CoreHID) need Apple's com.apple.developer.hid.virtual.device entitlement, which only
# works with an Apple-issued provisioning profile that grants it. Without one macOS kills an app that claims it, so
# it's added only when NOKCANDU_PROVISIONING_PROFILE points at such a profile (Developer ID signing). A restricted
# entitlement is only honoured when the signature also names the profile's App ID and team, so those are copied
# from the profile too. See docs/controller-capabilities.md.
APP_ENTITLEMENTS=()
if [ "${NOKCANDU_HARDENED:-0}" = 1 ] || [ -n "${NOKCANDU_PROVISIONING_PROFILE:-}" ]; then
  ENT="$(mktemp -t nokcandu-entitlements).plist"
  PROFILE_PLIST=""
  if [ -n "${NOKCANDU_PROVISIONING_PROFILE:-}" ]; then
    [ -f "$NOKCANDU_PROVISIONING_PROFILE" ] || { echo "NOKCANDU_PROVISIONING_PROFILE doesn't exist."; exit 1; }
    PROFILE_PLIST="$(mktemp -t nokcandu-profile).plist"
    security cms -D -i "$NOKCANDU_PROVISIONING_PROFILE" > "$PROFILE_PLIST" 2>/dev/null \
      || { echo "NOKCANDU_PROVISIONING_PROFILE isn't a provisioning profile."; exit 1; }
    cp "$NOKCANDU_PROVISIONING_PROFILE" "$APP/Contents/embedded.provisionprofile"
  fi
  python3 Tools/signing/entitlements.py "$ENT" "$PROFILE_PLIST" io.github.seastwood.nokcandu || exit 1
  APP_ENTITLEMENTS=(--entitlements "$ENT")
fi
codesign --force ${HARDEN[@]+"${HARDEN[@]}"} ${SIGN_KC[@]+"${SIGN_KC[@]}"} ${APP_ENTITLEMENTS[@]+"${APP_ENTITLEMENTS[@]}"} --sign "$SIGN_ID" "$APP"
echo "Built $(pwd)/$APP and $(pwd)/$STREAMS_ZIP"

if [ "${1:-}" = --install ]; then
  bash scripts/check-signing-continuity.sh "$HOME/Applications/Nokcandu.app" "$APP"
  mkdir -p "$HOME/Applications"
  # Development only: `touch .quit-for-install` to quit a running Nokcandu (as Cmd-Q does, so a stream ends
  # cleanly), install, and open the new one. Without it, installing stops if Nokcandu is running.
  REOPEN=0
  if [ -e .quit-for-install ] && /usr/bin/pgrep -xq Nokcandu; then
    /usr/bin/osascript -e 'tell application "Nokcandu" to quit' >/dev/null 2>&1 || true
    for _ in $(seq 1 20); do /usr/bin/pgrep -xq Nokcandu || break; sleep 0.5; done
    /usr/bin/pkill -x Nokcandu 2>/dev/null || true
    for _ in $(seq 1 20); do /usr/bin/pgrep -xq Nokcandu || break; sleep 0.5; done
    /usr/bin/pkill -9 -x Nokcandu 2>/dev/null || true; sleep 1
    REOPEN=1
  fi
  "$APP/Contents/Resources/nokcandu-settings" --install-app "$(pwd)/$APP" "$HOME/Applications/Nokcandu.app"
  # A development build has no GitHub release: its Streams download comes from this build folder (AddonStore's
  # source override; the pinned checksum and signer check still apply).
  defaults write io.github.seastwood.nokcandu NokcanduAddonSource "$(pwd)/build"
  echo "Installed ~/Applications/Nokcandu.app"
  if [ "$REOPEN" = 1 ]; then /usr/bin/open "$HOME/Applications/Nokcandu.app"; echo "Reopened Nokcandu"; fi
fi
