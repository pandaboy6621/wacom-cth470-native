#!/bin/zsh
# Installs CTH-470 Driver.app to /Applications and starts it at login.
# Run scripts/build-app.sh first. No sudo needed (per-user LaunchAgent).
set -euo pipefail
cd "${0:A:h}/.."

APP="build/CTH-470 Driver.app"
AGENT=~/Library/LaunchAgents/local.cth470d.plist
[[ -d "$APP" ]] || { echo "Build first: scripts/build-app.sh"; exit 1; }

if pgrep -xq OpenTabletDriver.UX.MacOS || pgrep -xq OpenTabletDriver.Daemon; then
  echo "OpenTabletDriver is running and would fight over the tablet. Quit it first, then re-run."
  exit 1
fi

launchctl bootout gui/$(id -u) "$AGENT" 2>/dev/null || true
rm -rf "/Applications/CTH-470 Driver.app"
ditto "$APP" "/Applications/CTH-470 Driver.app"
mkdir -p ~/Library/LaunchAgents
cp packaging/local.cth470d.plist "$AGENT"
launchctl bootstrap gui/$(id -u) "$AGENT"

echo "Installed and started. macOS will ask for Input Monitoring and Accessibility:"
echo "allow 'CTH-470 Driver' in System Settings > Privacy & Security, then quit it from the menu bar"
echo "(it restarts automatically) or run: launchctl kickstart -k gui/$(id -u)/local.cth470d"
