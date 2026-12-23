#!/bin/bash
# Builds NotchHub.app without Xcode (Swift Package + Command Line Tools).
#   ./build.sh          release build -> build/NotchHub.app
#   ./build.sh run      build, then (re)start the app
#   ./build.sh debug    debug build
#   ./build.sh install  build, copy to /Applications, (re)start it, and keep it running
#                       (login + restart after a crash, via a LaunchAgent)
#   ./build.sh uninstall-agent   stop auto-start/keep-alive
#   ./build.sh dmg      universal (Apple silicon + Intel) build, ad-hoc signed, packed into
#                       build/NotchHub-<version>.dmg for other Macs
set -euo pipefail
cd "$(dirname "$0")"

ROOT="$PWD"
CONFIG="release"
[[ "${1:-}" == "debug" ]] && CONFIG="debug"
OUT="$ROOT/build"
APP="$OUT/NotchHub.app"
ADAPTER_SRC="$ROOT/Vendor/mediaremote-adapter"
FW_BUILD="$OUT/MediaRemoteAdapter.framework"
SIGN_DIR="$ROOT/.signing"
KEYCHAIN="$SIGN_DIR/notchhub-signing.keychain-db"
KC_PASS="notchhub-local"
IDENTITY="NotchHub Local Signing"

log() { printf '\033[1;34m==>\033[0m %s\n' "$*"; }

# 1. Swift package ---------------------------------------------------------------
log "swift build ($CONFIG)"
swift build -c "$CONFIG" --arch arm64
BIN="$(swift build -c "$CONFIG" --arch arm64 --show-bin-path)/NotchHub"
if [[ "${1:-}" == "dmg" ]]; then
  # Intel slice too, so the DMG runs on any Mac with macOS 14+.
  log "swift build ($CONFIG, x86_64)"
  # Own scratch path: both arches would otherwise share one output folder.
  swift build -c "$CONFIG" --arch x86_64 --scratch-path "$ROOT/.build-x86_64"
  BIN_X86="$(swift build -c "$CONFIG" --arch x86_64 --scratch-path "$ROOT/.build-x86_64" --show-bin-path)/NotchHub"
  mkdir -p "$OUT"
  lipo -create "$BIN" "$BIN_X86" -output "$OUT/NotchHub-universal"
  BIN="$OUT/NotchHub-universal"
fi

# 2. MediaRemoteAdapter.framework (compiled with clang, no CMake needed) --------
newest_src=$(find "$ADAPTER_SRC/src" "$ADAPTER_SRC/include" -type f -newer "$FW_BUILD/Versions/A/MediaRemoteAdapter" 2>/dev/null | head -1 || true)
if [[ ! -f "$FW_BUILD/Versions/A/MediaRemoteAdapter" || -n "$newest_src" ]]; then
  log "building MediaRemoteAdapter.framework"
  rm -rf "$FW_BUILD"
  mkdir -p "$FW_BUILD/Versions/A/Resources"
  clang -dynamiclib -fobjc-arc -fvisibility=default -O2 \
    -arch arm64 -arch x86_64 -mmacosx-version-min=14.0 \
    -I"$ADAPTER_SRC/include" -I"$ADAPTER_SRC/src" \
    "$ADAPTER_SRC"/src/adapter/*.m "$ADAPTER_SRC"/src/private/MediaRemote.m "$ADAPTER_SRC"/src/utility/*.m \
    -framework Foundation -framework AppKit -framework UniformTypeIdentifiers \
    -install_name @rpath/MediaRemoteAdapter.framework/Versions/A/MediaRemoteAdapter \
    -o "$FW_BUILD/Versions/A/MediaRemoteAdapter"
  cat > "$FW_BUILD/Versions/A/Resources/Info.plist" <<'PLIST'
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
<key>CFBundleExecutable</key><string>MediaRemoteAdapter</string>
<key>CFBundleIdentifier</key><string>com.vandenbe.MediaRemoteAdapter</string>
<key>CFBundlePackageType</key><string>FMWK</string>
<key>CFBundleShortVersionString</key><string>0.1</string>
<key>CFBundleVersion</key><string>0.1.0</string>
</dict></plist>
PLIST
  ln -sfn A "$FW_BUILD/Versions/Current"
  ln -sfn Versions/Current/MediaRemoteAdapter "$FW_BUILD/MediaRemoteAdapter"
  ln -sfn Versions/Current/Resources "$FW_BUILD/Resources"
fi

# 3. App bundle ------------------------------------------------------------------
log "assembling $APP"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources" "$APP/Contents/Frameworks"
cp "$BIN" "$APP/Contents/MacOS/NotchHub"
cp "$ROOT/Support/Info.plist" "$APP/Contents/Info.plist"
cp "$ADAPTER_SRC/bin/mediaremote-adapter.pl" "$APP/Contents/Resources/"
cp "$ROOT/docs/health-shortcut.md" "$APP/Contents/Resources/"
cp -R "$FW_BUILD" "$APP/Contents/Frameworks/"
printf 'APPL????' > "$APP/Contents/PkgInfo"

# 4. Signing ---------------------------------------------------------------------
# A stable self-signed identity kept in a private keychain (NOT the login keychain),
# so macOS keeps the Accessibility permission across rebuilds. Falls back to ad-hoc.
ensure_identity() {
  [[ -f "$KEYCHAIN" ]] && return 0
  log "creating local signing identity in $KEYCHAIN"
  mkdir -p "$SIGN_DIR"
  local tmp; tmp="$(mktemp -d)"
  openssl req -x509 -newkey rsa:2048 -nodes -days 3650 \
    -keyout "$tmp/key.pem" -out "$tmp/cert.pem" -subj "/CN=$IDENTITY" \
    -addext "extendedKeyUsage=critical,codeSigning" \
    -addext "keyUsage=critical,digitalSignature" \
    -addext "basicConstraints=critical,CA:false" >/dev/null 2>&1
  openssl pkcs12 -export -out "$tmp/id.p12" -inkey "$tmp/key.pem" -in "$tmp/cert.pem" \
    -passout pass:"$KC_PASS" -certpbe PBE-SHA1-3DES -keypbe PBE-SHA1-3DES -macalg sha1 >/dev/null 2>&1
  security create-keychain -p "$KC_PASS" "$KEYCHAIN"
  security set-keychain-settings "$KEYCHAIN"   # no auto-lock timeout
  security unlock-keychain -p "$KC_PASS" "$KEYCHAIN"
  security import "$tmp/id.p12" -k "$KEYCHAIN" -P "$KC_PASS" -T /usr/bin/codesign >/dev/null
  security set-key-partition-list -S apple-tool:,apple:,codesign: -s -k "$KC_PASS" "$KEYCHAIN" >/dev/null 2>&1
  rm -rf "$tmp"
}

SIGN_ARGS=(--sign -)
if [[ "${1:-}" == "dmg" ]]; then
  : # Other Macs don't know the local identity: ship ad-hoc signed.
elif ensure_identity 2>/dev/null && security unlock-keychain -p "$KC_PASS" "$KEYCHAIN" 2>/dev/null; then
  SIGN_ARGS=(--keychain "$KEYCHAIN" --sign "$IDENTITY")
else
  log "warning: falling back to ad-hoc signing (Accessibility may need re-granting after each build)"
fi

log "signing (${SIGN_ARGS[*]: -1})"
# The helper framework is loaded by /usr/bin/perl, which only accepts ad-hoc (or Apple) signed code.
codesign --force --sign - "$APP/Contents/Frameworks/MediaRemoteAdapter.framework"
codesign --force "${SIGN_ARGS[@]}" --identifier com.yusufkamal.NotchHub "$APP"
codesign --verify --deep "$APP" && log "built $APP"

AGENT_LABEL="com.yusufkamal.NotchHub.keepalive"
AGENT_PLIST="$HOME/Library/LaunchAgents/$AGENT_LABEL.plist"
GUI="gui/$(id -u)"

if [[ "${1:-}" == "install" ]]; then
  # Stop the keep-alive agent first, or launchd would restart the old copy mid-install.
  launchctl bootout "$GUI/$AGENT_LABEL" 2>/dev/null || true
  pkill -x NotchHub 2>/dev/null && sleep 0.5 || true
  rm -rf /Applications/NotchHub.app
  cp -R "$APP" /Applications/
  # Keep-alive agent: starts NotchHub at login and starts it again whenever it stops
  # unexpectedly (crash, killed). Quitting from the menu (a normal exit) is respected.
  mkdir -p "$HOME/Library/LaunchAgents"
  cat > "$AGENT_PLIST" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0"><dict>
  <key>Label</key><string>$AGENT_LABEL</string>
  <key>ProgramArguments</key><array><string>/Applications/NotchHub.app/Contents/MacOS/NotchHub</string></array>
  <key>RunAtLoad</key><true/>
  <key>KeepAlive</key><dict><key>SuccessfulExit</key><false/></dict>
  <key>ThrottleInterval</key><integer>10</integer>
  <key>LimitLoadToSessionType</key><string>Aqua</string>
  <key>ProcessType</key><string>Interactive</string>
</dict></plist>
PLIST
  launchctl bootstrap "$GUI" "$AGENT_PLIST"
  log "installed /Applications/NotchHub.app; it now starts at login and restarts if it stops"
fi

if [[ "${1:-}" == "uninstall-agent" ]]; then
  launchctl bootout "$GUI/$AGENT_LABEL" 2>/dev/null || true
  rm -f "$AGENT_PLIST"
  log "keep-alive agent removed"
fi

if [[ "${1:-}" == "run" ]]; then
  # A dev run replaces the installed copy until the next login / ./build.sh install.
  launchctl bootout "$GUI/$AGENT_LABEL" 2>/dev/null || true
  pkill -x NotchHub 2>/dev/null && sleep 0.5 || true
  open "$APP"
  log "NotchHub started"
fi

if [[ "${1:-}" == "dmg" ]]; then
  VERSION="$(/usr/libexec/PlistBuddy -c 'Print :CFBundleShortVersionString' "$APP/Contents/Info.plist")"
  DMG="$OUT/NotchHub-$VERSION.dmg"
  STAGE="$OUT/dmg-stage"
  log "packing $DMG"
  rm -rf "$STAGE" "$DMG"
  mkdir -p "$STAGE"
  cp -R "$APP" "$STAGE/"
  ln -s /Applications "$STAGE/Applications"
  cp "$ROOT/docs/install.md" "$STAGE/Cara Install.txt"
  hdiutil create -volname "NotchHub $VERSION" -srcfolder "$STAGE" -fs HFS+ -format UDZO -ov "$DMG" >/dev/null
  rm -rf "$STAGE"
  log "built $DMG ($(du -h "$DMG" | cut -f1 | xargs))"
fi
