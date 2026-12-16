#!/bin/zsh
set -euo pipefail

ROOT="$(cd "$(dirname "$0")" && pwd)"
APP="$ROOT/Ply.app"
MACOS="$APP/Contents/MacOS"
RES="$APP/Contents/Resources"
SOURCES=("$ROOT"/Sources/**/*.swift)

echo "Compiling Ply…"
rm -rf "$APP"
mkdir -p "$MACOS" "$RES"

# shellcheck disable=SC2086
swiftc -O \
  -target arm64-apple-macos15.0 \
  -sdk "$(xcrun --show-sdk-path)" \
  -framework AppKit \
  -framework SwiftUI \
  -framework ApplicationServices \
  -framework ScreenCaptureKit \
  -framework ServiceManagement \
  -framework CoreGraphics \
  -framework Combine \
  -framework Carbon \
  -framework Security \
  -o "$MACOS/Ply" \
  ${SOURCES[@]}

cp "$ROOT/Resources/Info.plist" "$APP/Contents/Info.plist"
if [[ -f "$ROOT/Resources/AppIcon.icns" ]]; then
  cp "$ROOT/Resources/AppIcon.icns" "$RES/AppIcon.icns"
fi

# Prefer stable local identity so Screen Recording / Accessibility survive rebuilds.
SIGN_ID="${PLY_SIGN_IDENTITY:-Ply Local Signing}"
if ! security find-identity -v -p codesigning 2>/dev/null | grep -q "$SIGN_ID"; then
  SIGN_ID="-"
  echo "Signing (ad-hoc fallback)…"
else
  echo "Signing with '$SIGN_ID'…"
fi
codesign --force --deep --sign "$SIGN_ID" --identifier com.oracionlabs.Ply "$APP"
xattr -cr "$APP" 2>/dev/null || true

# Stable TCC path — update in place
if [[ "${PLY_INSTALL_APPS:-1}" == "1" ]]; then
  echo "Installing /Applications/Ply.app…"
  mkdir -p /Applications/Ply.app/Contents/MacOS /Applications/Ply.app/Contents/Resources
  cp "$MACOS/Ply" /Applications/Ply.app/Contents/MacOS/Ply
  cp "$APP/Contents/Info.plist" /Applications/Ply.app/Contents/Info.plist
  if [[ -f "$RES/AppIcon.icns" ]]; then
    cp "$RES/AppIcon.icns" /Applications/Ply.app/Contents/Resources/AppIcon.icns
  fi
  codesign --force --deep --sign "$SIGN_ID" --identifier com.oracionlabs.Ply /Applications/Ply.app
  xattr -cr /Applications/Ply.app 2>/dev/null || true
fi

echo "Built $APP"
codesign -dv "$APP" 2>&1 | head -20
echo "Run: open /Applications/Ply.app"
echo "Enable Accessibility + Input Monitoring for Ply, then quit and reopen."
