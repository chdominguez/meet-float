#!/usr/bin/env bash
# Builds a distributable "Meet Float" DMG in dist/.
#
# Free (default): ad-hoc signed. Users open it with right-click → Open / "Open Anyway",
#   and enable Safari → Settings → Developer → "Allow unsigned extensions".
# Paid Apple Developer account (optional): if a "Developer ID Application" identity is in
#   the keychain (or DEVELOPER_ID is set) the app is signed with it, and if NOTARY_PROFILE
#   names a `xcrun notarytool store-credentials` profile the DMG is notarized + stapled.
#   That build installs with no warnings and Safari loads it without "unsigned" mode.
set -euo pipefail
cd "$(dirname "$0")/.."

VERSION=$(sed -n 's/.*MARKETING_VERSION: "\(.*\)"/\1/p' project.yml | head -1)
DERIVED=build/release
APP_NAME="Meet Float"
APP="$DERIVED/Build/Products/Release/$APP_NAME.app"
APPEX="$APP/Contents/PlugIns/MeetFloatExtension.appex"
DIST=dist
DMG="$DIST/MeetFloat-$VERSION.dmg"

echo "==> Meet Float $VERSION"
if command -v xcodegen >/dev/null; then xcodegen generate --quiet; fi

xcodebuild -project MeetFloat.xcodeproj -scheme MeetFloat -configuration Release \
  -destination 'generic/platform=macOS' ARCHS='arm64 x86_64' ONLY_ACTIVE_ARCH=NO \
  -derivedDataPath "$DERIVED" clean build | grep -E "error:|warning: .*(sign|entitle)|BUILD" || true
[ -d "$APP" ] || { echo "build failed: $APP missing" >&2; exit 1; }

IDENTITY="${DEVELOPER_ID:-}"
if [ -z "$IDENTITY" ]; then
  IDENTITY=$(security find-identity -v -p codesigning 2>/dev/null \
    | sed -n 's/.*"\(Developer ID Application: [^"]*\)".*/\1/p' | head -1)
fi

if [ -n "$IDENTITY" ]; then
  echo "==> Signing with: $IDENTITY"
  codesign --force --options runtime --timestamp --sign "$IDENTITY" \
    --entitlements Extension/MeetFloatExtension.entitlements "$APPEX"
  codesign --force --options runtime --timestamp --sign "$IDENTITY" \
    --entitlements App/MeetFloat.entitlements "$APP"
else
  echo "==> No Developer ID found: ad-hoc signed build (free distribution)"
fi
codesign --verify --deep --strict "$APP"
codesign -d --entitlements - "$APP" 2>/dev/null | grep -q app-sandbox || { echo "sandbox entitlement missing" >&2; exit 1; }

echo "==> Creating DMG"
rm -rf "$DIST/staging" "$DMG"
mkdir -p "$DIST/staging"
cp -R "$APP" "$DIST/staging/"
ln -s /Applications "$DIST/staging/Applications"
hdiutil create -quiet -volname "$APP_NAME $VERSION" -srcfolder "$DIST/staging" -ov -format UDZO "$DMG"
rm -rf "$DIST/staging"

if [ -n "$IDENTITY" ]; then
  codesign --force --timestamp --sign "$IDENTITY" "$DMG"
  if [ -n "${NOTARY_PROFILE:-}" ]; then
    echo "==> Notarizing (profile: $NOTARY_PROFILE)"
    xcrun notarytool submit "$DMG" --keychain-profile "$NOTARY_PROFILE" --wait
    xcrun stapler staple "$DMG"
  else
    echo "==> NOTARY_PROFILE not set: skipping notarization"
  fi
fi

(cd "$DIST" && shasum -a 256 "$(basename "$DMG")" | tee "$(basename "$DMG").sha256")
echo "==> Done: $DMG"
