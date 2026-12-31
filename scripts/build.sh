#!/usr/bin/env bash
# shellcheck shell=bash
# build.sh — Compile ClaudeUsageMonitor and produce a DMG for distribution.
# Works with only Xcode Command Line Tools installed (no Xcode.app required).
#
# Usage:
#   ./scripts/build.sh             # local dev build, e.g. 2.3.2-dev+f82f9cf
#   ./scripts/build.sh --universal  # arm64 + x86_64 fat binary
#   ./scripts/build.sh --version 1.2.0   # release version — used by CI from the git tag
#
# Releases are built by GitHub Actions (.github/workflows/release.yml), which
# passes the version from the pushed tag. Local builds without --version get a
# "-dev" version so they can never pass for a release, and the app does not
# offer them release updates.
#
# Signing: ad-hoc by default. Set both variables for a Developer ID build:
#   SIGN_IDENTITY         certificate name or SHA-1 hash
#   PROVISIONING_PROFILE  path to the matching .provisionprofile
set -euo pipefail

# ── Configuration ────────────────────────────────────────────────────────────
SCRIPT_DIR="$(cd "$(dirname "${BASH_SOURCE[0]}")" && pwd)"
PROJECT_DIR="$(dirname "$SCRIPT_DIR")"
SOURCE_DIR="$PROJECT_DIR/ClaudeUsageMonitor"
BUILD_DIR="$PROJECT_DIR/build"
DIST_DIR="$PROJECT_DIR/dist"

APP_NAME="ClaudeUsageMonitor"
BUNDLE_ID="com.yourname.ClaudeUsageMonitor"
VERSION=""   # empty → derived dev version, see below
UNIVERSAL=false
SIGN_IDENTITY="${SIGN_IDENTITY:-}"
PROVISIONING_PROFILE="${PROVISIONING_PROFILE:-}"

# ── Parse args ────────────────────────────────────────────────────────────────
while [[ $# -gt 0 ]]; do
  case $1 in
    --version) VERSION="$2"; shift 2 ;;
    --universal) UNIVERSAL=true; shift ;;
    *) echo "Unknown option: $1"; exit 1 ;;
  esac
done

# ── Version ───────────────────────────────────────────────────────────────────
if [[ -z "$VERSION" ]]; then
  # Latest release tag + commit, e.g. 2.3.2-dev+f82f9cf (".dirty" if uncommitted changes)
  BASE_TAG="$(git -C "$PROJECT_DIR" describe --tags --abbrev=0 --match 'v[0-9]*' 2>/dev/null || echo v0.0.0)"
  SHA="$(git -C "$PROJECT_DIR" rev-parse --short HEAD 2>/dev/null || echo unknown)"
  DIRTY=""
  if ! git -C "$PROJECT_DIR" diff --quiet HEAD 2>/dev/null; then DIRTY=".dirty"; fi
  VERSION="${BASE_TAG#v}-dev+${SHA}${DIRTY}"
elif [[ -z "${CI:-}" ]]; then
  echo "⚠  Building a release-numbered version ($VERSION) locally."
  echo "   Releases should come from GitHub Actions: push a v$VERSION tag instead."
  echo ""
fi
# CFBundleVersion stays purely numeric (2.3.2-dev+abc → 2.3.2)
BUNDLE_VERSION="${VERSION%%[-+]*}"

SDK_PATH="$(xcrun --sdk macosx --show-sdk-path)"
HOST_ARCH="$(uname -m)"   # arm64 or x86_64

echo "╔══════════════════════════════════════╗"
echo "║  Building $APP_NAME v$VERSION"
echo "╚══════════════════════════════════════╝"
echo ""

# ── Collect sources ───────────────────────────────────────────────────────────
# Use a temp file to avoid bash 3 mapfile incompatibility (macOS ships bash 3.2)
SOURCES=()
while IFS= read -r f; do SOURCES+=("$f"); done < <(find "$SOURCE_DIR" -name "*.swift" | sort)
echo "▸ ${#SOURCES[@]} Swift files found"

mkdir -p "$BUILD_DIR"

# ── Common swiftc flags ───────────────────────────────────────────────────────
SWIFT_FLAGS=(
  -sdk "$SDK_PATH"
  -module-name "$APP_NAME"
  -Xlinker -rpath -Xlinker "@executable_path/../Frameworks"
  -framework SwiftUI
  -framework AppKit
  -framework WebKit
  -framework Combine
  -framework Foundation
)

# ── Compile ───────────────────────────────────────────────────────────────────
if $UNIVERSAL; then
  echo "▸ Compiling arm64..."
  swiftc "${SWIFT_FLAGS[@]}" -target "arm64-apple-macos13.0" \
    "${SOURCES[@]}" -o "$BUILD_DIR/${APP_NAME}_arm64"

  echo "▸ Compiling x86_64..."
  swiftc "${SWIFT_FLAGS[@]}" -target "x86_64-apple-macos13.0" \
    "${SOURCES[@]}" -o "$BUILD_DIR/${APP_NAME}_x86_64"

  echo "▸ Creating universal binary..."
  lipo -create \
    "$BUILD_DIR/${APP_NAME}_arm64" \
    "$BUILD_DIR/${APP_NAME}_x86_64" \
    -output "$BUILD_DIR/$APP_NAME"
  rm "$BUILD_DIR/${APP_NAME}_arm64" "$BUILD_DIR/${APP_NAME}_x86_64"
else
  echo "▸ Compiling ($HOST_ARCH)..."
  swiftc "${SWIFT_FLAGS[@]}" -target "${HOST_ARCH}-apple-macos13.0" \
    "${SOURCES[@]}" -o "$BUILD_DIR/$APP_NAME"
fi
echo "✔ Binary compiled"

# ── Assemble .app bundle ──────────────────────────────────────────────────────
APP_BUNDLE="$BUILD_DIR/$APP_NAME.app"
rm -rf "$APP_BUNDLE"
mkdir -p "$APP_BUNDLE/Contents/MacOS"
mkdir -p "$APP_BUNDLE/Contents/Resources"

cp "$BUILD_DIR/$APP_NAME" "$APP_BUNDLE/Contents/MacOS/"

cat > "$APP_BUNDLE/Contents/Info.plist" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>CFBundleExecutable</key>
    <string>${APP_NAME}</string>
    <key>CFBundleIdentifier</key>
    <string>${BUNDLE_ID}</string>
    <key>CFBundleName</key>
    <string>${APP_NAME}</string>
    <key>CFBundlePackageType</key>
    <string>APPL</string>
    <key>CFBundleShortVersionString</key>
    <string>${VERSION}</string>
    <key>CFBundleVersion</key>
    <string>${BUNDLE_VERSION}</string>
    <key>CFBundleIconFile</key>
    <string>AppIcon</string>
    <key>NSHighResolutionCapable</key>
    <true/>
    <key>LSUIElement</key>
    <true/>
</dict>
</plist>
PLIST

# Copy icon
if [ -f "$SOURCE_DIR/Assets/AppIcon.icns" ]; then
  cp "$SOURCE_DIR/Assets/AppIcon.icns" "$APP_BUNDLE/Contents/Resources/"
  echo "✔ Icon copied"
else
  echo "⚠  AppIcon.icns not found — app will use default icon"
fi

# Copy menu bar icon (small PNG, loaded directly to avoid macOS background compositing)
if [ -f "$SOURCE_DIR/Assets/MenuBarIcon.png" ]; then
  cp "$SOURCE_DIR/Assets/MenuBarIcon.png" "$APP_BUNDLE/Contents/Resources/"
  echo "✔ Menu bar icon copied"
fi

# ── Code sign ─────────────────────────────────────────────────────────────────
if [[ -n "$SIGN_IDENTITY" ]]; then
  if [[ ! -f "$PROVISIONING_PROFILE" ]]; then
    echo "✘ SIGN_IDENTITY needs PROVISIONING_PROFILE: macOS refuses to start an app"
    echo "  with Keychain entitlements and no matching profile."
    exit 1
  fi
  PROFILE_PLIST="$BUILD_DIR/profile.plist"
  security cms -D -i "$PROVISIONING_PROFILE" -o "$PROFILE_PLIST"
  TEAM_ID="$(/usr/libexec/PlistBuddy -c 'Print :TeamIdentifier:0' "$PROFILE_PLIST")"
  PROFILE_APP_ID="$(/usr/libexec/PlistBuddy -c 'Print :Entitlements:com.apple.application-identifier' "$PROFILE_PLIST")"
  rm "$PROFILE_PLIST"
  # Unquoted on purpose: the profile's ID can be a wildcard such as TEAMID.*
  # shellcheck disable=SC2053
  if [[ "$TEAM_ID.$BUNDLE_ID" != $PROFILE_APP_ID ]]; then
    echo "✘ The profile is for $PROFILE_APP_ID, not $TEAM_ID.$BUNDLE_ID"
    exit 1
  fi

  # The access group ties the app's Keychain items to the Team ID.
  ENTITLEMENTS="$BUILD_DIR/$APP_NAME.entitlements"
  cat > "$ENTITLEMENTS" <<PLIST
<?xml version="1.0" encoding="UTF-8"?>
<!DOCTYPE plist PUBLIC "-//Apple//DTD PLIST 1.0//EN" "http://www.apple.com/DTDs/PropertyList-1.0.dtd">
<plist version="1.0">
<dict>
    <key>com.apple.application-identifier</key>
    <string>${TEAM_ID}.${BUNDLE_ID}</string>
    <key>com.apple.developer.team-identifier</key>
    <string>${TEAM_ID}</string>
    <key>keychain-access-groups</key>
    <array>
        <string>${TEAM_ID}.${BUNDLE_ID}</string>
    </array>
</dict>
</plist>
PLIST
  cp "$PROVISIONING_PROFILE" "$APP_BUNDLE/Contents/embedded.provisionprofile"
  codesign --force --sign "$SIGN_IDENTITY" --options runtime --timestamp \
    --entitlements "$ENTITLEMENTS" "$APP_BUNDLE"
  codesign --verify --strict "$APP_BUNDLE"
  echo "✔ Signed (team $TEAM_ID)"
else
  codesign --force --deep --sign - "$APP_BUNDLE"
  echo "✔ Signed (ad-hoc)"
fi

# ── Create DMG ────────────────────────────────────────────────────────────────
mkdir -p "$DIST_DIR"
DMG_PATH="$DIST_DIR/${APP_NAME}-v${VERSION}.dmg"
rm -f "$DMG_PATH"

STAGING="$BUILD_DIR/dmg_staging"
rm -rf "$STAGING"
mkdir -p "$STAGING"
cp -R "$APP_BUNDLE" "$STAGING/"
ln -sf /Applications "$STAGING/Applications"

hdiutil create \
  -volname "$APP_NAME" \
  -srcfolder "$STAGING" \
  -ov -format UDZO \
  -quiet \
  "$DMG_PATH"

rm -rf "$STAGING"
if [[ -n "$SIGN_IDENTITY" ]]; then
  codesign --force --sign "$SIGN_IDENTITY" --timestamp "$DMG_PATH"
fi

echo "✔ DMG created"
echo ""
echo "┌──────────────────────────────────────────────────────────┐"
echo "│  Output"
echo "│  App : $APP_BUNDLE"
echo "│  DMG : $DMG_PATH"
echo "├──────────────────────────────────────────────────────────┤"
echo "│  Install: open the DMG and drag to Applications."
if [[ -z "$SIGN_IDENTITY" ]]; then
  echo "│  First launch: right-click → Open (app is ad-hoc signed)."
fi
echo "└──────────────────────────────────────────────────────────┘"
