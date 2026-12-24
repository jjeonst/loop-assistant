#!/bin/bash
# Builds DK and copies it to ~/Applications. Nothing else is installed.
set -euo pipefail
cd "$(dirname "$0")/.."
APP=$(./scripts/build.sh)
pkill -f "^$HOME/Applications/DK.app/Contents/MacOS/DK" || true
mkdir -p "$HOME/Applications"
rm -rf "$HOME/Applications/DK.app"
cp -R "$APP" "$HOME/Applications/DK.app"
rm -rf "$(dirname "$APP")"
echo "Installed. Start it with: open ~/Applications/DK.app"
