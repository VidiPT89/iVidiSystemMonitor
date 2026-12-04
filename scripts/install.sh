#!/bin/sh
# Builds iSystemMonitor and installs it in /Applications, replacing an older copy.
set -eu
cd "$(dirname "$0")/.."
scripts/build-app.sh
DEST="/Applications/iSystemMonitor.app"
if pgrep -x iSystemMonitor >/dev/null; then
    osascript -e 'tell application "iSystemMonitor" to quit' >/dev/null 2>&1 || pkill -x iSystemMonitor || true
    sleep 1
fi
rm -rf "$DEST"
cp -R build/iSystemMonitor.app "$DEST"
echo "Installed: $DEST"
open "$DEST"
