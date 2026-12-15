#!/bin/bash
# Builds build/Emberglow.app from the Swift package.
#
#   scripts/build-app.sh
#       ad-hoc signed, for the Mac that built it
#   CODESIGN_IDENTITY="Developer ID Application: Name (TEAMID)" scripts/build-app.sh
#       signed for distribution, ready to notarize
set -euo pipefail
cd "$(dirname "$0")/.."

app="build/Emberglow.app"
identity="${CODESIGN_IDENTITY:--}"

swift build -c release
binary="$(swift build -c release --show-bin-path)/Emberglow"

rm -rf "$app"
mkdir -p "$app/Contents/MacOS" "$app/Contents/Resources"
cp "$binary" "$app/Contents/MacOS/Emberglow"
cp Resources/Info.plist "$app/Contents/Info.plist"
cp Resources/AppIcon.icns "$app/Contents/Resources/AppIcon.icns"

if [[ "$identity" == "-" ]]; then
    # Ad-hoc signature: runs on the Mac that built it.
    codesign --force --sign - "$app"
else
    # Developer ID signature with the hardened runtime, as notarization requires.
    codesign --force --options runtime --timestamp --sign "$identity" "$app"
fi

echo "Built $app"
