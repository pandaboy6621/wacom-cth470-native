#!/bin/zsh
# Removes CTH-470 Driver (keeps your settings in ~/Library/Application Support/cth470d).
set -euo pipefail
AGENT=~/Library/LaunchAgents/local.cth470d.plist
launchctl bootout gui/$(id -u) "$AGENT" 2>/dev/null || true
rm -f "$AGENT"
rm -rf "/Applications/CTH-470 Driver.app"
echo "Removed. Settings kept in ~/Library/Application Support/cth470d"
