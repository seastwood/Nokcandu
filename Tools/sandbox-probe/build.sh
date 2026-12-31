#!/bin/bash
# Builds the sandbox probe (three entitlement variants) and its unsandboxed target into
# /tmp/nokcandu-sandbox-probe/build. Nothing is installed and nothing touches Nokcandu's own bundle.

set -euo pipefail
cd "$(dirname "$0")"
OUT=/tmp/nokcandu-sandbox-probe/build
BASE_ID=io.github.nokcandu.sandbox-probe
PEER_SERVICE=$BASE_ID.peer
mkdir -p "$OUT" /tmp/nokcandu-swift-cache

# Signing: PROBE_SIGN_ID (an identity hash) if set, else the same identity build-app.sh uses ("Nokcandu Signing"),
# else ad-hoc. A stable identity lets macOS remember the post-event permission between builds.
SIGN_KC=()
if [ -n "${PROBE_SIGN_ID:-}" ]; then
  SIGN_ID="$PROBE_SIGN_ID"
else
  source ../../scripts/select-signing-identity.sh
  nokcandu_select_signing_identity
fi
# Team ID from the certificate, if it has one (Apple-issued); the app-group test needs it.
TEAM=""
if [ "$SIGN_ID" != "-" ]; then
  TEAM="$(security find-certificate -a -Z -p ${SIGN_KC[@]+"${SIGN_KC[@]:1}"} 2>/dev/null \
    | awk -v want="$SIGN_ID" '/^SHA-1 hash:/ { keep = ($3 == want); next } keep' \
    | openssl x509 -noout -subject -nameopt multiline 2>/dev/null \
    | awk -F' = ' '/organizationalUnitName/ { print $2; exit }')" || TEAM=""
fi
echo "$TEAM" > "$OUT/team"
[ "$SIGN_ID" = "-" ] && echo "Signing: ad-hoc" || echo "Signing: identity ${SIGN_ID:0:8}…"
[ -n "$TEAM" ] || echo "No team ID in the signing certificate: the app-group test is skipped"

swiftc_common=(xcrun swiftc -O -module-cache-path /tmp/nokcandu-swift-cache)

bundle() { # name executable bundle-id
  local app="$OUT/$1.app"
  rm -rf "$app"
  mkdir -p "$app/Contents/MacOS"
  cp "$2" "$app/Contents/MacOS/$1"
  cat > "$app/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>CFBundleIdentifier</key><string>$3</string>
  <key>CFBundleExecutable</key><string>$1</string>
  <key>CFBundleName</key><string>$1</string>
  <key>CFBundlePackageType</key><string>APPL</string>
  <key>CFBundleShortVersionString</key><string>1.0</string>
  <key>CFBundleVersion</key><string>1</string>
  <key>LSMinimumSystemVersion</key><string>14.0</string>
</dict></plist>
PLIST
}

"${swiftc_common[@]}" Probe.swift -framework AppKit -framework IOKit -framework GameController -framework Security -o "$OUT/probe-bin"
"${swiftc_common[@]}" Target.swift -framework AppKit -o "$OUT/target-bin"

# Target: unsandboxed, like Tsuki or a game.
bundle ProbeTarget "$OUT/target-bin" "$BASE_ID.target"
codesign --force ${SIGN_KC[@]+"${SIGN_KC[@]}"} --sign "$SIGN_ID" "$OUT/ProbeTarget.app"

group_entitlement=""
if [ -n "$TEAM" ]; then
  group_entitlement="<key>com.apple.security.application-groups</key><array><string>$TEAM.$BASE_ID</string></array>"
fi
uid="$(id -u)"

for variant in bare full exception; do
  ent="$OUT/$variant.entitlements"
  {
    echo '<?xml version="1.0" encoding="UTF-8"?><!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd"><plist version="1.0"><dict>'
    echo '<key>com.apple.security.app-sandbox</key><true/>'
    if [ "$variant" != bare ]; then
      echo '<key>com.apple.security.device.usb</key><true/>'
      echo '<key>com.apple.security.device.bluetooth</key><true/>'
      echo "$group_entitlement"
    fi
    if [ "$variant" = exception ]; then
      # Temporary exceptions: App Review asks for a justification and often refuses them. Tested to know the cost.
      echo "<key>com.apple.security.temporary-exception.mach-lookup.global-name</key><array><string>$PEER_SERVICE</string></array>"
      echo "<key>com.apple.security.temporary-exception.files.absolute-path.read-write</key><array><string>/private/tmp/nokcandu-$uid/</string></array>"
      echo '<key>com.apple.security.network.client</key><true/>'
    fi
    echo '</dict></plist>'
  } > "$ent"
  name="Probe-$variant"
  bundle "$name" "$OUT/probe-bin" "$BASE_ID.$variant"
  codesign --force ${SIGN_KC[@]+"${SIGN_KC[@]}"} --sign "$SIGN_ID" --entitlements "$ent" "$OUT/$name.app"
done
rm -f "$OUT/probe-bin" "$OUT/target-bin"
echo "Built into $OUT"
