#!/bin/zsh
# Builds a release arm64 CTH-470 Driver.app into ./build (installs nothing).
set -euo pipefail
cd "${0:A:h}/.."

swift build -c release --arch arm64
BIN=$(swift build -c release --arch arm64 --show-bin-path)/cth470d

APP="build/CTH-470 Driver.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp "$BIN" "$APP/Contents/MacOS/cth470d"
cp packaging/Info.plist "$APP/Contents/Info.plist"

# Ad-hoc signature. Permissions (Input Monitoring, Accessibility) attach to this
# signature, so re-running this script means re-allowing them in System Settings.
codesign --force --sign - --identifier local.cth470d "$APP"
codesign --verify --strict "$APP"
echo "Built: $APP ($(lipo -archs "$APP/Contents/MacOS/cth470d"))"
