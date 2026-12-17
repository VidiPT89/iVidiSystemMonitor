#!/bin/sh
# Builds iVidiSystemMonitor and installs it in /Applications, replacing an older copy.
set -eu
cd "$(dirname "$0")/.."
scripts/build-app.sh
DEST="/Applications/iVidiSystemMonitor.app"
LEGACY="/Applications/iSystemMonitor.app"  # name used before the rename
for name in iVidiSystemMonitor iSystemMonitor; do
    if pgrep -x "$name" >/dev/null; then
        osascript -e "tell application \"$name\" to quit" >/dev/null 2>&1 || pkill -x "$name" || true
        sleep 1
    fi
done
rm -rf "$DEST" "$LEGACY"
# Moved, not copied: a second copy with the same identifier confuses login items and notifications.
mv build/iVidiSystemMonitor.app "$DEST"
echo "Installed: $DEST"
open "$DEST"
