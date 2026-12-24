#!/bin/bash
# Builds Loop.app using only the Command Line Tools and prints its path.
# The output goes to a temporary folder because code signing fails inside
# iCloud-synced folders such as Desktop.
set -euo pipefail
cd "$(dirname "$0")/.."
APP="${TMPDIR:-/tmp}/loop-assistant-build/Loop.app"
rm -rf "$APP"
mkdir -p "$APP/Contents/MacOS" "$APP/Contents/Resources"
cp Info.plist "$APP/Contents/Info.plist"
cp assets/AppIcon.icns assets/sounds/*.wav "$APP/Contents/Resources/"
if [ -f local/strings.json ]; then cp local/strings.json "$APP/Contents/Resources/"; fi
swiftc -O -swift-version 5 -target "$(uname -m)-apple-macos14.0" Sources/*.swift -o "$APP/Contents/MacOS/Loop"
# With the optional local certificate, permissions survive new builds.
IDENTITY=$(security find-certificate -c "Loop Local Signing" -Z 2>/dev/null | awk '/SHA-1/ {print $NF; exit}' || true)
codesign --force --sign "${IDENTITY:--}" "$APP"
echo "$APP"
