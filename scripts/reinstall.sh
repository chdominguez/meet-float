#!/usr/bin/env bash
# Dev helper: build the DMG and (re)install "Meet Float.app" from it into /Applications.
set -euo pipefail
cd "$(dirname "$0")/.."
LSREG=/System/Library/Frameworks/CoreServices.framework/Frameworks/LaunchServices.framework/Support/lsregister
pkill -x "Meet Float" 2>/dev/null || true
./scripts/build-dmg.sh
BUILT="build/release/Build/Products/Release/Meet Float.app"
# Keep Safari from seeing two copies of the extension.
pluginkit -r "$BUILT/Contents/PlugIns/MeetFloatExtension.appex" 2>/dev/null || true
"$LSREG" -u "$BUILT" 2>/dev/null || true
VERSION=$(sed -n 's/.*MARKETING_VERSION: "\(.*\)"/\1/p' project.yml | head -1)
MNT=$(hdiutil attach -nobrowse -readonly "dist/MeetFloat-$VERSION.dmg" | tail -1 | awk -F'\t' '{print $NF}')
rm -rf "/Applications/Meet Float.app"
cp -R "$MNT/Meet Float.app" /Applications/
hdiutil detach -quiet "$MNT"
open -g "/Applications/Meet Float.app"
echo "==> Installed /Applications/Meet Float.app"
