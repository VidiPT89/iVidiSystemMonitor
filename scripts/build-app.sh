#!/bin/bash
set -euo pipefail
cd "$(dirname "$0")/.."
swift build -c release
BIN=$(swift build -c release --show-bin-path)
# OUTPUT_DIR builds elsewhere, for example while the copy in build/ is running.
APP="${OUTPUT_DIR:-$PWD/build}/iVidiSystemMonitor.app"
# A fresh copy: overwriting the files of a running app can make macOS stop it.
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN/iVidiSystemMonitor" "$APP/Contents/MacOS/iVidiSystemMonitor"
for bundle in "$BIN"/*.bundle; do
    [ -d "$bundle" ] && cp -R "$bundle" "$APP/Contents/Resources/"
done
cp Resources/Info.plist "$APP/Contents/Info.plist"
if [ -f Resources/AppIcon.icns ]; then cp Resources/AppIcon.icns "$APP/Contents/Resources/"; fi
codesign --force --deep --sign - "$APP"
printf '%s\n' "Built: $APP"
